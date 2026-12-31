"""Modular multi-tab Excel (.xlsx) report builder for Media Inflation dashboards.

Generates a styled workbook mirroring every visualization in the dashboard plus
a structured `Dados` sheet and a native OOXML PivotTable:
1. `Sumário` — KPIs + configured 2×2 chart pairs (evolution + share/top)
2. `Inflação YTD` — custom title + main AreaChart + up to 2 extra charts
3. `Inflação YoY` — custom title + main AreaChart + up to 2 extra charts
4. `Inflação MoM` — custom title + main AreaChart + up to 2 extra charts
5. `Volume` — included when `volume_grid` is configured (client dashboards):
   renders up to 6 slots (evolution / share / top / perspective reference)
6. `Explorador (Pivot)` — native OOXML PivotTable linked to `Dados`
7. `Dados` — filtered source dataset as an official Excel Table (`DatasetPivot`)
"""

from __future__ import annotations

import io
from typing import Any

from auth import UserContext
from data_lake.factory import repository
from .excel_pivot_xml import inject_native_pivot_table
from .service import build_media_channel_summary
from .sql_helpers import (
    build_where_parts,
    is_safe_ident,
    join_where,
    pick_col,
)

# Okabe-Ito colorblind-safe palette (matches dashboard light surface)
_OKABE_ITO = [
    "0072B2",
    "D55E00",
    "009E73",
    "CC79A7",
    "E69F00",
    "56B4E9",
    "6B4C9A",
    "3B7A57",
]
_OTHERS_HEX = "64748B"


def _excel_col_letter(idx_1based: int) -> str:
    letters = ""
    n = idx_1based
    while n > 0:
        n, rem = divmod(n - 1, 26)
        letters = chr(65 + rem) + letters
    return letters


def _extract_pivot_spec(
    analytics_config: dict[str, Any] | None,
    requested_tables: list[str],
    available_map: dict[str, dict[str, Any]],
) -> tuple[str | None, list[str], list[str], list[dict[str, str]]]:
    pivot_cfg = (analytics_config or {}).get("pivot") or {}
    if not isinstance(pivot_cfg, dict):
        pivot_cfg = {}

    preferred = str(pivot_cfg.get("table") or "").strip().lower()
    meta = available_map.get(preferred) if preferred else None
    if meta is None:
        for t in requested_tables:
            meta = available_map.get(str(t).strip().lower())
            if meta is not None:
                break
    if meta is None:
        return None, [], [], []

    table_name = meta["table"]
    cols = [c["name"] for c in meta.get("columns", [])]
    col_low = {c.lower(): c for c in cols}

    row_fields: list[str] = []
    for r in pivot_cfg.get("row_fields") or []:
        key = str(r).strip().lower()
        if key in col_low and col_low[key] not in row_fields:
            row_fields.append(col_low[key])

    col_fields: list[str] = []
    raw_cols = pivot_cfg.get("column_fields")
    if isinstance(raw_cols, list) and raw_cols:
        for c in raw_cols:
            key = str(c).strip().lower()
            if (
                key in col_low
                and col_low[key] not in col_fields
                and col_low[key] not in row_fields
            ):
                col_fields.append(col_low[key])
    else:
        legacy_col = str(pivot_cfg.get("column_field") or "").strip().lower()
        if legacy_col in col_low and col_low[legacy_col] not in row_fields:
            col_fields.append(col_low[legacy_col])

    value_fields: list[dict[str, str]] = []
    raw_vals = pivot_cfg.get("value_fields")
    if isinstance(raw_vals, list) and raw_vals:
        for item in raw_vals:
            if not isinstance(item, dict):
                continue
            key = str(item.get("column") or "").strip().lower()
            agg = str(item.get("aggregation") or "SUM").strip().upper()
            if agg not in ("SUM", "AVG", "COUNT", "MIN", "MAX"):
                agg = "SUM"
            if key in col_low:
                value_fields.append({"column": col_low[key], "aggregation": agg})
    else:
        legacy_val = str(pivot_cfg.get("value_field") or "").strip().lower()
        legacy_agg = str(pivot_cfg.get("aggregation") or "SUM").strip().upper()
        if legacy_agg not in ("SUM", "AVG", "COUNT", "MIN", "MAX"):
            legacy_agg = "SUM"
        if legacy_val in col_low:
            value_fields.append({"column": col_low[legacy_val], "aggregation": legacy_agg})

    if not row_fields:
        fb = pick_col(cols, ["product_category_name"], ["category", "categoria", "product"])
        if fb:
            row_fields.append(fb)
    if not value_fields:
        fb_v = pick_col(cols, ["total_price", "unit_price"], ["total", "price", "valor", "qty"])
        if fb_v:
            value_fields.append({"column": fb_v, "aggregation": "SUM"})

    return table_name, row_fields, col_fields, value_fields


