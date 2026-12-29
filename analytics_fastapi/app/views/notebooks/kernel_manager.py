"""Stateful Python and R notebook kernel sessions with concurrency safety,
automatic idle TTL eviction, and live Python widget callback execution.
"""

from __future__ import annotations

import ast
import base64
import contextlib
import glob
import html as _html
import io
import os
import shutil
import subprocess
import sys
import sysconfig
import tempfile
import threading
import time
import traceback
from typing import Any

# When system Python development headers (Python.h / python3-devel) are absent,
# disable PyTensor C++ compilation so PyMC transparently uses Numba/Python.
_python_include_dir = sysconfig.get_path("include") or ""
if not os.path.exists(os.path.join(_python_include_dir, "Python.h")):
    os.environ.setdefault("PYTENSOR_FLAGS", "cxx=")

from auth import UserContext
from data_lake.factory import repository
from views.notebooks import widgets_shim

# Process-wide lock protecting global Python stdout/stderr redirection,
# matplotlib.pyplot global figure state, and active widget registry binding
# so concurrent users in the same FastAPI worker never cross-contaminate outputs.
_PROCESS_EXEC_LOCK = threading.Lock()

# Idle session TTL (seconds) and maximum concurrent sessions per kernel type
_SESSION_TTL_SECONDS = 30 * 60
_MAX_SESSIONS_PER_KERNEL = 64


def resolve_rscript_bin() -> str | None:
    """Resolves the Rscript executable path via RSCRIPT_PATH env var or PATH."""
    custom = os.getenv("RSCRIPT_PATH", "").strip().strip('"').strip("'")
    if custom:
        if os.path.isfile(custom):
            return custom
        found = shutil.which(custom)
        if found:
            return found
    return shutil.which("Rscript")


def _json_safe_value(val: Any) -> Any:
    """Converts numpy/pandas scalars, timestamps, and NaN/inf to JSON-safe values."""
    if val is None:
        return None
    if isinstance(val, float):
        import math

        if math.isnan(val) or math.isinf(val):
            return None
        return val
    if hasattr(val, "isoformat"):
        try:
            return val.isoformat()
        except Exception:
            return str(val)
    if hasattr(val, "item"):
        try:
            return _json_safe_value(val.item())
        except Exception:
            return str(val)
    return val


def _df_to_perspective_payload(df: Any, max_rows: int = 5000) -> dict[str, Any]:
    """Serializes a pandas DataFrame into a Perspective-ready JSON payload."""
    rows_count, cols_count = df.shape
    preview = df.head(max_rows)
    if preview.index.name is not None or not hasattr(preview.index, "inferred_type") or preview.index.inferred_type != "integer":
        preview_reset = preview.reset_index()
    else:
        preview_reset = preview

    col_names = [str(c) for c in preview_reset.columns]
    raw_records = preview_reset.to_dict(orient="records")
    safe_records = [
        {str(k): _json_safe_value(v) for k, v in rec.items()}
        for rec in raw_records
    ]
    return {
        "rows": safe_records,
        "columns": col_names,
        "total_rows": int(rows_count),
        "total_cols": int(cols_count),
        "truncated": bool(rows_count > max_rows),
    }


def _format_rich_object(obj: Any) -> dict[str, Any]:
    """Converts a Python object into a Jupyter MIME-bundle dict."""
    if obj is None:
        return {}

    bundle: dict[str, Any] = {}

    # 0. Live editable PerspectiveEditor widget
    if hasattr(obj, "to_perspective_payload") and callable(obj.to_perspective_payload):
        try:
            payload = obj.to_perspective_payload()
            bundle["application/vnd.analytics.perspective+json"] = payload
            bundle["text/plain"] = (
                f"PerspectiveEditor({payload.get('total_rows', 0)} linhas × "
                f"{payload.get('total_cols', 0)} colunas)"
            )
            return bundle
        except Exception:
            pass

    # 1. Plotly figures (plotly.graph_objects.Figure / express)
    mod_name = type(obj).__module__ or ""
    if mod_name.startswith("plotly.") and hasattr(obj, "to_html"):
        try:
            html_str = obj.to_html(
                include_plotlyjs=False,
                full_html=False,
                config={"responsive": True},
            )
            bundle["text/html"] = html_str
            bundle["text/plain"] = repr(obj)
            return bundle
        except Exception:
            pass

    # 2. Pandas DataFrame / Series -> Perspective JSON + HTML fallback for .ipynb portability
    try:
        import pandas as pd

        if isinstance(obj, pd.DataFrame):
            rows, cols = obj.shape
            preview_html = obj.head(100)
            table_html = preview_html.to_html(
                classes="nb-df",
                border=0,
                max_rows=100,
                max_cols=30,
            )
            badge = f'<div class="nb-df-meta">{rows} linhas × {cols} colunas'
            if rows > 100:
                badge += " (exibindo primeiras 100)"
            badge += "</div>"
            bundle["application/vnd.analytics.perspective+json"] = (
                _df_to_perspective_payload(obj, max_rows=5000)
            )
            bundle["text/html"] = f'<div class="nb-df-wrap">{badge}{table_html}</div>'
            bundle["text/plain"] = repr(preview_html)
            return bundle
        if isinstance(obj, pd.Series):
            df_s = obj.to_frame()
            bundle["application/vnd.analytics.perspective+json"] = (
                _df_to_perspective_payload(df_s, max_rows=5000)
            )
            bundle["text/html"] = (
                f'<div class="nb-df-wrap">{df_s.head(100).to_html(classes="nb-df", border=0)}</div>'
            )
            bundle["text/plain"] = repr(obj)
            return bundle
    except Exception:
        pass

    # 3. Jupyter rich display protocol (_repr_html_, _repr_png_, _repr_svg_)
    if hasattr(obj, "_repr_html_") and callable(obj._repr_html_):
        try:
            res = obj._repr_html_()
            if isinstance(res, str) and res.strip():
                bundle["text/html"] = res
        except Exception:
            pass

    if hasattr(obj, "_repr_png_") and callable(obj._repr_png_):
        try:
            png_data = obj._repr_png_()
            if isinstance(png_data, bytes):
                bundle["image/png"] = base64.b64encode(png_data).decode("ascii")
            elif isinstance(png_data, str):
                bundle["image/png"] = png_data
        except Exception:
            pass

    if hasattr(obj, "_repr_svg_") and callable(obj._repr_svg_):
        try:
            svg_data = obj._repr_svg_()
            if isinstance(svg_data, str) and svg_data.strip():
                bundle["image/svg+xml"] = svg_data
        except Exception:
            pass

    if "text/plain" not in bundle:
        bundle["text/plain"] = repr(obj)

    return bundle


def _outputs_to_inline_html(outputs: list[dict[str, Any]]) -> str:
    """Converts Jupyter outputs (from a live widget callback) into embeddable HTML."""
    parts: list[str] = []
    for out in outputs:
        otype = out.get("output_type")
        if otype == "stream":
            text = _html.escape(str(out.get("text", "")))
            cls = "nb-cb-err" if out.get("name") == "stderr" else "nb-cb-pre"
            parts.append(f'<pre class="{cls}">{text}</pre>')
        elif otype == "error":
            ename = _html.escape(str(out.get("ename", "Error")))
            evalue = _html.escape(str(out.get("evalue", "")))
            parts.append(f'<pre class="nb-cb-err">{ename}: {evalue}</pre>')
        else:
            data = out.get("data") or {}
            if "image/png" in data:
                parts.append(
                    f'<div class="nb-cb-img"><img src="data:image/png;base64,{data["image/png"]}" '
                    f'style="max-width:100%;height:auto;border-radius:6px;background:#fff;padding:6px;"/></div>'
                )
            elif "text/html" in data:
                parts.append(str(data["text/html"]))
            elif "text/plain" in data:
                parts.append(
                    f'<pre class="nb-cb-pre">{_html.escape(str(data["text/plain"]))}</pre>'
                )
    return "".join(parts)


