"""Modular handler for common IPython/Jupyter magic commands in Python notebooks.

Supported cell magics:
- ``%%time``: runs the cell and prints elapsed wall time.
- ``%%timeit [-n N] [-r R]``: benchmarks the cell with safe iteration caps.
- ``%%latex``: renders the cell body as a KaTeX/LaTeX output block.
- ``%%markdown``: renders the cell body as Markdown (+ LaTeX).

Supported line magics:
- ``%matplotlib [inline|widget|agg|...]``: accepted with confirmation (figures
  are already captured inline; interactive widgets work via ``interact``).
- ``%whos``: lists active session variables with type, size/shape, and preview.
- ``%who``: lists active session variable names.
- ``%display latex|plain``: toggles LaTeX rendering for cell expression results.
- ``%time <statement>`` / ``%timeit [-n N] [-r R] <statement>``.
"""

from __future__ import annotations

import math
import re
import time
from dataclasses import dataclass, field
from typing import Any

_KNOWN_LINE_MAGIC_RE = re.compile(
    r"^\s*%(matplotlib|whos|who|display|time|timeit|load_ext)\b(.*)$",
    re.IGNORECASE,
)
_KNOWN_CELL_MAGIC_RE = re.compile(
    r"^\s*%%(time|timeit|latex|markdown)\b(.*)$",
    re.IGNORECASE,
)

# Internal names excluded from %who / %whos listings
_HIDDEN_NS_NAMES = {
    "__name__",
    "__builtins__",
    "__doc__",
    "__package__",
    "__loader__",
    "__spec__",
    "WORKSPACE_DIR",
    "HTML",
    "Markdown",
    "IntSlider",
    "FloatSlider",
    "Dropdown",
    "Checkbox",
    "Text",
    "Button",
    "VBox",
    "HBox",
    "interact",
    "list_tables",
    "list_tables_info",
    "query_duckdb",
    "list_files",
    "workspace_path",
    "load_csv",
    "load_excel",
    "display",
    "np",
    "pd",
    "plt",
}


@dataclass
class PreprocessedMagics:
    """Result of scanning a Python cell for leading Jupyter magics."""

    code: str
    cell_magic: str | None = None
    cell_magic_args: str = ""
    line_magics: list[tuple[str, str]] = field(default_factory=list)


def _parse_timeit_opts(args_str: str) -> tuple[int, int, str]:
    """Parses optional ``-n N`` and ``-r R`` flags with safe execution caps."""
    loops = 10
    repeats = 3
    remaining = args_str or ""

    m_n = re.search(r"-n\s*(\d+)", remaining)
    if m_n:
        loops = max(1, min(1000, int(m_n.group(1))))
        remaining = remaining[: m_n.start()] + remaining[m_n.end() :]

    m_r = re.search(r"-r\s*(\d+)", remaining)
    if m_r:
        repeats = max(1, min(7, int(m_r.group(1))))
        remaining = remaining[: m_r.start()] + remaining[m_r.end() :]

    return loops, repeats, remaining.strip()


def format_duration(seconds: float) -> str:
    if seconds < 1e-3:
        return f"{seconds * 1e6:.1f} µs"
    if seconds < 1.0:
        return f"{seconds * 1e3:.2f} ms"
    return f"{seconds:.3f} s"


def _bracket_balance(text: str) -> int:
    """Returns net open bracket/paren/brace depth outside quotes."""
    depth = 0
    in_quote: str | None = None
    escaped = False
    for ch in text:
        if escaped:
            escaped = False
            continue
        if in_quote:
            if ch == "\\":
                escaped = True
            elif ch == in_quote:
                in_quote = None
            continue
        if ch in ("'", '"'):
            in_quote = ch
        elif ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
    return depth


def preprocess_python_magics(code: str) -> PreprocessedMagics:
    """Extracts supported line magics (including inline/multiline `%timeit` /
    `%time` anywhere in the cell) and an optional leading cell magic.
    """
    if not code:
        return PreprocessedMagics(code="")

    lines = code.splitlines()
    line_magics: list[tuple[str, str]] = []
    body_lines: list[str] = []
    idx = 0
    seen_code = False

    while idx < len(lines):
        line = lines[idx]
        stripped = line.strip()
        if not stripped:
            if seen_code:
                body_lines.append(line)
            idx += 1
            continue

        if not seen_code:
            cm = _KNOWN_CELL_MAGIC_RE.match(stripped)
            if cm:
                return PreprocessedMagics(
                    code="\n".join(lines[idx + 1 :]),
                    cell_magic=cm.group(1).lower(),
                    cell_magic_args=cm.group(2).strip(),
                    line_magics=line_magics,
                )

        # Match known line magics even after regular code lines (e.g. Cell 3 of PDSH)
        lm = _KNOWN_LINE_MAGIC_RE.match(stripped)
        if lm and line.lstrip() == line.strip() and not line.startswith((" ", "\t")):
            magic_name = lm.group(1).lower()
            magic_args = lm.group(2).strip()
            # Collect continuation lines for multiline `%timeit (...)` / `%time (...)`
            if magic_name in {"time", "timeit"}:
                chunk = magic_args
                while idx + 1 < len(lines) and (
                    _bracket_balance(chunk) > 0 or chunk.rstrip().endswith("\\")
                ):
                    idx += 1
                    chunk = chunk + "\n" + lines[idx]
                magic_args = chunk.strip()
            line_magics.append((magic_name, magic_args))
            idx += 1
            continue

        seen_code = True
        body_lines.append(line)
        idx += 1

    return PreprocessedMagics(
        code="\n".join(body_lines),
        line_magics=line_magics,
    )


