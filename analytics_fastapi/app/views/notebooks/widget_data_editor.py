"""Native, zero-CDN, 60-FPS `data_editor` widget inspired by Streamlit's
`st.data_editor` with full `column_config` API and live Python sync.

Features:
- API mirroring `st.data_editor`:
  `data_editor(df, num_rows="dynamic", column_config={...}, disabled=...)`
- `column_config` types: `TextColumn`, `NumberColumn`, `SelectboxColumn`,
  `CheckboxColumn`, `DateColumn`, `DatetimeColumn`, `ProgressColumn`,
  `ColorColumn`, `LinkColumn` (plus automatic dtype inference).
- Client-side JS state engine: sorting, filtering, pagination (50 rows/page),
  drag-selection, fill-handle autofill, `Ctrl+C` / `Ctrl+V` (TSV), `Ctrl+Z` /
  `Ctrl+Y` (Undo/Redo), add/delete rows, and CSV export all run **instantly in
  the browser (zero flicker, zero reload)** while syncing live to `editor.df`
  and firing `.on_cell_change()` / `.observe()` Python callbacks.
- Follows system Light/Dark theme automatically (`prefers-color-scheme`).
- 100% offline (no external CDN required).
"""

from __future__ import annotations

import html
import json
import re
from typing import Any, Callable

from views.notebooks.widgets_shim import _BaseWidget, _register_if_active


# ── column_config API (mirrors st.column_config) ────────────────────────────


class _ColumnConfig:
    kind: str = "text"

    def __init__(self, label: str | None = None, disabled: bool = False):
        self.label = label
        self.disabled = bool(disabled)

    def to_dict(self, col_name: str) -> dict[str, Any]:
        return {
            "name": col_name,
            "label": self.label or col_name,
            "kind": self.kind,
            "disabled": self.disabled,
        }


class TextColumn(_ColumnConfig):
    kind = "text"


class NumberColumn(_ColumnConfig):
    kind = "number"

    def __init__(
        self,
        label: str | None = None,
        min_value: float | None = None,
        max_value: float | None = None,
        step: float | None = None,
        format: str | None = None,
        disabled: bool = False,
    ):
        super().__init__(label=label, disabled=disabled)
        self.min_value = min_value
        self.max_value = max_value
        self.step = step
        self.format = format

    def to_dict(self, col_name: str) -> dict[str, Any]:
        d = super().to_dict(col_name)
        d.update(
            {
                "min": self.min_value,
                "max": self.max_value,
                "step": self.step,
                "format": self.format,
            }
        )
        return d


class SelectboxColumn(_ColumnConfig):
    kind = "select"

    def __init__(
        self,
        label: str | None = None,
        options: list[Any] | tuple[Any, ...] = (),
        required: bool = False,
        disabled: bool = False,
        depends_on: str | None = None,
        options_map: dict[Any, list[Any] | tuple[Any, ...]] | None = None,
    ):
        super().__init__(label=label, disabled=disabled)
        self.options = [str(o) for o in options]
        self.required = bool(required)
        self.depends_on = str(depends_on) if depends_on else None
        self.options_map = (
            {str(k): [str(v) for v in vs] for k, vs in options_map.items()}
            if options_map
            else None
        )

    def to_dict(self, col_name: str) -> dict[str, Any]:
        d = super().to_dict(col_name)
        d.update({"options": self.options, "required": self.required})
        if self.depends_on:
            d["depends_on"] = self.depends_on
        if self.options_map is not None:
            d["options_map"] = self.options_map
        return d


class CheckboxColumn(_ColumnConfig):
    kind = "checkbox"

    def __init__(
        self,
        label: str | None = None,
        default: bool = False,
        disabled: bool = False,
    ):
        super().__init__(label=label, disabled=disabled)
        self.default = bool(default)


class DateColumn(_ColumnConfig):
    kind = "date"


class DatetimeColumn(_ColumnConfig):
    kind = "datetime"


class ProgressColumn(_ColumnConfig):
    kind = "progress"

    def __init__(
        self,
        label: str | None = None,
        min_value: float = 0,
        max_value: float = 100,
    ):
        super().__init__(label=label, disabled=True)
        self.min_value = float(min_value)
        self.max_value = float(max_value)

    def to_dict(self, col_name: str) -> dict[str, Any]:
        d = super().to_dict(col_name)
        d.update({"min": self.min_value, "max": self.max_value})
        return d


class ColorColumn(_ColumnConfig):
    kind = "color"


class LinkColumn(_ColumnConfig):
    kind = "link"


class _ColumnConfigNamespace:
    TextColumn = TextColumn
    NumberColumn = NumberColumn
    SelectboxColumn = SelectboxColumn
    CheckboxColumn = CheckboxColumn
    DateColumn = DateColumn
    DatetimeColumn = DatetimeColumn
    ProgressColumn = ProgressColumn
    ColorColumn = ColorColumn
    LinkColumn = LinkColumn


column_config = _ColumnConfigNamespace()


# ── Helpers ─────────────────────────────────────────────────────────────────