def _build_inflation_values(
    summary: dict[str, Any],
    mode_key: str,
) -> tuple[list[str], list[float], str]:
    inflation_map = summary.get("inflation") or {}
    series = inflation_map.get(mode_key) or {}
    labels = list(series.get("labels") or [])
    values = [float(v) for v in (series.get("values") or [])]
    val_col = str(series.get("value_column") or "").strip()
    if labels and len(labels) == len(values):
        return labels, values, val_col

    evo = summary.get("evolution") or {}
    evo_labels = list(evo.get("labels") or [])
    avg_price = [float(v) for v in (evo.get("avg_price") or [])]
    if not evo_labels or not avg_price:
        return [], [], ""

    base = avg_price[0] if avg_price[0] != 0 else 1.0
    if mode_key == "ytd":
        calc = [round(((v - base) / base) * 100, 2) for v in avg_price]
    elif mode_key == "yoy":
        calc = [
            round(
                (
                    (
                        avg_price[i]
                        - (avg_price[i - 12] if i >= 12 and avg_price[i - 12] != 0 else base)
                    )
                    / (avg_price[i - 12] if i >= 12 and avg_price[i - 12] != 0 else base)
                )
                * 100,
                2,
            )
            for i in range(len(avg_price))
        ]
    else:
        calc = [
            0.0
            if i == 0 or avg_price[i - 1] == 0
            else round(((avg_price[i] - avg_price[i - 1]) / avg_price[i - 1]) * 100, 2)
            for i in range(len(avg_price))
        ]
    return evo_labels, calc, "avg_price"


def _style_header(row_cells, fill_hex: str = "1E293B", font_hex: str = "FFFFFF") -> None:
    from openpyxl.styles import Alignment, Font, PatternFill

    fill = PatternFill(start_color=fill_hex, end_color=fill_hex, fill_type="solid")
    font = Font(bold=True, color=font_hex)
    align = Alignment(horizontal="center", vertical="center")
    for cell in row_cells:
        cell.fill = fill
        cell.font = font
        cell.alignment = align


def _autosize_columns(ws, max_width: int = 38) -> None:
    for col_cells in ws.columns:
        max_len = 0
        col_letter = _excel_col_letter(col_cells[0].column)
        for cell in col_cells[:200]:
            val = "" if cell.value is None else str(cell.value)
            if val.startswith("="):
                continue
            if len(val) > max_len:
                max_len = len(val)
        ws.column_dimensions[col_letter].width = max(12, min(max_len + 3, max_width))


def _excel_num_fmt(raw_fmt: str | None) -> str:
    fmt = str(raw_fmt or "float").strip().lower()
    if fmt == "currency":
        return '"R$ "#,##0.00'
    if fmt == "percent":
        return '0.00"%"'
    if fmt == "integer":
        return "#,##0"
    return "#,##0.00"


def _write_evolution_block(
    ws,
    *,
    start_row: int,
    title: str,
    evo: dict[str, Any],
    chart_anchor: str,
    line_color: str = "0072B2",
    num_fmt: str = "#,##0.00",
) -> int:
    """Writes an evolution table + native LineChart. Returns next free row."""
    from openpyxl.chart import LineChart, Reference
    from openpyxl.styles import Font

    labels = list(evo.get("labels") or [])
    values = [float(v) for v in (evo.get("values") or [])]

    ws.cell(row=start_row, column=1, value=title).font = Font(bold=True, size=11)
    hdr_row = start_row + 1
    ws.cell(row=hdr_row, column=1, value="Período")
    ws.cell(row=hdr_row, column=2, value="Valor")
    _style_header([ws.cell(row=hdr_row, column=1), ws.cell(row=hdr_row, column=2)], fill_hex="334155")

    r = hdr_row + 1
    for lbl, val in zip(labels, values):
        ws.cell(row=r, column=1, value=lbl)
        c = ws.cell(row=r, column=2, value=round(val, 2))
        c.number_format = num_fmt
        r += 1

    if len(labels) >= 2:
        lc = LineChart()
        lc.title = title
        lc.style = 10
        lc.width = 18
        lc.height = 9
        d_ref = Reference(ws, min_col=2, min_row=hdr_row, max_row=hdr_row + len(labels))
        c_ref = Reference(ws, min_col=1, min_row=hdr_row + 1, max_row=hdr_row + len(labels))
        lc.add_data(d_ref, titles_from_data=True)
        lc.set_categories(c_ref)
        lc.series[0].graphicalProperties.line.solidFill = line_color
        ws.add_chart(lc, chart_anchor)

    return max(r + 1, start_row + 18)