class PythonKernelSession:
    """In-process stateful Python execution environment for one (user, notebook)."""

    def __init__(self, user: UserContext):
        self.user = user
        self.lock = threading.Lock()
        self.execution_count = 0
        self.last_used = time.monotonic()
        self.namespace: dict[str, Any] = {}
        self.widget_registry = widgets_shim.WidgetRegistry()
        self._init_namespace()

    def _init_namespace(self) -> None:
        self.widget_registry.clear()
        try:
            from views.notebooks.ipython_shim import ensure_ipython_shim

            ensure_ipython_shim()
        except Exception:
            pass
        try:
            import warnings

            warnings.filterwarnings(
                "ignore",
                message=".*FigureCanvasAgg is non-interactive.*",
                category=UserWarning,
            )
        except Exception:
            pass
        ns: dict[str, Any] = {
            "__name__": "__main__",
            "__builtins__": __builtins__,
            "HTML": widgets_shim.HTML,
            "Markdown": widgets_shim.Markdown,
            "IntSlider": widgets_shim.IntSlider,
            "FloatSlider": widgets_shim.FloatSlider,
            "Dropdown": widgets_shim.Dropdown,
            "Checkbox": widgets_shim.Checkbox,
            "Text": widgets_shim.Text,
            "Button": widgets_shim.Button,
            "VBox": widgets_shim.VBox,
            "HBox": widgets_shim.HBox,
            "interact": widgets_shim.interact,
        }
        try:
            from views.notebooks.widgets_extended import EXTENDED_WIDGET_EXPORTS

            ns.update(EXTENDED_WIDGET_EXPORTS)
        except Exception:
            pass

        try:
            import numpy as np

            ns["np"] = np
        except Exception:
            pass

        try:
            import pandas as pd

            ns["pd"] = pd
        except Exception:
            pass

        try:
            import matplotlib

            matplotlib.use("Agg", force=True)
            import matplotlib.pyplot as plt

            ns["plt"] = plt
        except Exception:
            pass

        user_ref = self.user

        def list_tables() -> list[str]:
            from views.notebooks.duckdb_guard import list_authorized_tables

            return list_authorized_tables(self.user)

        def list_tables_info() -> list[dict[str, Any]]:
            return repository.list_tables(self.user)

        def query_duckdb(sql: str, params: list[Any] | dict[str, Any] | None = None):
            from views.notebooks.duckdb_guard import execute_notebook_duckdb_query
            from views.notebooks.sql_magic import bind_sql_params

            exec_sql = sql
            exec_params: list[Any] | None = None
            if isinstance(params, dict):
                exec_sql, exec_params = bind_sql_params(sql, params)
            elif isinstance(params, list):
                exec_params = params

            res = execute_notebook_duckdb_query(
                sql=exec_sql,
                user=self.user,
                audit_sink=self._current_audit_events,
                kernel="python",
                notebook_id=getattr(self, "_current_notebook_id", "default"),
                params=exec_params,
            )
            cols = res.get("columns", [])
            rows = res.get("rows", [])
            if "pd" in ns:
                return ns["pd"].DataFrame(rows, columns=cols)
            return rows

        def list_files() -> list[str]:
            from views.notebooks.workspace import list_workspace_files

            return list_workspace_files(
                self.user.user_id or self.user.username,
                getattr(self, "_current_notebook_id", "default"),
            )

        def workspace_path(filename: str) -> str:
            from views.notebooks.workspace import resolve_workspace_file

            return str(
                resolve_workspace_file(
                    self.user.user_id or self.user.username,
                    getattr(self, "_current_notebook_id", "default"),
                    filename,
                )
            )

        def load_csv(filename: str, **kwargs: Any):
            p = workspace_path(filename)
            if "pd" in ns:
                return ns["pd"].read_csv(p, **kwargs)
            with open(p, "r", encoding="utf-8") as f:
                return f.read()

        def load_excel(filename: str, **kwargs: Any):
            p = workspace_path(filename)
            if "pd" in ns:
                return ns["pd"].read_excel(p, **kwargs)
            raise RuntimeError("pandas não está disponível neste ambiente.")

        _ = user_ref
        self._current_audit_events: list[dict[str, Any]] = []
        ns["list_tables"] = list_tables
        ns["list_files"] = list_files
        ns["workspace_path"] = workspace_path
        ns["load_csv"] = load_csv
        ns["load_excel"] = load_excel
        ns["list_tables_info"] = list_tables_info
        ns["query_duckdb"] = query_duckdb
        self.namespace = ns

    def restart(self) -> None:
        with self.lock:
            self.execution_count = 0
            self.last_used = time.monotonic()
            self._init_namespace()

    def _collect_matplotlib_figures(self, outputs: list[dict[str, Any]]) -> None:
        plt = self.namespace.get("plt")
        if plt is None:
            return
        try:
            for fig_num in plt.get_fignums():
                fig = plt.figure(fig_num)
                img_buf = io.BytesIO()
                fig.savefig(
                    img_buf,
                    format="png",
                    dpi=130,
                    bbox_inches="tight",
                    facecolor=fig.get_facecolor(),
                )
                img_b64 = base64.b64encode(img_buf.getvalue()).decode("ascii")
                outputs.append(
                    {
                        "output_type": "display_data",
                        "data": {
                            "image/png": img_b64,
                            "text/plain": "<Matplotlib Figure>",
                        },
                        "metadata": {},
                    }
                )
            plt.close("all")
        except Exception:
            pass

    def execute(self, code: str, notebook_id: str = "default") -> dict[str, Any]:
        with self.lock, _PROCESS_EXEC_LOCK:
            self.last_used = time.monotonic()
            self.execution_count += 1
            exec_count = self.execution_count
            start = time.monotonic()
            outputs: list[dict[str, Any]] = []
            audit_events: list[dict[str, Any]] = []
            self._current_audit_events = audit_events
            self._current_notebook_id = notebook_id
            try:
                from views.notebooks.workspace import get_workspace_dir

                self.namespace["WORKSPACE_DIR"] = str(
                    get_workspace_dir(self.user.user_id or self.user.username, notebook_id)
                )
            except Exception:
                pass
            status = "ok"

            plt = self.namespace.get("plt")
            if plt is not None:
                try:
                    plt.close("all")
                except Exception:
                    pass

            def _display(*objs: Any) -> None:
                for o in objs:
                    bundle = _format_rich_object(o)
                    if bundle:
                        outputs.append(
                            {
                                "output_type": "display_data",
                                "data": bundle,
                                "metadata": {},
                            }
                        )

            self.namespace["display"] = _display
            widgets_shim.set_current_registry(self.widget_registry)
            try:
                from views.notebooks.ipython_shim import set_active_display

                set_active_display(_display)
            except Exception:
                pass

            stdout_buf = io.StringIO()
            stderr_buf = io.StringIO()

            try:
                from views.notebooks.sql_magic import parse_sql_magic

                magic = parse_sql_magic(code, kernel="python")
                if magic is not None:
                    if magic.kind == "load_ext":
                        outputs.append(
                            {
                                "output_type": "stream",
                                "name": "stdout",
                                "text": (
                                    "Extensão SQL (DuckDB) ativa!\n"
                                    "Use %%sql para exibir a tabela ou %%sql nome_df "
                                    "para salvar o resultado em um DataFrame."
                                ),
                            }
                        )
                        code = magic.remainder
                        if not code.strip():
                            duration_ms = round((time.monotonic() - start) * 1000.0, 2)
                            return {
                                "execution_count": exec_count,
                                "outputs": outputs,
                                "status": "ok",
                                "duration_ms": duration_ms,
                                "audit_events": audit_events,
                            }
                    elif magic.kind == "sql":
                        if not magic.sql.strip():
                            raise ValueError(
                                "Informe uma consulta SQL abaixo de %%sql."
                            )
                        from views.notebooks.sql_magic import bind_sql_params

                        bound_sql, bound_params = bind_sql_params(
                            magic.sql, self.namespace
                        )
                        df_sql = self.namespace["query_duckdb"](
                            bound_sql,
                            params=bound_params or None,
                        )
                        target_var = magic.var_name or "_sql_df"
                        self.namespace[target_var] = df_sql
                        rows_n, cols_n = (
                            df_sql.shape
                            if hasattr(df_sql, "shape")
                            else (len(df_sql), 0)
                        )
                        param_hint = (
                            f" ({len(bound_params)} parâmetro(s) vinculado(s))"
                            if bound_params
                            else ""
                        )
                        outputs.append(
                            {
                                "output_type": "stream",
                                "name": "stdout",
                                "text": (
                                    f"Query executada{param_hint}: {rows_n} linhas × {cols_n} colunas "
                                    f"→ armazenado em '{target_var}'"
                                ),
                            }
                        )
                        bundle = _format_rich_object(df_sql)
                        if bundle:
                            outputs.append(
                                {
                                    "output_type": "display_data",
                                    "data": bundle,
                                    "metadata": {},
                                }
                            )
                        duration_ms = round((time.monotonic() - start) * 1000.0, 2)
                        return {
                            "execution_count": exec_count,
                            "outputs": outputs,
                            "status": "ok",
                            "duration_ms": duration_ms,
                            "audit_events": audit_events,
                        }

                from views.notebooks.magics import (
                    build_whos_rows,
                    format_duration,
                    format_latex_markdown,
                    format_whos_text,
                    object_to_latex_markdown,
                    preprocess_python_magics,
                    run_benchmark,
                )

                parsed_magics = preprocess_python_magics(code)
                timer_start: float | None = None
                deferred_timing_magics: list[tuple[str, str]] = []
                for m_name, m_args in parsed_magics.line_magics:
                    if m_name == "matplotlib":
                        mode = m_args.split()[0] if m_args else "inline"
                        outputs.append(
                            {
                                "output_type": "stream",
                                "name": "stdout",
                                "text": (
                                    f"Matplotlib modo '{mode}' ativo "
                                    "(gráficos renderizados inline; use interact para interatividade ao vivo)."
                                ),
                            }
                        )
                    elif m_name == "who":
                        names = [r["Variável"] for r in build_whos_rows(self.namespace)]
                        outputs.append(
                            {
                                "output_type": "stream",
                                "name": "stdout",
                                "text": "  ".join(names) if names else "(nenhuma variável)",
                            }
                        )
                    elif m_name == "whos":
                        rows = build_whos_rows(self.namespace)
                        bundle: dict[str, Any] = {"text/plain": format_whos_text(rows)}
                        if rows and "pd" in self.namespace:
                            bundle = _format_rich_object(self.namespace["pd"].DataFrame(rows))
                        outputs.append(
                            {
                                "output_type": "display_data",
                                "data": bundle,
                                "metadata": {},
                            }
                        )
                    elif m_name == "display":
                        mode = (m_args.split()[0].lower() if m_args else "plain")
                        if mode == "latex":
                            self._display_mode = "latex"
                            outputs.append(
                                {
                                    "output_type": "stream",
                                    "name": "stdout",
                                    "text": "Modo de exibição LaTeX ativado (%display latex).",
                                }
                            )
                        else:
                            self._display_mode = "plain"
                            outputs.append(
                                {
                                    "output_type": "stream",
                                    "name": "stdout",
                                    "text": "Modo de exibição padrão ativado (%display plain).",
                                }
                            )
                    elif m_name in {"time", "timeit"} and m_args:
                        deferred_timing_magics.append((m_name, m_args))

                if parsed_magics.cell_magic == "latex":
                    md = format_latex_markdown(parsed_magics.code, is_block=True)
                    outputs.append(
                        {
                            "output_type": "display_data",
                            "data": {"text/markdown": md, "text/plain": parsed_magics.code},
                            "metadata": {},
                        }
                    )
                    return {
                        "execution_count": exec_count,
                        "outputs": outputs,
                        "status": "ok",
                        "duration_ms": round((time.monotonic() - start) * 1000.0, 2),
                        "audit_events": audit_events,
                    }

                if parsed_magics.cell_magic == "markdown":
                    outputs.append(
                        {
                            "output_type": "display_data",
                            "data": {
                                "text/markdown": parsed_magics.code,
                                "text/plain": parsed_magics.code,
                            },
                            "metadata": {},
                        }
                    )
                    return {
                        "execution_count": exec_count,
                        "outputs": outputs,
                        "status": "ok",
                        "duration_ms": round((time.monotonic() - start) * 1000.0, 2),
                        "audit_events": audit_events,
                    }

                if parsed_magics.cell_magic == "timeit":
                    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                        bench = run_benchmark(
                            parsed_magics.code,
                            self.namespace,
                            parsed_magics.cell_magic_args,
                        )
                    outputs.append(
                        {
                            "output_type": "stream",
                            "name": "stdout",
                            "text": bench,
                        }
                    )
                    return {
                        "execution_count": exec_count,
                        "outputs": outputs,
                        "status": "ok",
                        "duration_ms": round((time.monotonic() - start) * 1000.0, 2),
                        "audit_events": audit_events,
                    }

                if parsed_magics.cell_magic == "time":
                    timer_start = time.perf_counter()

                code = parsed_magics.code
                if not code.strip():
                    return {
                        "execution_count": exec_count,
                        "outputs": outputs,
                        "status": "ok",
                        "duration_ms": round((time.monotonic() - start) * 1000.0, 2),
                        "audit_events": audit_events,
                    }

                tree = ast.parse(code, mode="exec")
                last_expr_node = None
                # Match JupyterLab/IPython: a trailing `;` on the last line suppresses
                # the `execute_result` output (e.g. `plt.hist(x3, **kwargs);`).
                last_code_line = ""
                for _ln in reversed(code.splitlines()):
                    _s = _ln.strip()
                    if _s and not _s.startswith("#"):
                        last_code_line = _s
                        break
                suppress_last_expr = last_code_line.endswith(";")

                if not suppress_last_expr and tree.body and isinstance(tree.body[-1], ast.Expr):
                    last_expr_node = tree.body.pop()

                # Intercept Plotly `fig.show()` / `pio.show(fig)` so it renders inline
                # inside the notebook cell output instead of opening a browser tab on Windows.
                _orig_pio_show = None
                _orig_base_show = None
                _plotly_patched = False
                try:
                    import plotly.basedatatypes as _pbd  # type: ignore
                    import plotly.io as _pio  # type: ignore

                    _orig_pio_show = _pio.show
                    _orig_base_show = _pbd.BaseFigure.show

                    def _inline_pio_show(fig: Any, *a: Any, **kw: Any) -> None:
                        b = _format_rich_object(fig)
                        if b:
                            outputs.append(
                                {
                                    "output_type": "display_data",
                                    "data": b,
                                    "metadata": {},
                                }
                            )

                    def _inline_fig_show(self_fig: Any, *a: Any, **kw: Any) -> None:
                        _inline_pio_show(self_fig, *a, **kw)

                    _pio.show = _inline_pio_show
                    _pbd.BaseFigure.show = _inline_fig_show
                    _plotly_patched = True
                except Exception:
                    pass

                try:
                    with contextlib.redirect_stdout(stdout_buf), contextlib.redirect_stderr(stderr_buf):
                        if tree.body:
                            compiled_body = compile(tree, "<notebook>", "exec")
                            exec(compiled_body, self.namespace)

                        if last_expr_node is not None:
                            expr_ast = ast.Expression(body=last_expr_node.value)
                            ast.fix_missing_locations(expr_ast)
                            compiled_expr = compile(expr_ast, "<notebook>", "eval")
                            result_val = eval(compiled_expr, self.namespace)
                            if result_val is not None:
                                bundle = _format_rich_object(result_val)
                                if getattr(self, "_display_mode", "plain") == "latex":
                                    latex_md = object_to_latex_markdown(result_val)
                                    if latex_md:
                                        bundle = {
                                            **bundle,
                                            "text/markdown": latex_md,
                                        }
                                if bundle:
                                    outputs.append(
                                        {
                                            "output_type": "execute_result",
                                            "execution_count": exec_count,
                                            "data": bundle,
                                            "metadata": {},
                                        }
                                    )
                finally:
                    if _plotly_patched:
                        try:
                            import plotly.basedatatypes as _pbd  # type: ignore
                            import plotly.io as _pio  # type: ignore

                            if _orig_pio_show is not None:
                                _pio.show = _orig_pio_show
                            if _orig_base_show is not None:
                                _pbd.BaseFigure.show = _orig_base_show
                        except Exception:
                            pass

                for m_name, m_args in deferred_timing_magics:
                    if m_name == "time":
                        t0 = time.perf_counter()
                        with contextlib.redirect_stdout(stdout_buf), contextlib.redirect_stderr(stderr_buf):
                            exec(compile(m_args, "<time>", "exec"), self.namespace)
                        outputs.append(
                            {
                                "output_type": "stream",
                                "name": "stdout",
                                "text": f"Wall time: {format_duration(time.perf_counter() - t0)}",
                            }
                        )
                    elif m_name == "timeit":
                        from views.notebooks.magics import _parse_timeit_opts

                        _, _, stmt = _parse_timeit_opts(m_args)
                        if stmt:
                            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                                bench = run_benchmark(stmt, self.namespace, m_args)
                            outputs.append(
                                {
                                    "output_type": "stream",
                                    "name": "stdout",
                                    "text": bench,
                                }
                            )

                if timer_start is not None:
                    outputs.append(
                        {
                            "output_type": "stream",
                            "name": "stdout",
                            "text": f"Wall time: {format_duration(time.perf_counter() - timer_start)}",
                        }
                    )
            except Exception as exc:
                status = "error"
                tb_lines = traceback.format_exc().splitlines()
                outputs.append(
                    {
                        "output_type": "error",
                        "ename": type(exc).__name__,
                        "evalue": str(exc),
                        "traceback": tb_lines,
                    }
                )
            finally:
                widgets_shim.set_current_registry(None)
                try:
                    from views.notebooks.ipython_shim import set_active_display

                    set_active_display(None)
                except Exception:
                    pass

            out_text = stdout_buf.getvalue()
            if out_text:
                outputs.insert(
                    0,
                    {
                        "output_type": "stream",
                        "name": "stdout",
                        "text": out_text,
                    },
                )

            err_text = stderr_buf.getvalue()
            if err_text:
                outputs.append(
                    {
                        "output_type": "stream",
                        "name": "stderr",
                        "text": err_text,
                    }
                )

            self._collect_matplotlib_figures(outputs)

            duration_ms = round((time.monotonic() - start) * 1000.0, 2)
            return {
                "execution_count": exec_count,
                "outputs": outputs,
                "status": status,
                "duration_ms": duration_ms,
                "audit_events": audit_events,
            }

    def handle_widget_event(
        self,
        widget_id: str,
        values: dict[str, Any] | None = None,
        value: Any = None,
        event_type: str = "change",
    ) -> dict[str, Any]:
        """Executes a registered `interact`, `.observe()`, or `Button.on_click()` callback."""
        with self.lock, _PROCESS_EXEC_LOCK:
            self.last_used = time.monotonic()
            start = time.monotonic()
            outputs: list[dict[str, Any]] = []
            status = "ok"

            plt = self.namespace.get("plt")
            if plt is not None:
                try:
                    plt.close("all")
                except Exception:
                    pass

            def _display(*objs: Any) -> None:
                for o in objs:
                    bundle = _format_rich_object(o)
                    if bundle:
                        outputs.append(
                            {
                                "output_type": "display_data",
                                "data": bundle,
                                "metadata": {},
                            }
                        )

            self.namespace["display"] = _display
            widgets_shim.set_current_registry(self.widget_registry)
            try:
                from views.notebooks.ipython_shim import set_active_display

                set_active_display(_display)
            except Exception:
                pass
            stdout_buf = io.StringIO()
            stderr_buf = io.StringIO()

            try:
                interact_entry = self.widget_registry.get_interact(widget_id)
                if interact_entry is not None:
                    func = interact_entry["func"]
                    w_map: dict[str, widgets_shim._BaseWidget] = interact_entry["widgets"]
                    kwargs: dict[str, Any] = {}
                    incoming = values or {}
                    for pname, w in w_map.items():
                        if pname in incoming:
                            w.value = w.coerce_value(incoming[pname])
                        kwargs[pname] = w.value
                    with contextlib.redirect_stdout(stdout_buf), contextlib.redirect_stderr(stderr_buf):
                        res = func(**kwargs)
                    if res is not None:
                        bundle = _format_rich_object(res)
                        if bundle:
                            has_rich = any(k != "text/plain" for k in bundle)
                            plain = str(bundle.get("text/plain") or "")
                            if has_rich or (len(plain) <= 300 and isinstance(res, (str, int, float, bool))):
                                outputs.append(
                                    {
                                        "output_type": "display_data",
                                        "data": bundle,
                                        "metadata": {},
                                    }
                                )
                else:
                    widget = self.widget_registry.get_widget(widget_id)
                    if widget is None:
                        return {
                            "status": "stale",
                            "html": '<div class="nb-cb-err">Sessão do widget expirada. Reexecute a célula (ou clique em Atualizar Voilà).</div>',
                            "duration_ms": 0.0,
                        }
                    with contextlib.redirect_stdout(stdout_buf), contextlib.redirect_stderr(stderr_buf):
                        if event_type == "click" and isinstance(widget, widgets_shim.Button):
                            res_list = widget.fire_click()
                        else:
                            res_list = widget.fire_change(value)
                    for item in res_list:
                        bundle = _format_rich_object(item)
                        if bundle:
                            outputs.append(
                                {
                                    "output_type": "display_data",
                                    "data": bundle,
                                    "metadata": {},
                                }
                            )
            except Exception as exc:
                status = "error"
                outputs.append(
                    {
                        "output_type": "error",
                        "ename": type(exc).__name__,
                        "evalue": str(exc),
                        "traceback": traceback.format_exc().splitlines(),
                    }
                )
            finally:
                widgets_shim.set_current_registry(None)
                try:
                    from views.notebooks.ipython_shim import set_active_display

                    set_active_display(None)
                except Exception:
                    pass

            out_text = stdout_buf.getvalue()
            if out_text:
                outputs.insert(0, {"output_type": "stream", "name": "stdout", "text": out_text})
            err_text = stderr_buf.getvalue()
            if err_text:
                outputs.append({"output_type": "stream", "name": "stderr", "text": err_text})

            self._collect_matplotlib_figures(outputs)
            duration_ms = round((time.monotonic() - start) * 1000.0, 2)
            return {
                "status": status,
                "html": _outputs_to_inline_html(outputs),
                "duration_ms": duration_ms,
            }


