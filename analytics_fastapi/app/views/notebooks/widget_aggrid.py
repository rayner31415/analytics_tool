"""Offline **AG Grid Community v32** widget for Notebook Studio.

Loads `ag-grid-community.min.js` directly from the app's local `/js/aggrid/`
static asset (zero CDN dependency, 100% offline/intranet compatible) and syncs
cell edits live back to Python (`grid.df`, `.on_cell_change()`, `.observe()`).
"""

from __future__ import annotations

import html
import json
from typing import Any, Callable

from views.notebooks.widgets_shim import _BaseWidget, _register_if_active


def _json_safe(val: Any) -> Any:
    if val is None:
        return None
    if isinstance(val, float) and val != val:
        return None
    if hasattr(val, "item") and callable(val.item):
        try:
            return _json_safe(val.item())
        except Exception:
            pass
    if hasattr(val, "isoformat"):
        try:
            return val.isoformat()
        except Exception:
            return str(val)
    return val


class AgGrid(_BaseWidget):
    """Interactive AG Grid Community widget synced live to a `pandas.DataFrame`."""

    def __init__(
        self,
        data: Any = None,
        *,
        column_defs: list[dict[str, Any]] | None = None,
        grid_options: dict[str, Any] | None = None,
        editable: bool = True,
        pagination: bool = True,
        pagination_page_size: int = 50,
        floating_filter: bool = True,
        height: int = 440,
        description: str = "AG Grid",
    ):
        self.editable = bool(editable)
        self.pagination = bool(pagination)
        self.pagination_page_size = max(10, int(pagination_page_size))
        self.floating_filter = bool(floating_filter)
        self.height = max(220, int(height))
        self._custom_col_defs = column_defs
        self._grid_options = dict(grid_options or {})
        self._columns: list[str] = []
        self._rows: list[dict[str, Any]] = []
        self._cell_callbacks: list[Callable[..., Any]] = []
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
                for rec in data.to_dict(orient="records")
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
                for rec in data
            ]
            return
        self._columns = ["value"]
        self._rows = [{"value": _json_safe(data)}]

    def _build_col_defs(self) -> list[dict[str, Any]]:
        if self._custom_col_defs is not None:
            return self._custom_col_defs
        defs: list[dict[str, Any]] = []
        for col in self._columns:
            sample = next(
                (r.get(col) for r in self._rows[:80] if r.get(col) not in (None, "")),
                None,
            )
            flt: str | bool = "agTextColumnFilter"
            if isinstance(sample, bool):
                flt = False
            elif isinstance(sample, (int, float)):
                flt = "agNumberColumnFilter"
            defs.append(
                {
                    "field": col,
                    "headerName": col,
                    "editable": self.editable,
                    "sortable": True,
                    "resizable": True,
                    "filter": flt,
                    "floatingFilter": self.floating_filter and bool(flt),
                }
            )
        return defs

    def to_dataframe(self) -> Any:
        try:
            import pandas as pd

            return pd.DataFrame(self._rows, columns=self._columns)
        except Exception:
            return list(self._rows)

    @property
    def df(self) -> Any:
        return self.to_dataframe()

    def on_cell_change(self, callback: Callable[..., Any]) -> None:
        """Registers `callback(row_index, col, old_value, new_value, df)`."""
        if callable(callback):
            self._cell_callbacks.append(callback)
            _register_if_active(self)

    def _has_live_callbacks(self) -> bool:
        return True

    def _repr_html_(self) -> str:
        return f'{self.to_html()}<div id="{self.widget_id}_out" class="nb-ag-cb-out"></div>'

    def fire_change(self, new_raw_value: Any) -> list[Any]:
        event = new_raw_value
        if isinstance(event, str):
            try:
                event = json.loads(event)
            except Exception:
                return []

        results: list[Any] = []
        changed_info: dict[str, Any] = {}

        if isinstance(event, dict) and event.get("op") == "cell_edit":
            r = int(event.get("row", -1))
            col = str(event.get("col", ""))
            if 0 <= r < len(self._rows) and col in self._columns:
                old_val = self._rows[r].get(col)
                new_val = event.get("value")
                self._rows[r][col] = new_val
                changed_info = {
                    "op": "cell_edit",
                    "row": r,
                    "col": col,
                    "old": old_val,
                    "new": new_val,
                }
                df_now = self.to_dataframe()
                for cb in list(self._cell_callbacks):
                    res = cb(r, col, old_val, new_val, df_now)
                    if res is not None:
                        results.append(res)

        old_df = self.value
        new_df = self.to_dataframe()
        self.value = new_df
        change = {"name": "value", "old": old_df, "new": new_df, "owner": self, **changed_info}
        for fn in list(self._observers):
            res = fn(change)
            if res is not None:
                results.append(res)
        # Keep grid mounted with zero flicker unless a callback explicitly outputs HTML.
        return results

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        wid = self.widget_id
        col_defs_json = json.dumps(self._build_col_defs(), ensure_ascii=False)
        rows_json = json.dumps(self._rows, ensure_ascii=False)
        extra_opts_json = json.dumps(self._grid_options, ensure_ascii=False)
        title = html.escape(self.description)

        return f"""
<div class="nb-aggrid" id="{wid}_wrap">
  <style>
    .nb-aggrid{{font-family:inherit;outline:none;}}
    .nb-ag-bar{{display:flex;align-items:center;justify-content:flex-end;gap:6px;padding:0 2px 6px;}}
    .nb-ag-search{{background:var(--nb-bg,#18181b);color:var(--nb-fg,#f4f4f5);border:1px solid var(--nb-border,rgba(255,255,255,0.14));border-radius:6px;padding:4px 8px;font-size:11.5px;width:190px;outline:none;margin-right:auto;}}
    .nb-ag-btn{{background:transparent;color:var(--nb-fg,#f4f4f5);opacity:0.75;border:1px solid var(--nb-border,rgba(255,255,255,0.14));border-radius:6px;padding:3px 9px;font-size:11px;cursor:pointer;}}
    .nb-ag-btn:hover{{opacity:1;border-color:var(--nb-accent,#6366f1);}}
    .nb-ag-box{{width:100%;height:{self.height}px;border-radius:8px;overflow:hidden;border:1px solid var(--nb-border,rgba(255,255,255,0.12));}}
    .nb-ag-cb-out{{padding-top:6px;}}
  </style>
  <div class="nb-ag-bar">
    <input id="{wid}_q" class="nb-ag-search" placeholder="Busca rápida em {title}..."/>
    <span style="font-size:11px;opacity:0.65;">{len(self._rows)} linhas × {len(self._columns)} col.</span>
    <button type="button" class="nb-ag-btn" id="{wid}_csv" title="Exportar CSV">⇩ CSV</button>
  </div>
  <div id="{wid}_grid" class="nb-ag-box"></div>
  <script>
  (function(){{
    var gridDiv = document.getElementById('{wid}_grid');
    if (!gridDiv) return;
    var cs = (getComputedStyle(document.documentElement).colorScheme || '').toLowerCase();
    var isDark = cs.indexOf('dark') >= 0
      || (cs.indexOf('light') < 0 && window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches);
    gridDiv.classList.add(isDark ? 'ag-theme-quartz-dark' : 'ag-theme-quartz');

    function emit(payload) {{
      if (window._nbEmitWidgetChange) window._nbEmitWidgetChange('{wid}', JSON.stringify(payload));
    }}

    var scriptInjected = false;
    var retries = 0;
    function loadAgGridScript() {{
      if (scriptInjected) return;
      scriptInjected = true;
      var origin = '';
      try {{ origin = window.parent.location.origin; }} catch (e) {{}}
      if (!origin || origin === 'null') origin = window.location.origin;
      var s = document.createElement('script');
      s.src = origin + '/js/aggrid/ag-grid-community.min.js';
      s.onload = function() {{ mount(); }};
      s.onerror = function() {{
        gridDiv.innerHTML = '<div style="padding:16px;color:#ef4444;font-size:12px;">Não foi possível carregar ' + s.src + '. Faça um rebuild / restart do Flutter Web.</div>';
      }};
      document.head.appendChild(s);
    }}

    function mount() {{
      if (typeof agGrid === 'undefined' || !agGrid.createGrid) {{
        retries++;
        if (retries === 2) loadAgGridScript();
        if (retries < 40) {{
          setTimeout(mount, 120);
        }} else {{
          gridDiv.innerHTML = '<div style="padding:16px;color:#ef4444;font-size:12px;">AG Grid não carregou. Recarregue o aplicativo (Ctrl+F5).</div>';
        }}
        return;
      }}
      var extraOpts = {extra_opts_json};
      var opts = Object.assign({{
        columnDefs: {col_defs_json},
        rowData: {rows_json},
        pagination: {'true' if self.pagination else 'false'},
        paginationPageSize: {self.pagination_page_size},
        paginationPageSizeSelector: [25, 50, 100, 250],
        defaultColDef: {{
          sortable: true,
          resizable: true,
          editable: {'true' if self.editable else 'false'},
          minWidth: 90,
        }},
        onCellValueChanged: function(ev) {{
          emit({{
            op: 'cell_edit',
            row: ev.node.rowIndex,
            col: ev.colDef.field,
            value: ev.newValue,
          }});
        }},
      }}, extraOpts);
      var api = agGrid.createGrid(gridDiv, opts);
      var qEl = document.getElementById('{wid}_q');
      if (qEl) qEl.oninput = function(e) {{ api.setGridOption('quickFilterText', e.target.value); }};
      var csvEl = document.getElementById('{wid}_csv');
      if (csvEl) csvEl.onclick = function() {{ api.exportDataAsCsv({{ fileName: 'aggrid.csv' }}); }};
    }}
    mount();
  }})();
  </script>
</div>"""


def ag_grid(
    data: Any = None,
    *,
    column_defs: list[dict[str, Any]] | None = None,
    grid_options: dict[str, Any] | None = None,
    editable: bool = True,
    pagination: bool = True,
    pagination_page_size: int = 50,
    floating_filter: bool = True,
    height: int = 440,
    description: str = "AG Grid",
) -> AgGrid:
    """Factory helper for creating an offline AG Grid Community widget."""
    return AgGrid(
        data,
        column_defs=column_defs,
        grid_options=grid_options,
        editable=editable,
        pagination=pagination,
        pagination_page_size=pagination_page_size,
        floating_filter=floating_filter,
        height=height,
        description=description,
    )