def _write_share_block(
    ws,
    *,
    start_row: int,
    title: str,
    share: dict[str, Any],
    chart_anchor: str,
) -> int:
    """Writes a 100% stacked share table + native BarChart (Okabe-Ito)."""
    from openpyxl.chart import BarChart, Reference
    from openpyxl.styles import Font

    labels = list(share.get("labels") or [])
    series_list = list(share.get("series") or [])

    ws.cell(row=start_row, column=1, value=title).font = Font(bold=True, size=11)
    hdr_row = start_row + 1
    ws.cell(row=hdr_row, column=1, value="Período")
    for s_i, s in enumerate(series_list, start=2):
        ws.cell(row=hdr_row, column=s_i, value=str(s.get("name") or ""))
    _style_header(
        [ws.cell(row=hdr_row, column=c) for c in range(1, max(2, len(series_list) + 2))],
        fill_hex="334155",
    )

    r = hdr_row + 1
    for l_i, lbl in enumerate(labels):
        ws.cell(row=r, column=1, value=lbl)
        for s_i, s in enumerate(series_list, start=2):
            vals = s.get("values") or []
            v = float(vals[l_i]) if l_i < len(vals) else 0.0
            c = ws.cell(row=r, column=s_i, value=round(v, 2))
            c.number_format = '0.00"%"'
        r += 1

    if len(labels) >= 1 and series_list:
        bc = BarChart()
        bc.type = "col"
        bc.grouping = "stacked"
        bc.overlap = 100
        bc.title = title
        bc.y_axis.scaling.min = 0
        bc.y_axis.scaling.max = 100
        bc.style = 10
        bc.width = 18
        bc.height = 9
        d_ref = Reference(
            ws,
            min_col=2,
            max_col=1 + len(series_list),
            min_row=hdr_row,
            max_row=hdr_row + len(labels),
        )
        c_ref = Reference(ws, min_col=1, min_row=hdr_row + 1, max_row=hdr_row + len(labels))
        bc.add_data(d_ref, titles_from_data=True)
        bc.set_categories(c_ref)
        color_idx = 0
        for s_i, s in enumerate(series_list):
            name = str(s.get("name") or "").strip().lower()
            hex_col = _OTHERS_HEX if name == "outros" else _OKABE_ITO[color_idx % len(_OKABE_ITO)]
            if name != "outros":
                color_idx += 1
            bc.series[s_i].graphicalProperties.solidFill = hex_col
            bc.series[s_i].graphicalProperties.line.solidFill = "FFFFFF"
        ws.add_chart(bc, chart_anchor)

    return max(r + 1, start_row + 18)


def _write_top_block(
    ws,
    *,
    start_row: int,
    title: str,
    top: dict[str, Any],
    chart_anchor: str,
    num_fmt: str = "#,##0.00",
) -> int:
    """Writes a Top N ranking table + horizontal BarChart."""
    from openpyxl.chart import BarChart, Reference
    from openpyxl.styles import Font

    labels = list(top.get("labels") or [])
    values = [float(v) for v in (top.get("values") or [])]

    ws.cell(row=start_row, column=1, value=title).font = Font(bold=True, size=11)
    hdr_row = start_row + 1
    ws.cell(row=hdr_row, column=1, value="Item")
    ws.cell(row=hdr_row, column=2, value="Valor")
    _style_header([ws.cell(row=hdr_row, column=1), ws.cell(row=hdr_row, column=2)], fill_hex="334155")

    r = hdr_row + 1
    for lbl, val in zip(labels, values):
        ws.cell(row=r, column=1, value=lbl)
        c = ws.cell(row=r, column=2, value=round(val, 2))
        c.number_format = num_fmt
        r += 1

    if labels:
        bc = BarChart()
        bc.type = "bar"
        bc.title = title
        bc.style = 10
        bc.width = 18
        bc.height = 9
        d_ref = Reference(ws, min_col=2, min_row=hdr_row, max_row=hdr_row + len(labels))
        c_ref = Reference(ws, min_col=1, min_row=hdr_row + 1, max_row=hdr_row + len(labels))
        bc.add_data(d_ref, titles_from_data=True)
        bc.set_categories(c_ref)
        bc.series[0].graphicalProperties.solidFill = _OKABE_ITO[0]
        ws.add_chart(bc, chart_anchor)

    return max(r + 1, start_row + 18)