class RKernelSession:
    """Stateful R execution session backed by isolated Rscript subprocesses + .RData."""

    def __init__(self):
        self.lock = threading.Lock()
        self.execution_count = 0
        self.last_used = time.monotonic()
        self.workdir = tempfile.mkdtemp(prefix="nb_r_session_")
        self.rdata_path = os.path.join(self.workdir, "session.RData")
        self.packages_path = os.path.join(self.workdir, "packages.rds")

    def restart(self) -> None:
        with self.lock:
            self.execution_count = 0
            self.last_used = time.monotonic()
            for p in (self.rdata_path, self.packages_path):
                if os.path.exists(p):
                    try:
                        os.remove(p)
                    except OSError:
                        pass

    def cleanup(self) -> None:
        shutil.rmtree(self.workdir, ignore_errors=True)

    def execute(
        self,
        code: str,
        timeout_seconds: int = 60,
        user: UserContext | None = None,
        notebook_id: str = "default",
    ) -> dict[str, Any]:
        with self.lock:
            self.last_used = time.monotonic()
            self.execution_count += 1
            exec_count = self.execution_count
            start = time.monotonic()
            outputs: list[dict[str, Any]] = []
            audit_events: list[dict[str, Any]] = []

            rscript_bin = resolve_rscript_bin()
            if not rscript_bin:
                return {
                    "execution_count": exec_count,
                    "status": "error",
                    "duration_ms": 0.0,
                    "outputs": [
                        {
                            "output_type": "error",
                            "ename": "KernelNotFoundError",
                            "evalue": "Rscript não encontrado no servidor. Instale o R para executar células em R.",
                            "traceback": [
                                "KernelNotFoundError: Rscript binary is not installed in PATH."
                            ],
                        }
                    ],
                }

            for old_png in glob.glob(os.path.join(self.workdir, "plot_*.png")):
                try:
                    os.remove(old_png)
                except OSError:
                    pass
            for old_tbl in glob.glob(os.path.join(self.workdir, "table_*.csv")):
                try:
                    os.remove(old_tbl)
                except OSError:
                    pass

            from views.notebooks.sql_magic import parse_sql_magic

            try:
                r_magic = parse_sql_magic(code, kernel="r")
            except ValueError as exc:
                return {
                    "execution_count": exec_count,
                    "status": "error",
                    "duration_ms": round((time.monotonic() - start) * 1000.0, 2),
                    "outputs": [
                        {
                            "output_type": "error",
                            "ename": "ValueError",
                            "evalue": str(exc),
                            "traceback": [str(exc)],
                        }
                    ],
                    "audit_events": audit_events,
                }

            sql_magic_var: str | None = None
            if r_magic is not None:
                if r_magic.kind == "load_ext":
                    outputs.append(
                        {
                            "output_type": "stream",
                            "name": "stdout",
                            "text": (
                                "Extensão SQL (DuckDB) ativa em R!\n"
                                "Use %%sql para exibir a tabela ou %%sql nome_df "
                                "para salvar o resultado em um data.frame."
                            ),
                        }
                    )
                    code = r_magic.remainder
                    if not code.strip():
                        return {
                            "execution_count": exec_count,
                            "outputs": outputs,
                            "status": "ok",
                            "duration_ms": round((time.monotonic() - start) * 1000.0, 2),
                            "audit_events": audit_events,
                        }
                elif r_magic.kind == "sql":
                    if not r_magic.sql.strip():
                        return {
                            "execution_count": exec_count,
                            "status": "error",
                            "duration_ms": round((time.monotonic() - start) * 1000.0, 2),
                            "outputs": [
                                {
                                    "output_type": "error",
                                    "ename": "ValueError",
                                    "evalue": "Informe uma consulta SQL abaixo de %%sql.",
                                    "traceback": ["Informe uma consulta SQL abaixo de %%sql."],
                                }
                            ],
                            "audit_events": audit_events,
                        }
                    sql_magic_var = r_magic.var_name or "_sql_df"
                    sql_file_path = os.path.join(self.workdir, "sql_magic.sql")
                    with open(sql_file_path, "w", encoding="utf-8") as sf:
                        sf.write(r_magic.sql)
                    sql_file_esc = sql_file_path.replace("\\", "/")
                    from views.notebooks.sql_magic import extract_sql_param_names

                    r_param_names = extract_sql_param_names(r_magic.sql)
                    r_names_vec = (
                        "c(" + ", ".join(f'"{n}"' for n in r_param_names) + ")"
                        if r_param_names
                        else "character(0)"
                    )
                    # Collect referenced R session variables as JSON and pass to bridge.
                    code = (
                        f'.nb_sql_txt <- paste(base::readLines("{sql_file_esc}", warn = FALSE, encoding = "UTF-8"), collapse = "\\n")\n'
                        f'.nb_pnames <- {r_names_vec}\n'
                        f'.nb_params_json <- ""\n'
                        f'if (length(.nb_pnames) > 0L) {{\n'
                        f'  .nb_plist <- list()\n'
                        f'  for (.nb_pn in .nb_pnames) {{\n'
                        f'    if (!exists(.nb_pn, envir = .GlobalEnv)) stop(paste0("Parâmetro \':", .nb_pn, "\' não encontrado na sessão R."))\n'
                        f'    .nb_plist[[.nb_pn]] <- get(.nb_pn, envir = .GlobalEnv)\n'
                        f'  }}\n'
                        f'  .nb_enc <- function(v) {{\n'
                        f'    if (is.null(v)) return("null")\n'
                        f'    if (length(v) > 1L) return(paste0("[", paste(vapply(v, .nb_enc, ""), collapse = ","), "]"))\n'
                        f'    if (is.logical(v)) return(if (is.na(v)) "null" else if (v) "true" else "false")\n'
                        f'    if (is.numeric(v)) return(if (is.na(v) || !is.finite(v)) "null" else as.character(v))\n'
                        f'    s <- gsub("\\\\", "\\\\\\\\", as.character(v))\n'
                        f'    s <- gsub("\\"", "\\\\\\\"", s)\n'
                        f'    paste0("\\"", s, "\\"")\n'
                        f'  }}\n'
                        f'  .nb_pairs <- vapply(names(.nb_plist), function(k) paste0("\\"", k, "\\":", .nb_enc(.nb_plist[[k]])), "")\n'
                        f'  .nb_params_json <- paste0("{{", paste(.nb_pairs, collapse = ","), "}}")\n'
                        f'}}\n'
                        f"`{sql_magic_var}` <- query_duckdb(.nb_sql_txt, params_json = .nb_params_json)\n"
                        f'cat(sprintf("Query executada: %d linhas × %d colunas → armazenado em \'{sql_magic_var}\'\\n", nrow(`{sql_magic_var}`), ncol(`{sql_magic_var}`)))\n'
                        f".nb_emit_table(`{sql_magic_var}`)\n"
                        f"rm(list = intersect(c('.nb_sql_txt', '.nb_pnames', '.nb_params_json', '.nb_plist', '.nb_pn', '.nb_enc', '.nb_pairs'), ls(all.names = TRUE)))\n"
                    )

            user_script_path = os.path.join(self.workdir, "cell.R")
            runner_path = os.path.join(self.workdir, "runner.R")
            with open(user_script_path, "w", encoding="utf-8") as f:
                f.write(code)

            plot_pattern = os.path.join(self.workdir, "plot_%03d.png").replace("\\", "/")
            workdir_esc = self.workdir.replace("\\", "/")
            rdata_esc = self.rdata_path.replace("\\", "/")
            pkgs_esc = self.packages_path.replace("\\", "/")
            user_esc = user_script_path.replace("\\", "/")
            user_ws_esc = ""
            if user is not None:
                try:
                    from views.notebooks.workspace import get_workspace_dir

                    user_ws_esc = str(
                        get_workspace_dir(user.user_id or user.username, notebook_id)
                    ).replace("\\", "/")
                except Exception:
                    user_ws_esc = ""

            runner_code = f"""
options(width = 120)
.nb_base_pkgs <- c("stats", "graphics", "grDevices", "utils", "datasets", "methods", "base")
if (file.exists("{pkgs_esc}")) {{
  try({{
    .nb_saved_pkgs <- readRDS("{pkgs_esc}")
    if (is.character(.nb_saved_pkgs) && length(.nb_saved_pkgs) > 0L) {{
      suppressPackageStartupMessages(suppressWarnings(
        invisible(lapply(.nb_saved_pkgs, function(.p) {{
          if (nzchar(.p) && !(paste0("package:", .p) %in% search())) {{
            try(library(.p, character.only = TRUE, quietly = TRUE, warn.conflicts = FALSE), silent = TRUE)
          }}
        }}))
      ))
    }}
  }}, silent = TRUE)
}}
if (file.exists("{rdata_esc}")) {{
  try(load("{rdata_esc}", envir = .GlobalEnv), silent = TRUE)
}}
.nb_table_idx <- 0L
.nb_emit_table <- function(x) {{
  df_out <- NULL
  if (is.data.frame(x)) {{
    df_out <- as.data.frame(x, stringsAsFactors = FALSE)
    rn <- rownames(df_out)
    if (!is.null(rn) && length(rn) > 0L && !identical(rn, as.character(seq_len(nrow(df_out))))) {{
      df_out <- cbind(data.frame(row_label = rn, stringsAsFactors = FALSE), df_out)
      names(df_out)[1L] <- ""
    }}
  }} else if ((is.table(x) || is.matrix(x) || inherits(x, "xtabs")) && length(dim(x)) == 2L) {{
    mat <- unclass(x)
    df_out <- as.data.frame(mat, stringsAsFactors = FALSE, check.names = FALSE)
    rn <- rownames(mat)
    if (is.null(rn)) rn <- as.character(seq_len(nrow(mat)))
    dn_names <- names(dimnames(mat))
    row_hdr <- if (!is.null(dn_names) && length(dn_names) >= 1L && nzchar(trimws(dn_names[1L]))) trimws(dn_names[1L]) else ""
    df_out <- cbind(data.frame(row_label = rn, stringsAsFactors = FALSE), df_out)
    names(df_out)[1L] <- row_hdr
  }}
  if (!is.null(df_out)) {{
    .nb_table_idx <<- .nb_table_idx + 1L
    if (nrow(df_out) > 5000L) {{
      df_out <- utils::head(df_out, 5000L)
    }}
    out_path <- file.path("{workdir_esc}", sprintf("table_%03d.csv", .nb_table_idx))
    utils::write.csv(df_out, file = out_path, row.names = FALSE, na = "")
    invisible(TRUE)
  }} else {{
    print(x)
    invisible(FALSE)
  }}
}}
view_table <- .nb_emit_table
display <- .nb_emit_table

WORKSPACE_DIR <- "{user_ws_esc}"
list_files <- function() {{
  if (!nzchar(WORKSPACE_DIR) || !dir.exists(WORKSPACE_DIR)) return(character(0))
  sort(list.files(WORKSPACE_DIR, full.names = FALSE, all.files = FALSE))
}}
workspace_path <- function(filename) {{
  if (!nzchar(WORKSPACE_DIR)) stop("Workspace indisponível nesta sessão.")
  base_name <- basename(trimws(as.character(filename)[1]))
  if (!nzchar(base_name) || base_name %in% c(".", "..")) stop("Nome de arquivo inválido.")
  file.path(WORKSPACE_DIR, base_name)
}}
load_csv <- function(filename, ...) {{
  utils::read.csv(workspace_path(filename), stringsAsFactors = FALSE, check.names = FALSE, ...)
}}
load_excel <- function(filename, sheet = NULL, ...) {{
  p <- workspace_path(filename)
  if (!file.exists(p)) {{
    stop(paste0("Arquivo não encontrado no workspace: ", basename(p)))
  }}
  if (requireNamespace("readxl", quietly = TRUE)) {{
    args <- list(path = p, ...)
    if (!is.null(sheet)) args$sheet <- sheet
    return(as.data.frame(do.call(readxl::read_excel, args)))
  }}
  if (requireNamespace("openxlsx", quietly = TRUE)) {{
    args <- list(xlsxFile = p, ...)
    if (!is.null(sheet)) args$sheet <- sheet
    return(as.data.frame(do.call(openxlsx::read.xlsx, args)))
  }}
  if (!nzchar(.nb_bridge_url)) {{
    stop("Instale o pacote R 'readxl' ou 'openxlsx' para ler arquivos Excel.")
  }}
  ex_url <- paste0(.nb_bridge_url, "/excel?file=", utils::URLencode(basename(p), reserved = TRUE))
  if (!is.null(sheet)) {{
    ex_url <- paste0(ex_url, "&sheet=", utils::URLencode(as.character(sheet)[1], reserved = TRUE))
  }}
  con <- base::url(ex_url, open = "r")
  on.exit(try(base::close(con), silent = TRUE), add = TRUE)
  txt <- tryCatch(
    base::readLines(con, warn = FALSE, encoding = "UTF-8"),
    error = function(e) {{
      stop(paste0("Erro ao ler Excel: ", conditionMessage(e)))
    }}
  )
  if (length(txt) == 0L) return(data.frame())
  utils::read.csv(text = paste(txt, collapse = "\\n"), stringsAsFactors = FALSE, check.names = FALSE, ...)
}}

.nb_bridge_url <- "__NB_BRIDGE_URL__"
list_tables <- function() {{
  if (!nzchar(.nb_bridge_url)) return(character(0))
  con <- base::url(paste0(.nb_bridge_url, "/tables"), open = "r")
  on.exit(try(base::close(con), silent = TRUE), add = TRUE)
  lines <- base::readLines(con, warn = FALSE, encoding = "UTF-8")
  lines[nzchar(lines)]
}}
query_duckdb <- function(sql, params_json = "") {{
  if (!nzchar(.nb_bridge_url)) stop("Acesso ao DuckDB indisponível nesta sessão.")
  if (!is.character(sql) || length(sql) != 1L || !nzchar(trimws(sql))) {{
    stop("Informe uma consulta SQL SELECT/WITH válida.")
  }}
  q_url <- paste0(.nb_bridge_url, "/query?sql=", utils::URLencode(sql, reserved = TRUE))
  if (nzchar(params_json)) {{
    q_url <- paste0(q_url, "&params=", utils::URLencode(params_json, reserved = TRUE))
  }}
  con <- base::url(q_url, open = "r")
  on.exit(try(base::close(con), silent = TRUE), add = TRUE)
  txt <- tryCatch(
    base::readLines(con, warn = FALSE, encoding = "UTF-8"),
    error = function(e) {{
      stop(paste0("Consulta DuckDB bloqueada ou inválida: ", conditionMessage(e)))
    }}
  )
  if (length(txt) == 0L) return(data.frame())
  utils::read.csv(text = paste(txt, collapse = "\\n"), stringsAsFactors = FALSE, check.names = FALSE)
}}

png(filename = "{plot_pattern}", width = 900, height = 540, res = 120)
.nb_err <- NULL
tryCatch({{
  .nb_exprs <- parse(file = "{user_esc}", encoding = "UTF-8")
  if (length(.nb_exprs) > 0L) {{
    for (.nb_i in seq_along(.nb_exprs)) {{
      .nb_res <- withVisible(eval(.nb_exprs[[.nb_i]], envir = .GlobalEnv))
      if (.nb_res$visible) {{
        .nb_v <- .nb_res$value
        .nb_is_2d_tab <- is.data.frame(.nb_v) || ((is.table(.nb_v) || is.matrix(.nb_v) || inherits(.nb_v, "xtabs")) && length(dim(.nb_v)) == 2L)
        if (.nb_i == length(.nb_exprs) && .nb_is_2d_tab) {{
          .nb_emit_table(.nb_v)
        }} else {{
          print(.nb_v)
        }}
      }}
    }}
  }}
}}, error = function(e) {{
  .nb_err <<- conditionMessage(e)
}})
invisible(utils::capture.output(try(grDevices::dev.off(), silent = TRUE)))
.nb_attached_pkgs <- setdiff(sub("^package:", "", grep("^package:", search(), value = TRUE)), .nb_base_pkgs)
try(saveRDS(rev(unique(.nb_attached_pkgs)), file = "{pkgs_esc}"), silent = TRUE)
rm(list = intersect(c(".nb_table_idx", ".nb_emit_table", ".nb_bridge_url", ".nb_exprs", ".nb_i", ".nb_res", ".nb_v", ".nb_is_2d_tab", ".nb_base_pkgs", ".nb_saved_pkgs", ".nb_attached_pkgs", "view_table", "display", "list_tables", "query_duckdb", "WORKSPACE_DIR", "list_files", "workspace_path", "load_csv", "load_excel"), ls(all.names = TRUE)))
.nb_has_err <- !is.null(.nb_err)
.nb_err_msg <- .nb_err
rm(list = intersect(c(".nb_err"), ls(all.names = TRUE)))
save.image(file = "{rdata_esc}")
if (.nb_has_err) {{
  cat(paste0("R Error: ", .nb_err_msg, "\\n"), file = stderr())
  quit(status = 1)
}}
"""
            status = "ok"
            try:
                from views.notebooks.r_duckdb_bridge import NotebookDuckDBBridge

                def _run_proc(bridge_url: str) -> subprocess.CompletedProcess[str]:
                    with open(runner_path, "w", encoding="utf-8") as f:
                        f.write(runner_code.replace("__NB_BRIDGE_URL__", bridge_url))
                    return subprocess.run(
                        [rscript_bin, "--vanilla", runner_path],
                        capture_output=True,
                        text=True,
                        timeout=max(5, min(timeout_seconds, 180)),
                        cwd=self.workdir,
                    )

                if user is not None:
                    with NotebookDuckDBBridge(user, notebook_id, audit_events) as bridge:
                        proc = _run_proc(bridge.base_url)
                else:
                    proc = _run_proc("")
                if proc.stdout:
                    outputs.append(
                        {
                            "output_type": "stream",
                            "name": "stdout",
                            "text": proc.stdout,
                        }
                    )
                if proc.returncode != 0:
                    status = "error"
                    err_msg = (proc.stderr or "Erro na execução R").strip()
                    outputs.append(
                        {
                            "output_type": "error",
                            "ename": "RExecutionError",
                            "evalue": err_msg,
                            "traceback": err_msg.splitlines(),
                        }
                    )
                elif proc.stderr:
                    outputs.append(
                        {
                            "output_type": "stream",
                            "name": "stderr",
                            "text": proc.stderr,
                        }
                    )
            except subprocess.TimeoutExpired:
                status = "error"
                outputs.append(
                    {
                        "output_type": "error",
                        "ename": "TimeoutError",
                        "evalue": f"Execução R excedeu o limite de {timeout_seconds}s.",
                        "traceback": [f"TimeoutError: exceeded {timeout_seconds}s"],
                    }
                )

            for csv_file in sorted(glob.glob(os.path.join(self.workdir, "table_*.csv"))):
                try:
                    if os.path.getsize(csv_file) > 0:
                        import pandas as pd

                        df_r = pd.read_csv(csv_file)
                        outputs.append(
                            {
                                "output_type": "display_data",
                                "data": {
                                    "application/vnd.analytics.perspective+json": _df_to_perspective_payload(
                                        df_r, max_rows=5000
                                    ),
                                    "text/html": (
                                        f'<div class="nb-df-wrap">'
                                        f'{df_r.head(100).to_html(classes="nb-df", border=0)}'
                                        f"</div>"
                                    ),
                                    "text/plain": repr(df_r.head(20)),
                                },
                                "metadata": {},
                            }
                        )
                except Exception:
                    pass

            for png_file in sorted(glob.glob(os.path.join(self.workdir, "plot_*.png"))):
                try:
                    if os.path.getsize(png_file) > 100:
                        with open(png_file, "rb") as pf:
                            b64 = base64.b64encode(pf.read()).decode("ascii")
                        outputs.append(
                            {
                                "output_type": "display_data",
                                "data": {
                                    "image/png": b64,
                                    "text/plain": "<R Plot>",
                                },
                                "metadata": {},
                            }
                        )
                except OSError:
                    pass

            duration_ms = round((time.monotonic() - start) * 1000.0, 2)
            return {
                "execution_count": exec_count,
                "outputs": outputs,
                "status": status,
                "duration_ms": duration_ms,
                "audit_events": audit_events,
            }


