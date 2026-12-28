"""Interactive `Spreadsheet` widget powered by **Jspreadsheet CE v4** (MIT).

Provides a fast, full-featured, Excel-like spreadsheet inside Notebook Studio:
- Default **1000 rows × 26 columns** (`A`–`Z`); auto-expands when the DataFrame
  is larger.
- Smooth native editing, drag selection, fill-handle autofill (with relative
  formula shifting), `Ctrl+C` / `Ctrl+V`, `Ctrl+Z` / `Ctrl+Y`, sorting, search,
  pagination, column resizing, frozen columns, and right-click context menu.
- Built-in column editors: `text`, `numeric`, `dropdown`, `checkbox`,
  `calendar`, `color`, `html`, `image` (also auto-inferred from `column_widgets`
  and `column_types`).
- Built-in Excel formulas (`=SUM(A1:A5)`, `=AVG(...)`, `=IF(...)`, `=B1*C1`, etc.).
- Follows the system Light/Dark theme automatically (no manual theme button).
- Zero-flicker live sync back to Python (`sheet.df` / `sheet.to_dataframe()`,
  `.on_cell_change(...)`, `.observe(...)`, and `interact(...)`).
"""

from __future__ import annotations

import html
import json
import re
from typing import Any, Callable

from views.notebooks.widgets_shim import _BaseWidget, _register_if_active


def _col_index_to_letter(idx: int) -> str:
    out = ""
    n = idx
    while n >= 0:
        out = chr(ord("A") + (n % 26)) + out
        n = n // 26 - 1
    return out


def _coerce_value(raw_val: Any) -> Any:
    if not isinstance(raw_val, str):
        return raw_val
    s = raw_val.strip()
    if s.startswith("="):
        return s
    if s.lower() in {"true", "false"}:
        return s.lower() == "true"
    if re.match(r"^-?\d+$", s):
        return int(s)
    if re.match(r"^-?\d+[.,]\d+$", s):
        try:
            return float(s.replace(",", "."))
        except ValueError:
            pass
    return raw_val