def _write_generic_chart_item(
    ws,
    *,
    start_row: int,
    item: dict[str, Any],
    chart_anchor: str,
    color_idx: int = 0,
) -> int:
    from openpyxl.styles import Font

    c_type = str(item.get("chart_type") or item.get("secondary_chart_type") or "evolution").lower()
    title = str(item.get("title") or "Gráfico")
    metric = str(item.get("metric_column") or "")
    agg = str(item.get("aggregation") or "SUM")
    share_col = str(item.get("share_column") or "")

    if c_type == "perspective":
        tbl = str(item.get("table") or "")
        ws.cell(row=start_row, column=1, value=f"{title} (Perspective Viewer — tabela: {tbl})").font = Font(
            bold=True, size=11
        )
        ws.cell(
            row=start_row + 1,
            column=1,
            value="Consulte os dados completos na aba 'Dados' ou na tabela dinâmica 'Explorador (Pivot)'.",
        ).font = Font(italic=True, size=10, color="64748B")
        return start_row + 4

    if c_type == "top":
        top_n = item.get("top_n") or 6
        label = f"{title} — Top {top_n}" + (f" por {share_col}" if share_col else "")
        return _write_top_block(
            ws,
            start_row=start_row,
            title=label,
            top=item.get("top") or {},
            chart_anchor=chart_anchor,
            num_fmt=_excel_num_fmt(item.get("format")),
        )

    if c_type == "share":
        label = f"{title} — Share (%)" + (f" por {share_col}" if share_col else "")
        return _write_share_block(
            ws,
            start_row=start_row,
            title=label,
            share=item.get("share") or {},
            chart_anchor=chart_anchor,
        )

    label = f"{title} — Evolução" + (f" ({agg} {metric})" if metric else "")
    return _write_evolution_block(
        ws,
        start_row=start_row,
        title=label,
        evo=item.get("evolution") or {},
        chart_anchor=chart_anchor,
        line_color=_OKABE_ITO[color_idx % len(_OKABE_ITO)],
        num_fmt=_excel_num_fmt(item.get("format")),
    )


def _write_inflation_sheet(
    wb,
    *,
    title: str,
    series_label: str,
    labels: list[str],
    values: list[float],
    val_col: str,
    extra_charts: list[dict[str, Any]],
) -> None:
    from openpyxl.chart import AreaChart, Reference
    from openpyxl.styles import Font

    ws = wb.create_sheet(title=title)
    subtitle = f"{series_label} [{val_col}]" if val_col else series_label
    ws["A1"] = subtitle
    ws["A1"].font = Font(bold=True, size=13)
    ws.append([])
    ws.append(["Período", "Variação (%)"])
    _style_header(ws[3])

    for lbl, val in zip(labels, values):
        ws.append([lbl, round(val, 2)])
        ws.cell(row=ws.max_row, column=2).number_format = '0.00"%"'

    if len(labels) >= 2:
        chart = AreaChart()
        chart.title = subtitle
        chart.y_axis.title = "%"
        chart.x_axis.title = "Período"
        chart.style = 10
        chart.width = 26
        chart.height = 12
        data_ref = Reference(ws, min_col=2, min_row=3, max_row=3 + len(labels))
        cats_ref = Reference(ws, min_col=1, min_row=4, max_row=3 + len(labels))
        chart.add_data(data_ref, titles_from_data=True)
        chart.set_categories(cats_ref)
        last_val = values[-1]
        color_hex = "10B981" if last_val >= 0 else "EF4444"
        s = chart.series[0]
        s.graphicalProperties.line.solidFill = color_hex
        s.graphicalProperties.solidFill = color_hex
        ws.add_chart(chart, "D3")

    next_row = max(ws.max_row + 2, 26)
    for idx, extra in enumerate(extra_charts[:2]):
        anchor = f"D{next_row}"
        next_row = _write_generic_chart_item(
            ws,
            start_row=next_row,
            item=extra,
            chart_anchor=anchor,
            color_idx=idx,
        )

    ws.freeze_panes = "A4"
    _autosize_columns(ws)