class NotebookKernelManager:
    """Manages per-user, per-notebook Python and R stateful kernel sessions
    with automatic TTL eviction and session caps.
    """

    def __init__(self):
        self._lock = threading.Lock()
        self._python_sessions: dict[tuple[str, str], PythonKernelSession] = {}
        self._r_sessions: dict[tuple[str, str], RKernelSession] = {}

    def _session_key(self, user: UserContext, notebook_id: str) -> tuple[str, str]:
        return (str(user.user_id or user.username), str(notebook_id or "default"))

    def _evict_expired_locked(self) -> None:
        now = time.monotonic()
        expired_py = [
            k for k, s in self._python_sessions.items()
            if now - s.last_used > _SESSION_TTL_SECONDS
        ]
        for k in expired_py:
            self._python_sessions.pop(k, None)

        if len(self._python_sessions) > _MAX_SESSIONS_PER_KERNEL:
            oldest = sorted(self._python_sessions.items(), key=lambda kv: kv[1].last_used)
            for k, _ in oldest[: len(self._python_sessions) - _MAX_SESSIONS_PER_KERNEL]:
                self._python_sessions.pop(k, None)

        expired_r = [
            k for k, s in self._r_sessions.items()
            if now - s.last_used > _SESSION_TTL_SECONDS
        ]
        for k in expired_r:
            sess = self._r_sessions.pop(k, None)
            if sess:
                sess.cleanup()

        if len(self._r_sessions) > _MAX_SESSIONS_PER_KERNEL:
            oldest_r = sorted(self._r_sessions.items(), key=lambda kv: kv[1].last_used)
            for k, sess in oldest_r[: len(self._r_sessions) - _MAX_SESSIONS_PER_KERNEL]:
                self._r_sessions.pop(k, None)
                sess.cleanup()

    def available_kernels(self) -> list[dict[str, Any]]:
        rscript = resolve_rscript_bin()
        r_version = ""
        if rscript:
            try:
                res = subprocess.run(
                    [rscript, "--version"],
                    capture_output=True,
                    text=True,
                    timeout=3,
                )
                r_version = (res.stdout or res.stderr or "").strip().splitlines()[0]
            except Exception:
                r_version = "R"

        return [
            {
                "id": "python",
                "display_name": f"Python {sys.version_info.major}.{sys.version_info.minor}",
                "language": "python",
                "available": True,
                "version": sys.version.split()[0],
            },
            {
                "id": "r",
                "display_name": "R",
                "language": "r",
                "available": bool(rscript),
                "version": r_version or "Não instalado",
            },
        ]

    @staticmethod
    def _sanitize_result(result: dict[str, Any]) -> dict[str, Any]:
        """Redacts host filesystem paths and internal frames from notebook outputs."""
        try:
            from core.messaging import sanitize_notebook_error, sanitize_paths

            outputs = result.get("outputs")
            if isinstance(outputs, list):
                for out in outputs:
                    if not isinstance(out, dict):
                        continue
                    otype = out.get("output_type")
                    if otype == "error":
                        ename, evalue, tb = sanitize_notebook_error(
                            str(out.get("ename", "Error")),
                            str(out.get("evalue", "")),
                            list(out.get("traceback") or []),
                        )
                        out["ename"] = ename
                        out["evalue"] = evalue
                        out["traceback"] = tb
                    elif otype == "stream" and out.get("name") == "stderr":
                        out["text"] = sanitize_paths(str(out.get("text", "")))
            if isinstance(result.get("html"), str):
                result["html"] = sanitize_paths(result["html"])
        except Exception:
            pass
        return result

    def execute_cell(
        self,
        user: UserContext,
        notebook_id: str,
        kernel: str,
        code: str,
        timeout_seconds: int = 60,
    ) -> dict[str, Any]:
        key = self._session_key(user, notebook_id)
        if kernel == "r":
            with self._lock:
                self._evict_expired_locked()
                session = self._r_sessions.get(key)
                if session is None:
                    session = RKernelSession()
                    self._r_sessions[key] = session
            res = session.execute(
                code,
                timeout_seconds=timeout_seconds,
                user=user,
                notebook_id=notebook_id,
            )
            return self._sanitize_result(res)

        with self._lock:
            self._evict_expired_locked()
            py_session = self._python_sessions.get(key)
            if py_session is None:
                py_session = PythonKernelSession(user)
                self._python_sessions[key] = py_session
            else:
                py_session.user = user
        return self._sanitize_result(py_session.execute(code, notebook_id=notebook_id))

    def handle_widget_event(
        self,
        user: UserContext,
        notebook_id: str,
        widget_id: str,
        values: dict[str, Any] | None = None,
        value: Any = None,
        event_type: str = "change",
    ) -> dict[str, Any]:
        key = self._session_key(user, notebook_id)
        with self._lock:
            self._evict_expired_locked()
            py_session = self._python_sessions.get(key)
        if py_session is None:
            return {
                "status": "stale",
                "html": '<div class="nb-cb-err">Sessão do kernel não encontrada. Reexecute a célula (ou clique em Atualizar Voilà).</div>',
                "duration_ms": 0.0,
            }
        return self._sanitize_result(
            py_session.handle_widget_event(
                widget_id=widget_id,
                values=values,
                value=value,
                event_type=event_type,
            )
        )

    def complete_code(
        self,
        user: UserContext,
        notebook_id: str,
        kernel: str,
        code: str,
        cursor_pos: int,
    ) -> dict[str, Any]:
        from views.notebooks.completer import complete_python, complete_r

        key = self._session_key(user, notebook_id)
        if kernel == "r":
            with self._lock:
                r_sess = self._r_sessions.get(key)
            symbols: list[str] = []
            df_cols: dict[str, list[str]] = {}
            if r_sess and os.path.exists(r_sess.rdata_path):
                rscript = resolve_rscript_bin()
                if rscript:
                    try:
                        esc = r_sess.rdata_path.replace("\\", "/")
                        probe = (
                            f'e <- new.env(); load("{esc}", envir=e); '
                            f'nms <- ls(e); '
                            f'cat("OBJS:", paste(nms, collapse=","), "\\n", sep=""); '
                            f'for (n in nms) {{ o <- get(n, envir=e); if (is.data.frame(o)) '
                            f'cat("DF:", n, ":", paste(names(o), collapse=","), "\\n", sep="") }}'
                        )
                        proc = subprocess.run(
                            [rscript, "--vanilla", "-e", probe],
                            capture_output=True,
                            text=True,
                            timeout=3,
                        )
                        for line in (proc.stdout or "").splitlines():
                            if line.startswith("OBJS:"):
                                symbols = [s for s in line[5:].split(",") if s]
                            elif line.startswith("DF:"):
                                rest = line[3:]
                                if ":" in rest:
                                    dn, cs = rest.split(":", 1)
                                    df_cols[dn] = [c for c in cs.split(",") if c]
                    except Exception:
                        pass
            return complete_r(code, cursor_pos, df_columns=df_cols, symbols=symbols)

        with self._lock:
            py_session = self._python_sessions.get(key)
            if py_session is None:
                py_session = PythonKernelSession(user)
                self._python_sessions[key] = py_session
        try:
            raw_tbls = repository.list_tables(user)
            table_names = [
                str(t["table"]) if isinstance(t, dict) and "table" in t else str(t)
                for t in raw_tbls
            ]
        except Exception:
            table_names = []
        return complete_python(code, cursor_pos, py_session.namespace, table_names=table_names)

    def restart_kernel(self, user: UserContext, notebook_id: str, kernel: str) -> dict[str, Any]:
        key = self._session_key(user, notebook_id)
        with self._lock:
            if kernel == "r":
                session = self._r_sessions.get(key)
                if session:
                    session.restart()
            else:
                py_session = self._python_sessions.get(key)
                if py_session:
                    py_session.restart()
        return {"restarted": True, "kernel": kernel, "notebook_id": notebook_id}


kernel_manager = NotebookKernelManager()