def _clean_val(val: Any) -> Any:
    if val is None:
        return None
    if hasattr(val, "item") and callable(val.item):
        try:
            return _clean_val(val.item())
        except Exception:
            pass
    if isinstance(val, float) and val != val:
        return None
    if hasattr(val, "isoformat"):
        try:
            return val.isoformat()
        except Exception:
            return str(val)
    return val


def _col_letter(idx: int) -> str:
    out = ""
    n = idx
    while n >= 0:
        out = chr(ord("A") + (n % 26)) + out
        n = n // 26 - 1
    return out


# ── DataEditor Widget ───────────────────────────────────────────────────────


class DataEditor(_BaseWidget):
    """Streamlit-compatible `st.data_editor` widget for Notebook Studio."""

    def __init__(
        self,
        data: Any = None,
        *,
        num_rows: str = "dynamic",
        column_config: dict[str, _ColumnConfig] | None = None,
        disabled: bool | list[str] = False,
        default_rows: int = 0,
        default_cols: int = 0,
        page_size: int = 50,
        height: int = 430,
        description: str = "Data Editor",
    ):
        self.num_rows = "dynamic" if str(num_rows).lower() == "dynamic" else "fixed"
        self._col_cfg: dict[str, _ColumnConfig] = dict(column_config or {})
        self._disabled = disabled
        self.default_rows = max(0, int(default_rows))
        self.default_cols = max(0, int(default_cols))
        self.page_size = max(10, int(page_size))
        self.height = max(220, int(height))
        self._columns: list[str] = []
        self._rows: list[list[Any]] = []
        self._cell_callbacks: list[Callable[..., Any]] = []
        self._load_data(data)
        super().__init__(value=self.to_dataframe(), description=description)

    def _pad_defaults(self) -> None:
        if self.default_cols > len(self._columns):
            while len(self._columns) < self.default_cols:
                name = _col_letter(len(self._columns))
                if name in self._columns:
                    name = f"{name}_{len(self._columns) + 1}"
                self._columns.append(name)
            for row in self._rows:
                row.extend([""] * (len(self._columns) - len(row)))
        if self.default_rows > len(self._rows):
            n_cols = len(self._columns)
            while len(self._rows) < self.default_rows:
                self._rows.append([""] * n_cols)

    def _load_data(self, data: Any) -> None:
        if data is None:
            self._columns = []
            self._rows = []
            self._pad_defaults()
            return
        if hasattr(data, "columns") and hasattr(data, "values"):
            self._columns = [str(c) for c in data.columns]
            self._rows = [
                [_clean_val(v) for v in row]
                for row in data.values.tolist()
            ]
            self._pad_defaults()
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
                [_clean_val(rec.get(c)) for c in cols]
                for rec in data
            ]
            self._pad_defaults()
            return
        self._columns = ["Valor"]
        self._rows = [[_clean_val(data)]]
        self._pad_defaults()

    def _infer_col_meta(self, idx: int, col_name: str) -> dict[str, Any]:
        is_disabled = (
            self._disabled is True
            or (isinstance(self._disabled, (list, tuple, set)) and col_name in self._disabled)
        )
        cfg = self._col_cfg.get(col_name)
        if cfg is not None:
            meta = cfg.to_dict(col_name)
            if is_disabled:
                meta["disabled"] = True
            return meta

        sample_vals = [r[idx] for r in self._rows[:80] if idx < len(r) and r[idx] not in (None, "")]
        kind = "text"
        if sample_vals:
            if all(isinstance(v, bool) for v in sample_vals):
                kind = "checkbox"
            elif all(isinstance(v, (int, float)) and not isinstance(v, bool) for v in sample_vals):
                kind = "number"
            elif all(isinstance(v, str) and re.match(r"^\d{4}-\d{2}-\d{2}$", v) for v in sample_vals):
                kind = "date"
        return {
            "name": col_name,
            "label": col_name,
            "kind": kind,
            "disabled": is_disabled,
        }

    def _trimmed_rows(self) -> list[list[Any]]:
        last_non_empty = -1
        for r in range(len(self._rows) - 1, -1, -1):
            if any(v not in (None, "") for v in self._rows[r]):
                last_non_empty = r
                break
        return self._rows[: last_non_empty + 1] if last_non_empty >= 0 else []

    def to_dataframe(self) -> Any:
        rows = self._trimmed_rows()
        try:
            import pandas as pd

            return pd.DataFrame(rows, columns=self._columns)
        except Exception:
            return [dict(zip(self._columns, r)) for r in rows]

    @property
    def df(self) -> Any:
        return self.to_dataframe()

    def on_cell_change(self, callback: Callable[..., Any]) -> None:
        if callable(callback):
            self._cell_callbacks.append(callback)
            _register_if_active(self)

    def _has_live_callbacks(self) -> bool:
        return True

    def _repr_html_(self) -> str:
        return f'{self.to_html()}<div id="{self.widget_id}_out" class="nb-de-cb-out"></div>'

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
                    old_val = self._rows[r][c]
                    new_val = event.get("value")
                    self._rows[r][c] = new_val
                    col_name = self._columns[c]
                    changed_info = {"op": op, "row": r, "col": col_name, "old": old_val, "new": new_val}
                    df_now = self.to_dataframe()
                    for cb in list(self._cell_callbacks):
                        res = cb(r, col_name, old_val, new_val, df_now)
                        if res is not None:
                            results.append(res)
            elif op == "sync_rows":
                raw_rows = event.get("rows")
                if isinstance(raw_rows, list):
                    self._rows = [list(r) for r in raw_rows if isinstance(r, list)]
                    changed_info = {"op": "sync_rows", "rows": len(self._rows)}
            elif op == "sync_edits":
                edits = event.get("edits") or []
                for ed in edits:
                    r, c = int(ed[0]), int(ed[1])
                    if 0 <= r < len(self._rows) and 0 <= c < len(self._columns):
                        self._rows[r][c] = ed[2]
                changed_info = {"op": "sync_edits", "count": len(edits)}

        old_df = self.value
        new_df = self.to_dataframe()
        self.value = new_df
        change = {"name": "value", "old": old_df, "new": new_df, "owner": self, **changed_info}
        for fn in list(self._observers):
            res = fn(change)
            if res is not None:
                results.append(res)
        # Never re-render table on edit — keeps 60 FPS, zero flicker!
        return results

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        wid = self.widget_id
        title = html.escape(self.description)
        col_meta = [self._infer_col_meta(i, c) for i, c in enumerate(self._columns)]
        meta_json = json.dumps(col_meta, ensure_ascii=False)
        rows_json = json.dumps(self._rows, ensure_ascii=False)
        dynamic_js = "true" if self.num_rows == "dynamic" else "false"

        return f"""
<div class="de-root" id="{wid}_root" tabindex="0">
  <style>
    .de-root{{
      --de-bg:var(--nb-bg,#18181b);
      --de-hdr:var(--nb-hdr,#202024);
      --de-cell:var(--nb-bg,#18181b);
      --de-border:var(--nb-border,rgba(255,255,255,0.10));
      --de-grid:var(--nb-border,rgba(255,255,255,0.08));
      --de-text:var(--nb-fg,#f4f4f5);
      --de-muted:color-mix(in srgb,var(--de-text) 56%,transparent);
      --de-accent:var(--nb-accent,#6366f1);
      --de-sel:color-mix(in srgb,var(--de-accent) 14%,transparent);
      font-family:inherit;outline:none;color:var(--de-text);
    }}
    @media (prefers-color-scheme: light){{
      .de-root{{
        --de-bg:var(--nb-bg,#ffffff);
        --de-hdr:var(--nb-hdr,#f8fafc);
        --de-cell:var(--nb-bg,#ffffff);
        --de-border:var(--nb-border,#e5e7eb);
        --de-grid:var(--nb-border,#eceef1);
        --de-text:var(--nb-fg,#18181b);
        --de-muted:color-mix(in srgb,var(--de-text) 55%,transparent);
      }}
    }}
    .de-top{{display:flex;align-items:center;justify-content:flex-end;gap:4px;padding:0 2px 6px;min-height:26px;}}
    .de-search{{display:none;background:var(--de-cell);color:var(--de-text);border:1px solid var(--de-border);border-radius:6px;padding:3px 8px;font-size:11.5px;width:165px;outline:none;margin-right:auto;}}
    .de-search.open{{display:block;}}
    .de-icon-btn{{background:transparent;color:var(--de-muted);border:none;border-radius:6px;width:26px;height:26px;font-size:13px;cursor:pointer;display:inline-flex;align-items:center;justify-content:center;}}
    .de-icon-btn:hover{{color:var(--de-text);background:color-mix(in srgb,var(--de-text) 8%,transparent);}}
    .de-card{{border:1px solid var(--de-border);border-radius:8px;overflow:hidden;background:var(--de-bg);}}
    .de-scroll{{overflow:auto;max-height:{self.height}px;}}
    .de-tbl{{border-collapse:collapse;width:100%;font-size:12.5px;}}
    .de-tbl th{{background:var(--de-hdr);color:var(--de-muted);font-weight:500;font-size:12px;padding:7px 10px;border-bottom:1px solid var(--de-border);border-right:1px solid var(--de-grid);position:sticky;top:0;z-index:3;white-space:nowrap;cursor:pointer;text-align:left;user-select:none;}}
    .de-tbl th:last-child{{border-right:none;}}
    .de-tbl th:hover{{color:var(--de-text);}}
    .de-th-ico{{opacity:0.65;margin-right:5px;font-size:11px;font-family:monospace;}}
    .de-rnum{{background:var(--de-hdr);color:transparent;font-family:monospace;font-size:10px;text-align:center;border-bottom:1px solid var(--de-grid);border-right:1px solid var(--de-grid);width:32px;min-width:32px;position:sticky;left:0;z-index:2;user-select:none;padding:0 2px;}}
    tr:hover .de-rnum{{color:var(--de-muted);}}
    .de-del{{display:none;border:none;background:transparent;color:#ef4444;cursor:pointer;font-weight:700;font-size:12px;padding:0;}}
    tr:hover .de-del{{display:inline;}}
    tr:hover .de-rnum-txt{{display:none;}}
    .de-td{{border-bottom:1px solid var(--de-grid);border-right:1px solid var(--de-grid);padding:0;background:var(--de-cell);min-width:105px;position:relative;}}
    .de-td:last-child{{border-right:none;}}
    .de-td.sel{{background:var(--de-sel)!important;}}
    .de-td.sel-t{{box-shadow:inset 0 1.5px 0 0 var(--de-accent);}}
    .de-td.sel-b{{box-shadow:inset 0 -1.5px 0 0 var(--de-accent);}}
    .de-td.sel-l{{box-shadow:inset 1.5px 0 0 0 var(--de-accent);}}
    .de-td.sel-r{{box-shadow:inset -1.5px 0 0 0 var(--de-accent);}}
    .de-td.sel-t.sel-l{{box-shadow:inset 1.5px 1.5px 0 0 var(--de-accent);}}
    .de-td.sel-t.sel-r{{box-shadow:inset -1.5px 1.5px 0 0 var(--de-accent);}}
    .de-td.sel-b.sel-l{{box-shadow:inset 1.5px -1.5px 0 0 var(--de-accent);}}
    .de-td.sel-b.sel-r{{box-shadow:inset -1.5px -1.5px 0 0 var(--de-accent);}}
    .de-td.sel-t.sel-b{{box-shadow:inset 0 1.5px 0 0 var(--de-accent),inset 0 -1.5px 0 0 var(--de-accent);}}
    .de-td.sel-l.sel-r{{box-shadow:inset 1.5px 0 0 0 var(--de-accent),inset -1.5px 0 0 0 var(--de-accent);}}
    .de-td.sel-t.sel-b.sel-l{{box-shadow:inset 1.5px 1.5px 0 0 var(--de-accent),inset 0 -1.5px 0 0 var(--de-accent);}}
    .de-td.sel-t.sel-b.sel-r{{box-shadow:inset -1.5px 1.5px 0 0 var(--de-accent),inset 0 -1.5px 0 0 var(--de-accent);}}
    .de-td.sel-t.sel-l.sel-r{{box-shadow:inset 1.5px 1.5px 0 0 var(--de-accent),inset -1.5px 0 0 0 var(--de-accent);}}
    .de-td.sel-b.sel-l.sel-r{{box-shadow:inset 1.5px -1.5px 0 0 var(--de-accent),inset -1.5px 0 0 0 var(--de-accent);}}
    .de-td.sel-t.sel-b.sel-l.sel-r,.de-td.anchor{{box-shadow:inset 0 0 0 1.5px var(--de-accent)!important;z-index:2;}}
    .de-td.sel-t,.de-td.sel-b,.de-td.sel-l,.de-td.sel-r{{z-index:1;}}
    .de-handle{{display:none;position:absolute;right:-3px;bottom:-3px;width:6px;height:6px;background:var(--de-accent);border-radius:1px;cursor:crosshair;z-index:4;}}
    .de-td.sel-corner .de-handle{{display:block;}}
    .de-root.dragging .de-in,.de-root.filling .de-in{{pointer-events:none;}}
    .de-in{{width:100%;box-sizing:border-box;border:none;outline:none;background:transparent;color:var(--de-text);padding:6px 10px;font-size:12.5px;font-family:inherit;height:33px;cursor:cell;}}
    select.de-in{{cursor:pointer;background-color:var(--de-cell);color:var(--de-text);}}
    select.de-in option{{background-color:var(--de-bg);color:var(--de-text);padding:6px 10px;}}
    .de-in.editing{{cursor:text;background:var(--de-bg);}}
    .de-in[type=number]{{text-align:right;font-variant-numeric:tabular-nums;}}
    .de-in[type=checkbox]{{width:15px;height:15px;margin:9px auto;display:block;cursor:pointer;accent-color:var(--de-accent);}}
    .de-in[type=color]{{padding:4px 6px;cursor:pointer;}}
    .de-prog{{height:6px;margin:13px 10px;border-radius:999px;background:color-mix(in srgb,var(--de-text) 14%,transparent);overflow:hidden;}}
    .de-prog > div{{height:100%;background:var(--de-accent);border-radius:999px;}}
    .de-foot{{display:flex;justify-content:space-between;align-items:center;padding:4px 6px 0;font-size:11px;color:var(--de-muted);flex-wrap:wrap;gap:8px;}}
    .nb-de-cb-out{{padding-top:6px;}}
  </style>

  <div class="de-top">
    <input class="de-search" id="{wid}_search" placeholder="Filtrar..."/>
    {f'<button type="button" class="de-icon-btn" id="{wid}_add" title="Adicionar linha">+</button>' if self.num_rows == 'dynamic' else ''}
    <button type="button" class="de-icon-btn" id="{wid}_undo" title="Desfazer (Ctrl+Z)">↶</button>
    <button type="button" class="de-icon-btn" id="{wid}_redo" title="Refazer (Ctrl+Y)">↷</button>
    <button type="button" class="de-icon-btn" id="{wid}_csv" title="Baixar CSV">⇩</button>
    <button type="button" class="de-icon-btn" id="{wid}_search_btn" title="Buscar">⌕</button>
  </div>

  <div class="de-card">
    <div class="de-scroll">
      <table class="de-tbl">
        <thead id="{wid}_thead"></thead>
        <tbody id="{wid}_tbody"></tbody>
      </table>
    </div>
  </div>

  <div class="de-foot">
    <span id="{wid}_info"></span>
    <span style="display:inline-flex;align-items:center;gap:4px;">
      <button type="button" class="de-icon-btn" id="{wid}_prev" title="Anterior">‹</button>
      <span id="{wid}_pg"></span>
      <button type="button" class="de-icon-btn" id="{wid}_next" title="Próxima">›</button>
    </span>
    <span id="{wid}_stats"></span>
  </div>

  <script>
  (function(){{
    var root = document.getElementById('{wid}_root');
    if (!root) return;
    var cols = {meta_json};
    var rows = {rows_json};
    var isDynamic = {dynamic_js};
    var pageSize = {self.page_size};
    var page = 0, query = '', sortCol = -1, sortAsc = true;
    var undoStack = [], redoStack = [];
    var anchor = null, endCell = null, dragging = false, filling = false;
    var thead = document.getElementById('{wid}_thead');
    var tbody = document.getElementById('{wid}_tbody');
    var infoEl = document.getElementById('{wid}_info');
    var pgEl = document.getElementById('{wid}_pg');
    var statsEl = document.getElementById('{wid}_stats');

    function emit(payload) {{
      if (window._nbEmitWidgetChange) window._nbEmitWidgetChange('{wid}', JSON.stringify(payload));
    }}
    function pushUndo() {{
      undoStack.push(rows.map(function(r){{ return r.slice(); }}));
      if (undoStack.length > 30) undoStack.shift();
      redoStack = [];
    }}
    function filteredIndices() {{
      var idxs = [];
      var q = query.trim().toLowerCase();
      for (var i = 0; i < rows.length; i++) {{
        if (!q) {{ idxs.push(i); continue; }}
        var hit = rows[i].some(function(v){{ return String(v == null ? '' : v).toLowerCase().indexOf(q) >= 0; }});
        if (hit) idxs.push(i);
      }}
      if (sortCol >= 0) {{
        idxs.sort(function(a, b) {{
          var va = rows[a][sortCol], vb = rows[b][sortCol];
          var na = Number(va), nb = Number(vb);
          var cmp = (!Number.isNaN(na) && !Number.isNaN(nb) && va !== '' && vb !== '')
            ? (na - nb) : String(va ?? '').localeCompare(String(vb ?? ''));
          return sortAsc ? cmp : -cmp;
        }});
      }}
      return idxs;
    }}
    function colIcon(kind) {{
      if (kind === 'number') return '#';
      if (kind === 'checkbox') return '☑';
      if (kind === 'select') return '▾';
      if (kind === 'date' || kind === 'datetime') return '◷';
      if (kind === 'progress') return '▰';
      return '≡';
    }}
    function renderHeader() {{
      var tr = document.createElement('tr');
      var th0 = document.createElement('th');
      th0.style.width = '32px'; th0.style.textAlign = 'center'; th0.textContent = '';
      tr.appendChild(th0);
      cols.forEach(function(col, ci) {{
        var th = document.createElement('th');
        th.innerHTML = '<span class="de-th-ico">' + colIcon(col.kind) + '</span>' + col.label + (sortCol === ci ? (sortAsc ? ' ▲' : ' ▼') : '');
        th.onclick = function() {{
          if (sortCol === ci) sortAsc = !sortAsc; else {{ sortCol = ci; sortAsc = true; }}
          render();
        }};
        tr.appendChild(th);
      }});
      thead.innerHTML = '';
      thead.appendChild(tr);
    }}
    function getSelectOptions(col, rIdx) {{
      if (col.depends_on && col.options_map) {{
        var pIdx = cols.findIndex(function(c) {{ return c.name === col.depends_on; }});
        if (pIdx >= 0) {{
          var pVal = String(rows[rIdx][pIdx] == null ? '' : rows[rIdx][pIdx]);
          return col.options_map[pVal] || [];
        }}
      }}
      return col.options || [];
    }}
    function cascadeChildren(rIdx, parentColName, edits) {{
      cols.forEach(function(child, chIdx) {{
        if (child.kind !== 'select' || child.depends_on !== parentColName) return;
        var validOpts = getSelectOptions(child, rIdx);
        var curVal = String(rows[rIdx][chIdx] == null ? '' : rows[rIdx][chIdx]);
        if (validOpts.indexOf(curVal) < 0) {{
          var nextVal = validOpts.length ? validOpts[0] : '';
          rows[rIdx][chIdx] = nextVal;
          edits.push([rIdx, chIdx, nextVal]);
          cascadeChildren(rIdx, child.name, edits);
        }}
      }});
    }}
    function fmtNum(v, fmt) {{
      if (v === null || v === undefined || v === '') return '';
      if (fmt && fmt.indexOf('R$') >= 0) return 'R$ ' + Number(v).toLocaleString('pt-BR', {{minimumFractionDigits:2, maximumFractionDigits:2}});
      return String(v);
    }}
    function render() {{
      renderHeader();
      var idxs = filteredIndices();
      var total = idxs.length;
      var totalPages = Math.max(1, Math.ceil(total / pageSize));
      if (page >= totalPages) page = totalPages - 1;
      if (page < 0) page = 0;
      var start = page * pageSize, end = Math.min(total, start + pageSize);

      var frag = document.createDocumentFragment();
      for (var p = start; p < end; p++) {{
        (function(rIdx) {{
          var tr = document.createElement('tr');
          var rnum = document.createElement('td');
          rnum.className = 'de-rnum';
          var rtxt = document.createElement('span');
          rtxt.className = 'de-rnum-txt';
          rtxt.textContent = String(rIdx + 1);
          rnum.appendChild(rtxt);
          if (isDynamic) {{
            var del = document.createElement('button');
            del.type = 'button'; del.className = 'de-del'; del.textContent = '×';
            del.title = 'Excluir linha';
            del.onclick = function(ev) {{
              ev.stopPropagation(); pushUndo(); rows.splice(rIdx, 1);
              render(); emit({{op:'sync_rows', rows: rows}});
            }};
            rnum.appendChild(del);
          }}
          tr.appendChild(rnum);

          cols.forEach(function(col, cIdx) {{
            var td = document.createElement('td');
            td.className = 'de-td'; td.dataset.r = rIdx; td.dataset.c = cIdx;
            var val = rows[rIdx][cIdx];
            if (col.kind === 'progress') {{
              var pct = Math.max(0, Math.min(100, ((Number(val) - (col.min||0)) / Math.max(1e-9, (col.max||100)-(col.min||0))) * 100));
              td.innerHTML = '<div class="de-prog" title="' + pct.toFixed(0) + '%"><div style="width:' + pct + '%"></div></div>';
            }} else if (col.kind === 'select') {{
              var sel = document.createElement('select');
              sel.className = 'de-in'; sel.disabled = !!col.disabled;
              var opts = getSelectOptions(col, rIdx);
              opts.forEach(function(opt) {{
                var o = document.createElement('option');
                o.value = opt; o.textContent = opt;
                if (String(val) === String(opt)) o.selected = true;
                sel.appendChild(o);
              }});
              sel.onchange = function() {{
                pushUndo();
                rows[rIdx][cIdx] = sel.value;
                var edits = [[rIdx, cIdx, sel.value]];
                cascadeChildren(rIdx, col.name, edits);
                if (edits.length > 1) {{
                  render();
                  emit({{op:'sync_edits', edits: edits}});
                }} else {{
                  var hasChild = cols.some(function(c) {{ return c.depends_on === col.name; }});
                  if (hasChild) render();
                  emit({{op:'cell_edit', row:rIdx, col_idx:cIdx, value:sel.value}});
                }}
              }};
              td.appendChild(sel);
            }} else if (col.kind === 'checkbox') {{
              var cb = document.createElement('input');
              cb.type = 'checkbox'; cb.className = 'de-in'; cb.checked = !!val; cb.disabled = !!col.disabled;
              cb.onchange = function() {{
                pushUndo(); rows[rIdx][cIdx] = cb.checked;
                emit({{op:'cell_edit', row:rIdx, col_idx:cIdx, value:cb.checked}});
              }};
              td.appendChild(cb);
            }} else {{
              var inp = document.createElement('input');
              inp.className = 'de-in';
              inp.type = col.kind === 'number' ? 'number' : (col.kind === 'date' ? 'date' : (col.kind === 'datetime' ? 'datetime-local' : (col.kind === 'color' ? 'color' : 'text')));
              if (col.min != null) inp.min = col.min;
              if (col.max != null) inp.max = col.max;
              if (col.step != null) inp.step = col.step;
              inp.disabled = !!col.disabled;
              var isDirectEdit = (col.kind === 'color');
              if (!isDirectEdit) inp.readOnly = true;
              inp.value = (val === null || val === undefined) ? '' : String(val);
              var prevVal = inp.value;
              inp.ondblclick = function() {{
                if (col.disabled || isDirectEdit) return;
                prevVal = inp.value;
                inp.readOnly = false;
                inp.classList.add('editing');
                inp.focus();
                inp.select();
              }};
              inp.onkeydown = function(ev) {{
                if (inp.readOnly) return;
                if (ev.key === 'Escape') {{
                  ev.stopPropagation();
                  inp.value = prevVal;
                  inp.readOnly = true;
                  inp.classList.remove('editing');
                  root.focus();
                }} else if (ev.key === 'Enter') {{
                  ev.stopPropagation();
                  inp.blur();
                }}
              }};
              inp.onblur = function() {{
                if (isDirectEdit || inp.readOnly) return;
                inp.readOnly = true;
                inp.classList.remove('editing');
                if (inp.value !== prevVal) {{
                  pushUndo();
                  var v = col.kind === 'number' ? (inp.value === '' ? null : Number(inp.value)) : inp.value;
                  rows[rIdx][cIdx] = v;
                  prevVal = inp.value;
                  emit({{op:'cell_edit', row:rIdx, col_idx:cIdx, value:v}});
                }}
              }};
              if (isDirectEdit) {{
                inp.onchange = function() {{
                  pushUndo();
                  rows[rIdx][cIdx] = inp.value;
                  emit({{op:'cell_edit', row:rIdx, col_idx:cIdx, value:inp.value}});
                }};
              }}
              td.appendChild(inp);
            }}
            var h = document.createElement('span');
            h.className = 'de-handle'; h.title = 'Arraste para preencher';
            td.appendChild(h);
            tr.appendChild(td);
          }});
          frag.appendChild(tr);
        }})(idxs[p]);
      }}
      tbody.innerHTML = '';
      tbody.appendChild(frag);
      infoEl.textContent = rows.length + ' linhas × ' + cols.length + ' colunas' + (query ? ' (filtrado: ' + total + ')' : '');
      pgEl.textContent = (total ? (start+1) : 0) + '–' + end + ' / ' + total + ' (Pág. ' + (page+1) + '/' + totalPages + ')';
      updateSel();
    }}

    function updateSel() {{
      tbody.querySelectorAll('td.de-td').forEach(function(td){{
        td.classList.remove('sel','sel-t','sel-b','sel-l','sel-r','sel-corner','anchor');
      }});
      if (!anchor || !endCell) {{ statsEl.textContent = ''; return; }}
      var r1 = Math.min(anchor.r, endCell.r), r2 = Math.max(anchor.r, endCell.r);
      var c1 = Math.min(anchor.c, endCell.c), c2 = Math.max(anchor.c, endCell.c);
      var cnt = 0, sum = 0, nCnt = 0;
      tbody.querySelectorAll('td.de-td').forEach(function(td) {{
        var r = Number(td.dataset.r), c = Number(td.dataset.c);
        if (r >= r1 && r <= r2 && c >= c1 && c <= c2) {{
          td.classList.add('sel');
          if (r === r1) td.classList.add('sel-t');
          if (r === r2) td.classList.add('sel-b');
          if (c === c1) td.classList.add('sel-l');
          if (c === c2) td.classList.add('sel-r');
          if (r === r2 && c === c2) td.classList.add('sel-corner');
          cnt++;
          var n = Number(rows[r][c]);
          if (rows[r][c] !== '' && rows[r][c] !== null && !Number.isNaN(n) && typeof rows[r][c] !== 'boolean') {{ sum += n; nCnt++; }}
        }}
        if (r === anchor.r && c === anchor.c) td.classList.add('anchor');
      }});
      statsEl.textContent = cnt > 1 ? ('Seleção: ' + cnt + (nCnt ? ' • Soma: ' + sum.toFixed(2) + ' • Média: ' + (sum/nCnt).toFixed(2) : '')) : '';
    }}

    function copySel() {{
      if (!anchor || !endCell) return;
      var r1 = Math.min(anchor.r, endCell.r), r2 = Math.max(anchor.r, endCell.r);
      var c1 = Math.min(anchor.c, endCell.c), c2 = Math.max(anchor.c, endCell.c);
      var lines = [];
      for (var r = r1; r <= r2; r++) {{
        var vals = [];
        for (var c = c1; c <= c2; c++) vals.push(rows[r][c] == null ? '' : String(rows[r][c]));
        lines.push(vals.join('\\t'));
      }}
      var txt = lines.join('\\n');
      if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(txt).catch(function(){{}});
      else {{ var ta = document.createElement('textarea'); ta.value = txt; document.body.appendChild(ta); ta.select(); try{{document.execCommand('copy');}}catch(e){{}} ta.remove(); }}
    }}

    function pasteTxt(txt) {{
      if (!anchor || !txt) return;
      pushUndo();
      var lines = txt.replace(/\\r/g,'').split('\\n');
      if (lines.length && lines[lines.length-1] === '') lines.pop();
      var edits = [];
      lines.forEach(function(line, dr) {{
        line.split('\\t').forEach(function(val, dc) {{
          var r = anchor.r + dr, c = anchor.c + dc;
          if (r < rows.length && c < cols.length && !cols[c].disabled) {{
            var v = cols[c].kind === 'number' ? (val === '' ? null : Number(val.replace(',','.'))) : (cols[c].kind === 'checkbox' ? val.toLowerCase()==='true' : val);
            rows[r][c] = v; edits.push([r, c, v]);
          }}
        }});
      }});
      if (edits.length) {{ render(); emit({{op:'sync_edits', edits: edits}}); }}
    }}

    document.getElementById('{wid}_search').oninput = function(e) {{ query = e.target.value; page = 0; render(); }};
    document.getElementById('{wid}_search_btn').onclick = function() {{
      var s = document.getElementById('{wid}_search');
      s.classList.toggle('open');
      if (s.classList.contains('open')) s.focus();
    }};
    document.getElementById('{wid}_prev').onclick = function() {{ page--; render(); }};
    document.getElementById('{wid}_next').onclick = function() {{ page++; render(); }};
    document.getElementById('{wid}_undo').onclick = function() {{ if (!undoStack.length) return; redoStack.push(rows.map(function(r){{return r.slice();}})); rows = undoStack.pop(); render(); emit({{op:'sync_rows', rows: rows}}); }};
    document.getElementById('{wid}_redo').onclick = function() {{ if (!redoStack.length) return; undoStack.push(rows.map(function(r){{return r.slice();}})); rows = redoStack.pop(); render(); emit({{op:'sync_rows', rows: rows}}); }};
    var addBtn = document.getElementById('{wid}_add');
    if (addBtn) addBtn.onclick = function() {{ pushUndo(); rows.push(cols.map(function(c){{ return c.kind==='checkbox'?false:''; }})); page = Math.floor((rows.length-1)/pageSize); render(); emit({{op:'sync_rows', rows: rows}}); }};
    document.getElementById('{wid}_csv').onclick = function() {{
      var hdr = cols.map(function(c){{ return JSON.stringify(c.label); }}).join(',');
      var body = rows.filter(function(r){{ return r.some(function(v){{ return v !== '' && v !== null; }}); }}).map(function(r){{ return r.map(function(v){{ return JSON.stringify(v==null?'':String(v)); }}).join(','); }}).join('\\n');
      var b = new Blob([hdr + '\\n' + body], {{type:'text/csv'}});
      var a = document.createElement('a'); a.href = URL.createObjectURL(b); a.download = 'dados.csv'; a.click();
    }};

    root.addEventListener('pointerdown', function(e) {{
      if (e.target.classList.contains('de-handle') && anchor) {{ e.preventDefault(); filling = true; root.classList.add('filling'); return; }}
      var td = e.target.closest('td.de-td');
      if (!td) return;
      var r = Number(td.dataset.r), c = Number(td.dataset.c);
      if (e.shiftKey && anchor) endCell = {{r:r, c:c}};
      else {{ anchor = {{r:r, c:c}}; endCell = {{r:r, c:c}}; dragging = true; }}
      updateSel();
    }});
    window.addEventListener('pointermove', function(e) {{
      if (!dragging && !filling) return;
      var el = document.elementFromPoint(e.clientX, e.clientY);
      var td = el ? el.closest('td.de-td') : null;
      if (!td || !root.contains(td)) return;
      root.classList.add(filling ? 'filling' : 'dragging');
      endCell = {{r: Number(td.dataset.r), c: Number(td.dataset.c)}};
      updateSel();
    }});
    window.addEventListener('pointerup', function() {{
      if (filling && anchor && endCell && (anchor.r !== endCell.r || anchor.c !== endCell.c)) {{
        pushUndo();
        var srcVal = rows[anchor.r][anchor.c];
        var r1 = Math.min(anchor.r, endCell.r), r2 = Math.max(anchor.r, endCell.r);
        var c1 = Math.min(anchor.c, endCell.c), c2 = Math.max(anchor.c, endCell.c);
        var edits = [];
        for (var r = r1; r <= r2; r++) for (var c = c1; c <= c2; c++) {{
          if (!cols[c].disabled) {{ rows[r][c] = srcVal; edits.push([r, c, srcVal]); }}
        }}
        render(); emit({{op:'sync_edits', edits: edits}});
      }}
      dragging = false; filling = false; root.classList.remove('dragging','filling');
    }});
    root.addEventListener('keydown', function(e) {{
      var active = document.activeElement;
      if (active && active.classList && active.classList.contains('editing')) return;
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'c') {{ copySel(); return; }}
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'z') {{ e.preventDefault(); document.getElementById('{wid}_undo').click(); return; }}
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'y') {{ e.preventDefault(); document.getElementById('{wid}_redo').click(); return; }}
      if (e.key === 'Enter' && anchor) {{
        var aTd = tbody.querySelector('td.de-td[data-r="' + anchor.r + '"][data-c="' + anchor.c + '"]');
        var aInp = aTd ? aTd.querySelector('input.de-in') : null;
        if (aInp && aInp.readOnly && !aInp.disabled) {{ e.preventDefault(); aInp.ondblclick(); }}
      }}
    }});
    root.addEventListener('paste', function(e) {{
      var txt = (e.clipboardData && e.clipboardData.getData('text/plain')) || '';
      if (txt && (txt.indexOf('\\t') >= 0 || txt.indexOf('\\n') >= 0)) {{ e.preventDefault(); pasteTxt(txt); }}
    }});

    render();
  }})();
  </script>
</div>"""


def data_editor(
    data: Any = None,
    *,
    num_rows: str = "dynamic",
    column_config: dict[str, _ColumnConfig] | None = None,
    disabled: bool | list[str] = False,
    page_size: int = 50,
    height: int = 430,
    description: str = "Data Editor",
) -> DataEditor:
    """Streamlit-style `st.data_editor` factory function for Notebook Studio."""
    return DataEditor(
        data,
        num_rows=num_rows,
        column_config=column_config,
        disabled=disabled,
        page_size=page_size,
        height=height,
        description=description,
    )