def build_media_excel_workbook(
    *,
    channel_code: str,
    requested_tables: list[str],
    user: UserContext,
    start_date: str | None = None,
    end_date: str | None = None,
    search: str | None = None,
    category: str | None = None,
    analytics_config: dict[str, Any] | None = None,
    dynamic_filters: dict[str, Any] | None = None,
    max_data_rows: int = 5000,
) -> bytes:
    """Builds and returns the multi-tab `.xlsx` workbook as bytes."""
    from openpyxl import Workbook
    from openpyxl.styles import Font
    from openpyxl.worksheet.table import Table, TableStyleInfo

    summary = build_media_channel_summary(
        channel_code=channel_code,
        requested_tables=requested_tables,
        user=user,
        start_date=start_date,
        end_date=end_date,
        search=search,
        category=category,
        analytics_config=analytics_config,
        dynamic_filters=dynamic_filters,
    )

    available_list = repository.list_tables(user)
    available_map = {t["table"].lower(): t for t in available_list}
    pivot_table, row_fields, col_fields, value_fields = _extract_pivot_spec(
        analytics_config, requested_tables, available_map
    )

    raw_cols: list[str] = []
    raw_rows: list[dict[str, Any]] = []
    if pivot_table and is_safe_ident(pivot_table):
        meta = available_map.get(pivot_table.lower()) or {}
        cols = [c["name"] for c in meta.get("columns", [])]
        period_col = pick_col(cols, ["month_year"], ["date", "data", "month", "mes", "period"])
        cat_col = pick_col(cols, ["product_category_name"], ["category", "categoria", "segment"])
        where_parts = build_where_parts(
            cols,
            period_col=period_col,
            cat_col=cat_col,
            start_date=start_date,
            end_date=end_date,
            search=search,
            category=category,
            dynamic_filters=dynamic_filters,
        )
        where_sql = join_where(where_parts)
        result = repository.execute_query(
            f"SELECT * FROM {pivot_table} {where_sql} LIMIT {int(max_data_rows)}",
            user,
        )
        raw_rows = result.get("rows") or []
        raw_cols = list(raw_rows[0].keys()) if raw_rows else cols

    wb = Workbook()

    # ── 1. Sumário (KPIs + 2×2 configured chart pairs) ─────────────────────
    ws_sum = wb.active
    ws_sum.title = "Sumário"
    ws_sum["A1"] = f"Relatório de Inflação de Mídia — {channel_code}"
    ws_sum["A1"].font = Font(bold=True, size=14)
    ws_sum.append([])
    ws_sum.append(["KPI", "Valor", "Variação (%)", "Formato", "Período mais recente", "Tabela"])
    _style_header(ws_sum[3])
    for k in summary.get("kpis") or []:
        ws_sum.append([
            k.get("title", ""),
            k.get("value", 0),
            k.get("delta", 0),
            k.get("format", ""),
            k.get("last_period", ""),
            k.get("table", ""),
        ])

    next_row = ws_sum.max_row + 2
    for idx, pair in enumerate((summary.get("summary_charts") or [])[:2]):
        p_title = str(pair.get("title") or f"Métrica {idx + 1}")
        p_metric = str(pair.get("metric_column") or "")
        p_agg = str(pair.get("aggregation") or "SUM")
        p_share_col = str(pair.get("share_column") or "")
        sec_type = str(pair.get("secondary_chart_type") or "share").lower()

        next_row = _write_evolution_block(
            ws_sum,
            start_row=next_row,
            title=f"{p_title} — Evolução ({p_agg} {p_metric})",
            evo=pair.get("evolution") or {},
            chart_anchor=f"H{next_row}",
            line_color=_OKABE_ITO[idx % len(_OKABE_ITO)],
            num_fmt=_excel_num_fmt(pair.get("format")),
        )
        if sec_type == "top":
            top_n = pair.get("top_n") or 6
            next_row = _write_top_block(
                ws_sum,
                start_row=next_row,
                title=f"{p_title} — Top {top_n}" + (f" por {p_share_col}" if p_share_col else ""),
                top=pair.get("top") or {},
                chart_anchor=f"H{next_row}",
                num_fmt=_excel_num_fmt(pair.get("format")),
            )
        else:
            next_row = _write_share_block(
                ws_sum,
                start_row=next_row,
                title=f"{p_title} — Share (%)" + (f" por {p_share_col}" if p_share_col else ""),
                share=pair.get("share") or {},
                chart_anchor=f"H{next_row}",
            )

    ws_sum.freeze_panes = "A4"
    _autosize_columns(ws_sum)

    # ── 2–4. Inflação YTD / YoY / MoM (with custom titles + 2 extra charts) ─
    inf_pairs_cfg = (analytics_config or {}).get("inflation_pairs") or {}
    extra_map = summary.get("inflation_extra_charts") or {}
    for sheet_title, mode_key, fallback_label in [
        ("Inflação YTD", "ytd", f"Inflação YTD — {channel_code} (%)"),
        ("Inflação YoY", "yoy", f"Inflação YoY — {channel_code} (%)"),
        ("Inflação MoM", "mom", f"Inflação MoM — {channel_code} (%)"),
    ]:
        custom_title = ""
        if isinstance(inf_pairs_cfg, dict) and isinstance(inf_pairs_cfg.get(mode_key), dict):
            custom_title = str(inf_pairs_cfg[mode_key].get("title") or "").strip()
        labels, values, val_col = _build_inflation_values(summary, mode_key)
        _write_inflation_sheet(
            wb,
            title=sheet_title,
            series_label=custom_title or fallback_label,
            labels=labels,
            values=values,
            val_col=val_col,
            extra_charts=list(extra_map.get(mode_key) or []),
        )

    # ── 5. Volume (client-only 6-slot grid) ────────────────────────────────
    volume_items = list(summary.get("volume_grid") or [])
    if volume_items:
        ws_vol = wb.create_sheet(title="Volume")
        ws_vol["A1"] = f"Volume — {channel_code}"
        ws_vol["A1"].font = Font(bold=True, size=14)
        v_row = 3
        for idx, item in enumerate(volume_items[:6]):
            v_row = _write_generic_chart_item(
                ws_vol,
                start_row=v_row,
                item=item,
                chart_anchor=f"H{v_row}",
                color_idx=idx,
            )
        ws_vol.freeze_panes = "A3"
        _autosize_columns(ws_vol)

    # ── 6. Explorador (Pivot) — target sheet for native OOXML PivotTable ───
    ws_piv = wb.create_sheet(title="Explorador (Pivot)")
    ws_piv["A1"] = "Tabela Dinâmica Nativa (Excel PivotTable)"
    ws_piv["A1"].font = Font(bold=True, size=13)
    ws_piv["A2"] = (
        "Vinculada à aba 'Dados' com refreshOnLoad ativo. "
        "No Microsoft Excel, os campos configurados (linhas, colunas e valores) "
        "são carregados de forma interativa ao abrir o arquivo."
    )
    ws_piv["A2"].font = Font(italic=True, size=10, color="64748B")
    pivot_sheet_idx = len(wb.sheetnames)

    # ── 7. Dados (structured Excel Table) ──────────────────────────────────
    ws_data = wb.create_sheet(title="Dados")
    numeric_cols: set[str] = set()
    if raw_cols:
        ws_data.append(raw_cols)
        _style_header(ws_data[1], fill_hex="1E293B")
        for row in raw_rows:
            ws_data.append([row.get(c) for c in raw_cols])
            for c in raw_cols:
                v = row.get(c)
                if isinstance(v, (int, float)) and not isinstance(v, bool):
                    numeric_cols.add(c)
        if raw_rows:
            end_col = _excel_col_letter(len(raw_cols))
            end_row = len(raw_rows) + 1
            tbl = Table(displayName="DatasetPivot", ref=f"A1:{end_col}{end_row}")
            tbl.tableStyleInfo = TableStyleInfo(
                name="TableStyleMedium2",
                showFirstColumn=False,
                showLastColumn=False,
                showRowStripes=True,
                showColumnStripes=False,
            )
            ws_data.add_table(tbl)
        ws_data.freeze_panes = "A2"
        _autosize_columns(ws_data)
    else:
        ws_data["A1"] = "Nenhum dado encontrado."

    buf = io.BytesIO()
    wb.save(buf)
    xlsx_bytes = buf.getvalue()

    if raw_cols and raw_rows and value_fields:
        xlsx_bytes = inject_native_pivot_table(
            xlsx_bytes,
            source_sheet="Dados",
            target_sheet_index_1based=pivot_sheet_idx,
            columns=raw_cols,
            row_count=len(raw_rows),
            numeric_cols=numeric_cols,
            row_fields=row_fields,
            col_fields=col_fields,
            value_fields=value_fields,
            location_ref="A4:H25",
        )
    return xlsx_bytes