def strip_magics_for_security(code: str) -> str:
    """Removes known magic headers so security AST checks still inspect the
    actual Python body inside ``%%time``, ``%%timeit``, or after ``%matplotlib``.
    Returns empty string for pure markup magics (``%%latex`` / ``%%markdown``).
    """
    parsed = preprocess_python_magics(code)
    if parsed.cell_magic in {"latex", "markdown"}:
        return ""
    parts: list[str] = []
    for name, args in parsed.line_magics:
        if name in {"time", "timeit"}:
            _, _, stmt = _parse_timeit_opts(args) if name == "timeit" else (1, 1, args)
            if stmt:
                parts.append(stmt)
    if parsed.code.strip():
        parts.append(parsed.code)
    return "\n".join(parts)


def build_whos_rows(namespace: dict[str, Any]) -> list[dict[str, str]]:
    """Builds a structured summary of user-defined session variables."""
    rows: list[dict[str, str]] = []
    for name, val in sorted(namespace.items()):
        if name in _HIDDEN_NS_NAMES or name.startswith("_"):
            continue
        type_name = type(val).__name__
        if type_name in {"function", "module", "type", "builtin_function_or_method"}:
            continue

        size_info = "-"
        if hasattr(val, "shape"):
            try:
                size_info = f"shape={tuple(val.shape)}"
            except Exception:
                pass
        elif isinstance(val, (list, tuple, set, dict, str, bytes)):
            size_info = f"len={len(val)}"

        preview = repr(val).replace("\n", " ")
        if len(preview) > 80:
            preview = preview[:77] + "..."

        rows.append(
            {
                "Variável": name,
                "Tipo": type_name,
                "Tamanho": size_info,
                "Prévia": preview,
            }
        )
    return rows


def format_whos_text(rows: list[dict[str, str]]) -> str:
    if not rows:
        return "Nenhuma variável de usuário definida na sessão."
    header = f"{'Variável':<22} {'Tipo':<16} {'Tamanho':<18} Prévia"
    sep = "-" * 78
    lines = [header, sep]
    for r in rows:
        lines.append(
            f"{r['Variável']:<22} {r['Tipo']:<16} {r['Tamanho']:<18} {r['Prévia']}"
        )
    return "\n".join(lines)


def run_benchmark(
    code: str,
    namespace: dict[str, Any],
    args_str: str = "",
) -> str:
    """Runs a safe repeated benchmark for ``%%timeit`` / ``%timeit``."""
    loops, repeats, _ = _parse_timeit_opts(args_str)
    compiled = compile(code, "<timeit>", "exec")
    run_means: list[float] = []

    for _ in range(repeats):
        t0 = time.perf_counter()
        for _ in range(loops):
            exec(compiled, namespace)
        run_means.append((time.perf_counter() - t0) / loops)

    mean = sum(run_means) / len(run_means)
    variance = sum((x - mean) ** 2 for x in run_means) / len(run_means)
    std = math.sqrt(variance)
    return (
        f"{format_duration(mean)} ± {format_duration(std)} per loop "
        f"(média ± desv. pad. de {repeats} execuções, {loops} loops cada)"
    )


def format_latex_markdown(expr_or_text: str, is_block: bool = True) -> str:
    cleaned = expr_or_text.strip()
    if cleaned.startswith("$") and cleaned.endswith("$"):
        return cleaned
    return f"$$\n{cleaned}\n$$" if is_block else f"${cleaned}$"


def object_to_latex_markdown(obj: Any) -> str | None:
    """Attempts to extract a LaTeX representation from a Python object."""
    if hasattr(obj, "_repr_latex_") and callable(obj._repr_latex_):
        try:
            res = obj._repr_latex_()
            if isinstance(res, str) and res.strip():
                return res.strip()
        except Exception:
            pass
    if isinstance(obj, str) and ("\\" in obj or "$" in obj):
        return format_latex_markdown(obj)
    return None

