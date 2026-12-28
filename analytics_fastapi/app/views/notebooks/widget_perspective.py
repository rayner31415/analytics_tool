"""Live editable **Perspective** widget (`perspective_editor`) for Notebook Studio.

Renders a `pandas.DataFrame` inside Perspective with `editable: true` on the
Datagrid plugin. Any cell edit (or clicking **Sincronizar DF**) calls the
existing `/api/notebooks/widget-event` endpoint, updates `editor.df` in Python,
and renders any Matplotlib chart / HTML / text returned by `.on_update(fn)`
callbacks live directly below the grid.
"""

from __future__ import annotations

import json
import math
from typing import Any, Callable

from views.notebooks.widgets_shim import _BaseWidget, _register_if_active


def _json_safe(val: Any) -> Any:
    if val is None:
        return None
    if isinstance(val, float) and (math.isnan(val) or math.isinf(val)):
        return None
    if hasattr(val, "isoformat"):
        try:
            return val.isoformat()
        except Exception:
            return str(val)
    if hasattr(val, "item") and callable(val.item):
        try:
            return _json_safe(val.item())
        except Exception:
            return str(val)
    return val


class PerspectiveEditor(_BaseWidget):
    """Editable Perspective Datagrid synced live with Python callbacks."""

    def __init__(
        self,
        data: Any = None,
        *,
        editable: bool = True,
        max_rows: int = 5000,
        description: str = "Perspective Editável",
    ):
        self.editable = bool(editable)
        self.max_rows = max(1, int(max_rows))
        self._columns: list[str] = []
        self._rows: list[dict[str, Any]] = []
        self._update_callbacks: list[Callable[..., Any]] = []
        self._load_data(data)
        super().__init__(value=self.to_dataframe(), description=description)

    def _load_data(self, data: Any) -> None:
        if data is None:
            self._columns = []
            self._rows = []
            return
        if hasattr(data, "columns") and hasattr(data, "to_dict"):
            self._columns = [str(c) for c in data.columns]
            self._rows = [
                {str(k): _json_safe(v) for k, v in rec.items()}
                for rec in data.head(self.max_rows).to_dict(orient="records")
            ]
            return
        if isinstance(data, list) and data and isinstance(data[0], dict):
            cols: list[str] = []
            for rec in data:
                for k in rec.keys():
                    ks = str(k)
                    if ks not in cols:
                        cols.append(ks)
            self._columns = cols
            self._rows = [
                {c: _json_safe(rec.get(c)) for c in cols}
                for rec in data[: self.max_rows]
            ]
            return
        self._columns = ["value"]
        self._rows = [{"value": _json_safe(data)}]

    def to_dataframe(self) -> Any:
        try:
            import pandas as pd

            return pd.DataFrame(self._rows, columns=self._columns)
        except Exception:
            return list(self._rows)

    @property
    def df(self) -> Any:
        return self.to_dataframe()

    def on_update(self, callback: Callable[[Any], Any]) -> None:
        """Registers `callback(df_atual)` triggered whenever the grid is edited."""
        if callable(callback):
            self._update_callbacks.append(callback)
            _register_if_active(self)

    def _has_live_callbacks(self) -> bool:
        return True

    def _render_callback_results_html(self, results: list[Any]) -> str:
        """Converts callback return values + open Matplotlib figures into HTML."""
        import base64
        import html as _html
        import io

        parts: list[str] = []
        for res in results:
            if res is None:
                continue
            if hasattr(res, "_repr_html_"):
                parts.append(str(res._repr_html_()))
            else:
                parts.append(f"<pre>{_html.escape(str(res))}</pre>")
        try:
            import matplotlib.pyplot as _plt

            for fig_num in _plt.get_fignums():
                fig = _plt.figure(fig_num)
                buf = io.BytesIO()
                fig.savefig(
                    buf,
                    format="png",
                    dpi=130,
                    bbox_inches="tight",
                    facecolor=fig.get_facecolor(),
                )
                b64 = base64.b64encode(buf.getvalue()).decode("ascii")
                parts.append(
                    f'<div class="nb-cb-img"><img src="data:image/png;base64,{b64}" '
                    f'style="max-width:100%;height:auto;border-radius:6px;background:#fff;padding:6px;"/></div>'
                )
            if _plt.get_fignums():
                _plt.close("all")
        except Exception:
            pass
        return "".join(parts)

    def to_perspective_payload(self) -> dict[str, Any]:
        initial_html = ""
        if self._update_callbacks:
            df_now = self.to_dataframe()
            init_results: list[Any] = []
            for cb in list(self._update_callbacks):
                try:
                    res = cb(df_now)
                    if res is not None:
                        init_results.append(res)
                except Exception as exc:
                    init_results.append(f"Erro no callback inicial: {exc}")
            initial_html = self._render_callback_results_html(init_results)

        return {
            "rows": self._rows,
            "columns": self._columns,
            "total_rows": len(self._rows),
            "total_cols": len(self._columns),
            "truncated": False,
            "widget_id": self.widget_id,
            "editable": self.editable,
            "title": self.description,
            "initial_html": initial_html,
        }

    def fire_change(self, new_raw_value: Any) -> list[Any]:
        event = new_raw_value
        if isinstance(event, str):
            try:
                event = json.loads(event)
            except Exception:
                return []

        if isinstance(event, dict) and event.get("op") == "sync_rows":
            raw_rows = event.get("rows")
            if isinstance(raw_rows, list):
                self._rows = [
                    {str(k): _json_safe(v) for k, v in rec.items()}
                    for rec in raw_rows
                    if isinstance(rec, dict)
                ]
                if self._rows and not self._columns:
                    self._columns = list(self._rows[0].keys())
        elif isinstance(event, list):
            self._rows = [
                {str(k): _json_safe(v) for k, v in rec.items()}
                for rec in event
                if isinstance(rec, dict)
            ]

        old_df = self.value
        new_df = self.to_dataframe()
        self.value = new_df

        results: list[Any] = []
        for cb in list(self._update_callbacks):
            res = cb(new_df)
            if res is not None:
                results.append(res)

        change = {
            "name": "value",
            "old": old_df,
            "new": new_df,
            "owner": self,
            "op": "sync_rows",
        }
        for fn in list(self._observers):
            res = fn(change)
            if res is not None:
                results.append(res)
        return results

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        return f"<pre>PerspectiveEditor({len(self._rows)} linhas × {len(self._columns)} colunas)</pre>"


def perspective_editor(
    data: Any = None,
    *,
    editable: bool = True,
    max_rows: int = 5000,
    description: str = "Perspective Editável",
) -> PerspectiveEditor:
    """Factory helper for creating a live editable Perspective grid widget."""
    return PerspectiveEditor(
        data,
        editable=editable,
        max_rows=max_rows,
        description=description,
    )