class Spreadsheet(_BaseWidget):
    """Jspreadsheet CE v4 DataFrame editor with live Python callback sync."""

    def __init__(
        self,
        data: Any = None,
        *,
        column_types: dict[str, dict[str, Any]] | None = None,
        column_widgets: dict[str, Callable[[int, Any], _BaseWidget]] | None = None,
        cell_widgets: dict[tuple[int, str], _BaseWidget] | None = None,
        default_rows: int = 1000,
        default_cols: int = 26,
        pagination: int = 50,
        search: bool = True,
        height: int = 440,
        description: str = "Planilha",
    ):
        self.default_rows = max(1, int(default_rows))
        self.default_cols = max(1, int(default_cols))
        self.pagination = max(0, int(pagination))
        self.search = bool(search)
        self.height = max(220, int(height))
        self._column_types: dict[str, dict[str, Any]] = dict(column_types or {})
        self._column_widgets: dict[str, Callable[[int, Any], _BaseWidget]] = dict(
            column_widgets or {}
        )
        self._cell_widgets: dict[tuple[int, str], _BaseWidget] = dict(cell_widgets or {})
        self._cell_callbacks: list[Callable[..., Any]] = []
        self._columns: list[str] = []
        self._rows: list[list[Any]] = []
        self._load_data(data)
        super().__init__(value=self.to_dataframe(), description=description)

    @staticmethod
    def _clean_val(val: Any) -> Any:
        if val is None:
            return ""
        if hasattr(val, "item") and callable(val.item):
            try:
                return val.item()
            except Exception:
                pass
        if isinstance(val, float) and val != val:
            return ""
        return val

    def _pad_to_defaults(self) -> None:
        target_cols = max(self.default_cols, len(self._columns))
        while len(self._columns) < target_cols:
            col_name = _col_index_to_letter(len(self._columns))
            if col_name in self._columns:
                col_name = f"{col_name}_{len(self._columns) + 1}"
            self._columns.append(col_name)
        for row in self._rows:
            if len(row) < target_cols:
                row.extend([""] * (target_cols - len(row)))
        target_rows = max(self.default_rows, len(self._rows))
        while len(self._rows) < target_rows:
            self._rows.append([""] * target_cols)

    def _load_data(self, data: Any) -> None:
        if data is None:
            self._columns = []
            self._rows = []
            self._pad_to_defaults()
            return
        if hasattr(data, "columns") and hasattr(data, "values"):
            self._columns = [str(c) for c in data.columns]
            self._rows = [
                [self._clean_val(v) for v in row]
                for row in data.values.tolist()
            ]
            self._pad_to_defaults()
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
                [self._clean_val(rec.get(c, "")) for c in cols]
                for rec in data
            ]
            self._pad_to_defaults()
            return
        self._columns = ["Valor"]
        self._rows = [[self._clean_val(data)]]
        self._pad_to_defaults()

    def _trimmed_data(self) -> tuple[list[str], list[list[Any]]]:
        last_non_empty = -1
        for r in range(len(self._rows) - 1, -1, -1):
            if any(v != "" and v is not None for v in self._rows[r]):
                last_non_empty = r
                break
        if last_non_empty == -1:
            return list(self._columns), []
        return list(self._columns), self._rows[: last_non_empty + 1]

    def to_dataframe(self) -> Any:
        cols, rows = self._trimmed_data()
        try:
            import pandas as pd

            return pd.DataFrame(rows, columns=cols)
        except Exception:
            return [dict(zip(cols, r)) for r in rows]

    @property
    def df(self) -> Any:
        return self.to_dataframe()

    def on_cell_change(self, callback: Callable[..., Any]) -> None:
        """Registers `callback(row, col, old_value, new_value, df)`."""
        if callable(callback):
            self._cell_callbacks.append(callback)
            _register_if_active(self)

    def _has_live_callbacks(self) -> bool:
        return True

    def _repr_html_(self) -> str:
        return f'{self.to_html()}<div id="{self.widget_id}_out" class="nb-jss-cb-out"></div>'

    def _build_jss_columns(self) -> list[dict[str, Any]]:
        """Builds Jspreadsheet column metadata, auto-mapping `column_widgets`
        and explicit `column_types` into native Jspreadsheet editors.
        """
        jss_cols: list[dict[str, Any]] = []
        for col in self._columns:
            cfg: dict[str, Any] = {"title": col, "width": 120}
            if col in self._column_types:
                cfg.update(self._column_types[col])
            elif col in self._column_widgets:
                # Infer native Jspreadsheet column editor from a sample widget instance.
                try:
                    sample_val = self._rows[0][self._columns.index(col)] if self._rows else ""
                    w = self._column_widgets[col](0, sample_val)
                    cls = type(w).__name__
                    if cls == "Checkbox":
                        cfg["type"] = "checkbox"
                    elif cls in {"Dropdown", "Select", "RadioButtons", "ToggleButtons"}:
                        cfg["type"] = "dropdown"
                        cfg["source"] = [str(o) for o in getattr(w, "options", [])]
                    elif cls in {"DatePicker", "DatetimePicker", "NaiveDatetimePicker"}:
                        cfg["type"] = "calendar"
                    elif cls == "ColorPicker":
                        cfg["type"] = "color"
                    elif cls in {"IntSlider", "FloatSlider", "IntText", "FloatText"}:
                        cfg["type"] = "numeric"
                except Exception:
                    pass
            jss_cols.append(cfg)
        return jss_cols

    def fire_change(self, new_raw_value: Any) -> list[Any]:
        event = new_raw_value
        if isinstance(event, str):
            try:
                event = json.loads(event)
            except Exception:
                return []

        results: list[Any] = []
        changed_info: dict[str, Any] = {}

        if isinstance(event, dict):
            op = event.get("op", "cell_edit")
            if op == "cell_edit":
                r = int(event.get("row", -1))
                c = int(event.get("col_idx", -1))
                if 0 <= r < len(self._rows) and 0 <= c < len(self._columns):
                    col_name = self._columns[c]
                    old_val = self._rows[r][c]
                    new_val = _coerce_value(event.get("value", ""))
                    self._rows[r][c] = new_val
                    changed_info = {
                        "op": "cell_edit",
                        "row": r,
                        "col": col_name,
                        "old": old_val,
                        "new": new_val,
                    }
                    df_now = self.to_dataframe()
                    for cb in list(self._cell_callbacks):
                        res = cb(r, col_name, old_val, new_val, df_now)
                        if res is not None:
                            results.append(res)
            elif op == "sync_rows":
                raw_rows = event.get("rows")
                if isinstance(raw_rows, list):
                    self._rows = [
                        [_coerce_value(v) for v in row]
                        for row in raw_rows
                        if isinstance(row, list)
                    ]
                    if event.get("columns") and isinstance(event["columns"], list):
                        self._columns = [str(c) for c in event["columns"]]
                    self._pad_to_defaults()
                    changed_info = {"op": "sync_rows", "rows": len(self._rows)}

        old_df = self.value
        new_df = self.to_dataframe()
        self.value = new_df
        change = {"name": "value", "old": old_df, "new": new_df, "owner": self, **changed_info}
        for fn in list(self._observers):
            res = fn(change)
            if res is not None:
                results.append(res)

        # Return empty list unless a callback explicitly returned HTML/widget output
        # so Jspreadsheet never flickers or reloads on edits.
        return results

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        wid = self.widget_id
        title = html.escape(self.description)
        jss_cols_json = json.dumps(self._build_jss_columns(), ensure_ascii=False)
        jss_data_json = json.dumps(self._rows, ensure_ascii=False)

        return f"""
<div class="nb-jspreadsheet" id="{wid}_jss_wrap">
  <style>
    .nb-jspreadsheet{{border:1px solid rgba(148,163,184,0.3);border-radius:10px;overflow:hidden;background:#0f172a;color:#e2e8f0;}}
    .nb-jss-hdr{{display:flex;align-items:center;justify-content:space-between;padding:7px 12px;background:rgba(30,41,59,0.85);border-bottom:1px solid rgba(148,163,184,0.22);font-size:12px;}}
    .nb-jss-hdr button{{background:rgba(99,102,241,0.2);color:#e0e7ff;border:1px solid rgba(129,140,248,0.45);border-radius:6px;padding:3px 10px;font-size:11px;cursor:pointer;}}
    .nb-jss-hdr button:hover{{background:rgba(99,102,241,0.35);}}
    .nb-jss-body{{overflow:auto;max-height:{self.height}px;}}
    .nb-jss-body .jexcel_container{{font-family:inherit;font-size:12px;width:100%;}}
    .nb-jss-body .jexcel > thead > tr > td{{background:#1e293b;color:#cbd5e1;border-color:rgba(148,163,184,0.22);font-weight:600;}}
    .nb-jss-body .jexcel > tbody > tr > td{{background:#0f172a;color:#e2e8f0;border-color:rgba(148,163,184,0.16);}}
    .nb-jss-body .jexcel > tbody > tr > td.jexcel_row{{background:#1e293b;color:#94a3b8;}}
    .nb-jss-body .jexcel > tbody > tr > td.highlight{{background:rgba(99,102,241,0.22);}}
    .nb-jss-body .jexcel > tbody > tr > td.highlight-selected{{background:rgba(99,102,241,0.30);}}
    .nb-jss-body .jexcel_filter{{background:#1e293b;color:#e2e8f0;border-bottom:1px solid rgba(148,163,184,0.22);padding:6px 10px;}}
    .nb-jss-body .jexcel_filter input{{background:#0f172a;color:#e2e8f0;border:1px solid rgba(148,163,184,0.3);border-radius:6px;padding:3px 8px;}}
    .nb-jss-body .jexcel_pagination{{background:#1e293b;color:#cbd5e1;border-top:1px solid rgba(148,163,184,0.22);padding:6px 10px;}}
    .nb-jss-body .jexcel_pagination .jexcel_page_selected{{background:#6366f1;color:#fff;border-radius:4px;}}
    .nb-jss-body .jexcel_toolbar{{background:#1e293b;border-bottom:1px solid rgba(148,163,184,0.22);color:#e2e8f0;}}
    .nb-jss-cb-out{{padding-top:6px;}}
    @media (prefers-color-scheme: light){{
      .nb-jspreadsheet{{background:#ffffff;color:#0f172a;border-color:#cbd5e1;}}
      .nb-jss-hdr{{background:#f8fafc;color:#0f172a;border-color:#e2e8f0;}}
      .nb-jss-hdr button{{background:#eef2ff;color:#3730a3;border-color:#c7d2fe;}}
      .nb-jss-body .jexcel > thead > tr > td{{background:#f1f5f9;color:#334155;border-color:#cbd5e1;}}
      .nb-jss-body .jexcel > tbody > tr > td{{background:#ffffff;color:#0f172a;border-color:#e2e8f0;}}
      .nb-jss-body .jexcel > tbody > tr > td.jexcel_row{{background:#f8fafc;color:#64748b;}}
      .nb-jss-body .jexcel_filter,.nb-jss-body .jexcel_pagination,.nb-jss-body .jexcel_toolbar{{background:#f8fafc;color:#334155;border-color:#e2e8f0;}}
      .nb-jss-body .jexcel_filter input{{background:#ffffff;color:#0f172a;border-color:#cbd5e1;}}
    }}
  </style>
  <div class="nb-jss-hdr">
    <strong>{title}</strong>
    <span style="opacity:0.7;font-size:11px;">{len(self._rows)} linhas × {len(self._columns)} colunas</span>
    <button type="button" id="{wid}_csv_btn">⇩ Exportar CSV</button>
  </div>
  <div class="nb-jss-body">
    <div id="{wid}_jss"></div>
  </div>
  <script>
  (function(){{
    var el = document.getElementById('{wid}_jss');
    if (!el) return;
    function emit(payload) {{
      if (window._nbEmitWidgetChange) {{
        window._nbEmitWidgetChange('{wid}', JSON.stringify(payload));
      }}
    }}
    function mount() {{
      if (typeof jspreadsheet === 'undefined') {{
        setTimeout(mount, 80);
        return;
      }}
      var sheet = jspreadsheet(el, {{
        data: {jss_data_json},
        columns: {jss_cols_json},
        search: {'true' if self.search else 'false'},
        pagination: {self.pagination if self.pagination > 0 else 'false'},
        paginationOptions: [25, 50, 100, 250],
        allowInsertRow: true,
        allowDeleteRow: true,
        allowInsertColumn: true,
        allowDeleteColumn: true,
        allowRenameColumn: true,
        columnSorting: true,
        columnResize: true,
        rowResize: true,
        rowDrag: true,
        tableOverflow: true,
        tableWidth: '100%',
        tableHeight: '{self.height - 80}px',
        lazyLoading: false,
        defaultColWidth: 120,
        toolbar: [
          {{ type: 'i', content: 'undo', onclick: function() {{ sheet.undo(); }} }},
          {{ type: 'i', content: 'redo', onclick: function() {{ sheet.redo(); }} }},
          {{ type: 'i', content: 'save', onclick: function() {{ sheet.download(); }} }},
          {{ type: 'k', content: 'font-weight', v: 'bold' }},
          {{ type: 'k', content: 'font-style', v: 'italic' }},
          {{ type: 'i', content: 'format_align_left', k: 'text-align', v: 'left' }},
          {{ type: 'i', content: 'format_align_center', k: 'text-align', v: 'center' }},
          {{ type: 'i', content: 'format_align_right', k: 'text-align', v: 'right' }},
          {{ type: 'color', content: 'format_color_text', k: 'color' }},
          {{ type: 'color', content: 'format_color_fill', k: 'background-color' }}
        ],
        onchange: function(instance, cell, x, y, value) {{
          emit({{ op: 'cell_edit', row: Number(y), col_idx: Number(x), value: value }});
        }},
        onpaste: function() {{
          emit({{ op: 'sync_rows', rows: sheet.getData(), columns: sheet.getHeaders(true) }});
        }},
        oninsertrow: function() {{
          emit({{ op: 'sync_rows', rows: sheet.getData(), columns: sheet.getHeaders(true) }});
        }},
        ondeleterow: function() {{
          emit({{ op: 'sync_rows', rows: sheet.getData(), columns: sheet.getHeaders(true) }});
        }},
        oninsertcolumn: function() {{
          emit({{ op: 'sync_rows', rows: sheet.getData(), columns: sheet.getHeaders(true) }});
        }},
        ondeletecolumn: function() {{
          emit({{ op: 'sync_rows', rows: sheet.getData(), columns: sheet.getHeaders(true) }});
        }},
        onsort: function() {{
          emit({{ op: 'sync_rows', rows: sheet.getData(), columns: sheet.getHeaders(true) }});
        }}
      }});
      var csvBtn = document.getElementById('{wid}_csv_btn');
      if (csvBtn) csvBtn.onclick = function() {{ sheet.download(); }};
    }}
    mount();
  }})();
  </script>
</div>"""
