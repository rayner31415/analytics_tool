"""Modular multi-tab Excel (.xlsx) report builder for Media Inflation dashboards.

Generates a styled workbook mirroring the dashboard tabs plus a raw `Dados`
sheet formatted as an official Excel Table (`ListObject`):
1. `Sumário` — KPIs, monthly evolution, top categories + native Excel charts
2. `Inflação YTD` — monthly YTD inflation series + AreaChart
3. `Inflação YoY` — monthly YoY inflation series + AreaChart
4. `Inflação MoM` — monthly MoM inflation series + AreaChart
5. `Volume` — monthly revenue & volume series + BarChart
6. `Explorador (Pivot)` — dynamic formula-driven cross-tab referencing `Dados`
   (`SUMIFS`, `AVERAGEIFS`, `COUNTIFS`) honoring configured row/column/value order
7. `Dados` — filtered source dataset as a structured Excel Table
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
            if key in col_low and col_low[key] not in col_fields and col_low[key] not in row_fields:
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


def _write_inflation_sheet(
    wb,
    *,
    title: str,
    series_label: str,
    labels: list[str],
    values: list[float],
    val_col: str,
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
        ws.cell(row=ws.max_row, column=2).number_format = "0.00\"%\""

    ws.freeze_panes = "A4"
    _autosize_columns(ws)

    if len(labels) >= 2:
        chart = AreaChart()
        chart.title = subtitle
        chart.y_axis.title = "%"
        chart.x_axis.title = "Período"
        chart.style = 10
        chart.width = 22
        chart.height = 11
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


def _write_pivot_sheet(
    wb,
    *,
    raw_cols: list[str],
    raw_rows: list[dict[str, Any]],
    row_fields: list[str],
    col_fields: list[str],
    value_fields: list[dict[str, str]],
    max_row_combos: int = 80,
    max_col_combos: int = 16,
) -> None:
    """Writes a dynamic formula-driven cross-tab referencing the `Dados` sheet."""
    from openpyxl.styles import Font, PatternFill

    ws = wb.create_sheet(title="Explorador (Pivot)")
    ws["A1"] = "Tabela Dinâmica (Fórmulas vinculadas à aba Dados)"
    ws["A1"].font = Font(bold=True, size=13)
    ws["A2"] = (
        "Os valores abaixo são recalculados automaticamente via fórmulas Excel "
        "(SUMIFS / AVERAGEIFS / COUNTIFS) a partir da tabela estruturada 'Dados'."
    )
    ws["A2"].font = Font(italic=True, size=10, color="64748B")

    if not raw_rows or not row_fields or not value_fields:
        ws["A4"] = "Sem dados suficientes para montar a pivot configurada."
        return

    col_idx_map = {c: i + 1 for i, c in enumerate(raw_cols)}
    last_data_row = len(raw_rows) + 1

    def data_range(col_name: str) -> str:
        letter = _excel_col_letter(col_idx_map[col_name])
        return f"Dados!${letter}$2:${letter}${last_data_row}"

    # Extract ordered distinct row key tuples
    row_keys: list[tuple[Any, ...]] = []
    seen_r: set[tuple[Any, ...]] = set()
    for r in raw_rows:
        tup = tuple("" if r.get(rf) is None else str(r.get(rf)) for rf in row_fields)
        if tup not in seen_r:
            seen_r.add(tup)
            row_keys.append(tup)
        if len(row_keys) >= max_row_combos:
            break

    # Extract ordered distinct column split tuples (optional)
    col_keys: list[tuple[Any, ...]] = []
    if col_fields:
        seen_c: set[tuple[Any, ...]] = set()
        for r in raw_rows:
            tup = tuple("" if r.get(cf) is None else str(r.get(cf)) for cf in col_fields)
            if tup not in seen_c:
                seen_c.add(tup)
                col_keys.append(tup)
        col_keys.sort()
        col_keys = col_keys[:max_col_combos]

    # Header row
    header_row = 4
    headers = list(row_fields)
    col_specs: list[tuple[tuple[Any, ...] | None, dict[str, str]]] = []
    if col_keys:
        for ck in col_keys:
            ck_label = " / ".join(str(x) for x in ck)
            for vf in value_fields:
                headers.append(f"{ck_label} • {vf['aggregation']}({vf['column']})")
                col_specs.append((ck, vf))
    else:
        for vf in value_fields:
            headers.append(f"{vf['aggregation']}({vf['column']})")
            col_specs.append((None, vf))

    ws.append([])
    for c_i, h in enumerate(headers, start=1):
        ws.cell(row=header_row, column=c_i, value=h)
    _style_header(ws[header_row], fill_hex="0F172A")

    # Populate rows with live Excel formulas
    for r_offset, rkey in enumerate(row_keys):
        excel_r = header_row + 1 + r_offset
        for rf_i, val in enumerate(rkey, start=1):
            ws.cell(row=excel_r, column=rf_i, value=val)

        for s_i, (ck, vf) in enumerate(col_specs):
            target_c = len(row_fields) + 1 + s_i
            val_col = vf["column"]
            agg = vf["aggregation"]

            criteria_pairs: list[str] = []
            for rf_i, rf_name in enumerate(row_fields):
                cell_ref = f"${_excel_col_letter(rf_i + 1)}{excel_r}"
                criteria_pairs.append(f"{data_range(rf_name)},{cell_ref}")
            if ck is not None:
                for cf_i, cf_name in enumerate(col_fields):
                    escaped = str(ck[cf_i]).replace('"', '""')
                    criteria_pairs.append(f'{data_range(cf_name)},"{escaped}"')

            crit_str = ",".join(criteria_pairs)
            if agg == "COUNT":
                formula = f"=COUNTIFS({crit_str})"
            elif agg == "AVG":
                formula = f"=IFERROR(AVERAGEIFS({data_range(val_col)},{crit_str}),0)"
            else:
                # SUM (Excel 2016+ universal; MIN/MAXIFS require newer Excel engines)
                formula = f"=SUMIFS({data_range(val_col)},{crit_str})"

            cell = ws.cell(row=excel_r, column=target_c, value=formula)
            cell.number_format = "#,##0.00" if agg != "COUNT" else "#,##0"

    # Grand total row
    total_r = header_row + 1 + len(row_keys)
    ws.cell(row=total_r, column=1, value="Total Geral").font = Font(bold=True)
    tot_fill = PatternFill(start_color="E2E8F0", end_color="E2E8F0", fill_type="solid")
    for c_i in range(1, len(row_fields) + 1):
        ws.cell(row=total_r, column=c_i).fill = tot_fill
    for s_i in range(len(col_specs)):
        target_c = len(row_fields) + 1 + s_i
        col_let = _excel_col_letter(target_c)
        cell = ws.cell(
            row=total_r,
            column=target_c,
            value=f"=SUM({col_let}{header_row + 1}:{col_let}{total_r - 1})",
        )
        cell.font = Font(bold=True)
        cell.fill = tot_fill
        cell.number_format = "#,##0.00"

    ws.freeze_panes = f"{_excel_col_letter(len(row_fields) + 1)}{header_row + 1}"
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
    from openpyxl.chart import BarChart, LineChart, Reference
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

    # Fetch filtered dataset for `Dados` & formula-driven pivot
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

    # ── 1. Sumário ──────────────────────────────────────────────────────────
    ws_sum = wb.active
    ws_sum.title = "Sumário"
    ws_sum["A1"] = f"Relatório de Inflação de Mídia — {channel_code}"
    ws_sum["A1"].font = Font(bold=True, size=14)
    ws_sum.append([])

    # KPIs table
    ws_sum.append(["KPI", "Valor", "Variação (%)", "Formato", "Período mais recente", "Tabela"])
    _style_header(ws_sum[3])
    kpis = summary.get("kpis") or []
    for k in kpis:
        ws_sum.append([
            k.get("title", ""),
            k.get("value", 0),
            k.get("delta", 0),
            k.get("format", ""),
            k.get("last_period", ""),
            k.get("table", ""),
        ])
    ws_sum.append([])

    # Monthly evolution table
    evo = summary.get("evolution") or {}
    evo_labels = list(evo.get("labels") or [])
    evo_rev = list(evo.get("revenue") or [])
    evo_qty = list(evo.get("qty") or [])
    evo_avg = list(evo.get("avg_price") or [])
    evo_header_row = ws_sum.max_row + 1
    ws_sum.append(["Período", "Receita / Investimento", "Volume (Qtd.)", "Preço Médio"])
    _style_header(ws_sum[evo_header_row], fill_hex="334155")
    for i, lbl in enumerate(evo_labels):
        ws_sum.append([
            lbl,
            evo_rev[i] if i < len(evo_rev) else 0,
            evo_qty[i] if i < len(evo_qty) else 0,
            evo_avg[i] if i < len(evo_avg) else 0,
        ])
    evo_last_row = ws_sum.max_row

    # Top categories table
    ws_sum.append([])
    cats = list(summary.get("categories") or [])
    cat_header_row = ws_sum.max_row + 1
    ws_sum.append(["Categoria", "Receita"])
    _style_header(ws_sum[cat_header_row], fill_hex="334155")
    for c in cats:
        ws_sum.append([c.get("name", ""), c.get("revenue", 0)])
    cat_last_row = ws_sum.max_row

    if len(evo_labels) >= 2:
        lc = LineChart()
        lc.title = "Evolução Mensal (Receita / Investimento)"
        lc.style = 10
        lc.width = 20
        lc.height = 10
        d_ref = Reference(ws_sum, min_col=2, min_row=evo_header_row, max_row=evo_last_row)
        c_ref = Reference(ws_sum, min_col=1, min_row=evo_header_row + 1, max_row=evo_last_row)
        lc.add_data(d_ref, titles_from_data=True)
        lc.set_categories(c_ref)
        ws_sum.add_chart(lc, "H3")

    if cats:
        bc = BarChart()
        bc.type = "bar"
        bc.title = "Top Categorias"
        bc.style = 10
        bc.width = 20
        bc.height = 10
        d_ref = Reference(ws_sum, min_col=2, min_row=cat_header_row, max_row=cat_last_row)
        c_ref = Reference(ws_sum, min_col=1, min_row=cat_header_row + 1, max_row=cat_last_row)
        bc.add_data(d_ref, titles_from_data=True)
        bc.set_categories(c_ref)
        ws_sum.add_chart(bc, "H20")

    ws_sum.freeze_panes = "A4"
    _autosize_columns(ws_sum)

    # ── 2–4. Inflação YTD / YoY / MoM ──────────────────────────────────────
    for sheet_title, mode_key, label in [
        ("Inflação YTD", "ytd", f"Inflação YTD — {channel_code} (%)"),
        ("Inflação YoY", "yoy", f"Inflação YoY — {channel_code} (%)"),
        ("Inflação MoM", "mom", f"Inflação MoM — {channel_code} (%)"),
    ]:
        labels, values, val_col = _build_inflation_values(summary, mode_key)
        _write_inflation_sheet(
            wb,
            title=sheet_title,
            series_label=label,
            labels=labels,
            values=values,
            val_col=val_col,
        )

    # ── 5. Volume ───────────────────────────────────────────────────────────
    ws_vol = wb.create_sheet(title="Volume")
    ws_vol["A1"] = f"Receita e Volume — {channel_code}"
    ws_vol["A1"].font = Font(bold=True, size=13)
    ws_vol.append([])
    ws_vol.append(["Período", "Receita / Investimento", "Volume (Qtd.)"])
    _style_header(ws_vol[3])
    for i, lbl in enumerate(evo_labels):
        ws_vol.append([
            lbl,
            evo_rev[i] if i < len(evo_rev) else 0,
            evo_qty[i] if i < len(evo_qty) else 0,
        ])
    if len(evo_labels) >= 2:
        vc = BarChart()
        vc.title = f"Receita e Volume — {channel_code}"
        vc.style = 10
        vc.width = 22
        vc.height = 11
        d_ref = Reference(ws_vol, min_col=2, max_col=3, min_row=3, max_row=3 + len(evo_labels))
        c_ref = Reference(ws_vol, min_col=1, min_row=4, max_row=3 + len(evo_labels))
        vc.add_data(d_ref, titles_from_data=True)
        vc.set_categories(c_ref)
        ws_vol.add_chart(vc, "E3")
    ws_vol.freeze_panes = "A4"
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

