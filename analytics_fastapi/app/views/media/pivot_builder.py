"""Modular backend flat-pivot builder and CSV/Excel exporter powered by DuckDB.

Computes a flat pivot table strictly in DuckDB using `analytics_config.pivot`
and applies all backend filters (`start_date`, `end_date`, `search`, `category`,
`dynamic_filters`) before pivoting.
"""

from __future__ import annotations

import csv
import io
from typing import Any

from auth import UserContext
from data_lake.factory import repository
from .sql_helpers import (
    ALLOWED_AGGS,
    build_where_parts,
    is_safe_ident,
    join_where,
    pick_col,
    sql_literal,
)


def _safe_pivot_agg(raw_agg: str | None) -> str:
    agg = str(raw_agg or "SUM").strip().upper()
    if agg not in ALLOWED_AGGS or agg == "LAST":
        return "SUM"
    return agg


def build_flat_pivot(
    *,
    requested_tables: list[str],
    analytics_config: dict[str, Any] | None,
    user: UserContext,
    start_date: str | None = None,
    end_date: str | None = None,
    search: str | None = None,
    category: str | None = None,
    dynamic_filters: dict[str, Any] | None = None,
    max_pivot_cols: int = 24,
    max_rows: int = 500,
) -> dict[str, Any]:
    available_list = repository.list_tables(user)
    available_map = {t["table"].lower(): t for t in available_list}

    pivot_cfg = (analytics_config or {}).get("pivot") or {}
    if not isinstance(pivot_cfg, dict):
        pivot_cfg = {}

    preferred_tbl = str(pivot_cfg.get("table") or "").strip().lower()
    meta = available_map.get(preferred_tbl) if preferred_tbl else None
    if meta is None:
        for t in requested_tables:
            meta = available_map.get(str(t).strip().lower())
            if meta is not None:
                break

    if meta is None:
        return {
            "table": None,
            "columns": [],
            "rows": [],
            "total_rows": 0,
            "row_fields": [],
            "column_field": "",
            "value_field": "",
            "aggregation": "SUM",
        }

    table = meta["table"]
    cols = [c["name"] for c in meta.get("columns", [])]
    col_low = {c.lower(): c for c in cols}

    # Resolve row_fields, column_field, value_field, aggregation
    raw_row_fields = pivot_cfg.get("row_fields")
    if isinstance(raw_row_fields, list):
        row_fields = [
            col_low[str(r).strip().lower()]
            for r in raw_row_fields
            if str(r).strip().lower() in col_low and is_safe_ident(col_low[str(r).strip().lower()])
        ]
    else:
        row_fields = []
    if not row_fields:
        fallback_row = pick_col(cols, ["product_category_name"], ["category", "categoria", "product", "segment"])
        if fallback_row:
            row_fields = [fallback_row]

    raw_col_field = str(pivot_cfg.get("column_field") or "").strip().lower()
    column_field = (
        col_low.get(raw_col_field)
        or pick_col(cols, ["year", "month_year"], ["year", "ano", "month", "mes", "period"])
    )
    raw_val_field = str(pivot_cfg.get("value_field") or "").strip().lower()
    value_field = (
        col_low.get(raw_val_field)
        or pick_col(cols, ["total_price", "unit_price"], ["total", "price", "valor", "qty", "volume"])
    )
    agg = _safe_pivot_agg(pivot_cfg.get("aggregation"))

    period_col = pick_col(cols, ["month_year"], ["date", "data", "month", "mes", "period"])
    cat_col = pick_col(cols, ["product_category_name"], ["category", "categoria", "segment", "grupo"])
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

    if not row_fields or not value_field:
        return {
            "table": table,
            "columns": [],
            "rows": [],
            "total_rows": 0,
            "row_fields": row_fields,
            "column_field": column_field or "",
            "value_field": value_field or "",
            "aggregation": agg,
        }

    # Discover distinct pivot column headers after filtering
    pivot_values: list[str] = []
    if column_field and is_safe_ident(column_field) and column_field not in row_fields:
        col_where = join_where(where_parts, require_not_null=column_field)
        pv_rows = repository.execute_query(
            f"SELECT DISTINCT CAST({column_field} AS VARCHAR) AS pval "
            f"FROM {table} {col_where} ORDER BY pval LIMIT {int(max_pivot_cols)}",
            user,
        )["rows"]
        pivot_values = [str(r["pval"]) for r in pv_rows if r.get("pval") is not None]

    # Build flat pivot SELECT using conditional aggregation in DuckDB
    val_expr = (
        f"TRY_CAST({value_field} AS DOUBLE)"
        if agg != "COUNT"
        else f"{value_field}"
    )
    select_parts = [f"COALESCE(CAST({rf} AS VARCHAR), '(Vazio)') AS \"{rf}\"" for rf in row_fields]
    out_columns = list(row_fields)

    for pv in pivot_values:
        alias = pv.replace('"', "'")
        cond = f"CAST({column_field} AS VARCHAR) = {sql_literal(pv)}"
        if agg == "COUNT":
            expr = f"COUNT(CASE WHEN {cond} THEN {val_expr} END)"
        else:
            expr = f"ROUND(COALESCE({agg}(CASE WHEN {cond} THEN {val_expr} END), 0), 2)"
        select_parts.append(f'{expr} AS "{alias}"')
        out_columns.append(alias)

    if agg == "COUNT":
        total_expr = f"COUNT({val_expr})"
    else:
        total_expr = f"ROUND(COALESCE({agg}({val_expr}), 0), 2)"
    select_parts.append(f'{total_expr} AS "Total"')
    out_columns.append("Total")

    group_by_sql = ", ".join(row_fields)
    sql = (
        f"SELECT {', '.join(select_parts)} "
        f"FROM {table} {where_sql} "
        f"GROUP BY {group_by_sql} "
        f"ORDER BY \"Total\" DESC "
        f"LIMIT {int(max_rows)}"
    )
    rows = repository.execute_query(sql, user)["rows"]

    return {
        "table": table,
        "columns": out_columns,
        "rows": rows,
        "total_rows": len(rows),
        "row_fields": row_fields,
        "column_field": column_field or "",
        "value_field": value_field,
        "aggregation": agg,
    }


def export_pivot_csv(pivot_result: dict[str, Any]) -> bytes:
    """Exports the flat pivot result as UTF-8 BOM CSV bytes (Excel-friendly)."""
    buf = io.StringIO()
    cols = pivot_result.get("columns") or []
    rows = pivot_result.get("rows") or []
    writer = csv.writer(buf, delimiter=";")
    writer.writerow(cols)
    for row in rows:
        writer.writerow([row.get(c, "") for c in cols])
    return ("\ufeff" + buf.getvalue()).encode("utf-8")


def get_media_pivot_rows(
    *,
    requested_tables: list[str],
    analytics_config: dict[str, Any] | None,
    user: UserContext,
    start_date: str | None = None,
    end_date: str | None = None,
    search: str | None = None,
    category: str | None = None,
    dynamic_filters: dict[str, Any] | None = None,
    max_rows: int = 10000,
) -> dict[str, Any]:
    """Returns filtered raw rows for the configured pivot table so Perspective
    renders the exact same filtered dataset as the other dashboard tabs."""
    available_list = repository.list_tables(user)
    available_map = {t["table"].lower(): t for t in available_list}

    pivot_cfg = (analytics_config or {}).get("pivot") or {}
    if not isinstance(pivot_cfg, dict):
        pivot_cfg = {}

    preferred_tbl = str(pivot_cfg.get("table") or "").strip().lower()
    meta = available_map.get(preferred_tbl) if preferred_tbl else None
    if meta is None:
        for t in requested_tables:
            meta = available_map.get(str(t).strip().lower())
            if meta is not None:
                break
    if meta is None:
        return {"table": None, "rows": [], "total_rows": 0}

    table = meta["table"]
    if not is_safe_ident(table):
        return {"table": table, "rows": [], "total_rows": 0}

    cols = [c["name"] for c in meta.get("columns", [])]
    period_col = pick_col(cols, ["month_year"], ["date", "data", "month", "mes", "period"])
    cat_col = pick_col(cols, ["product_category_name"], ["category", "categoria", "segment", "grupo"])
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
    rows = repository.execute_query(
        f"SELECT * FROM {table} {where_sql} LIMIT {int(max_rows)}",
        user,
    )["rows"]
    return {"table": table, "rows": rows, "total_rows": len(rows)}


def get_media_pivot_arrow(
    *,
    requested_tables: list[str],
    analytics_config: dict[str, Any] | None,
    user: UserContext,
    start_date: str | None = None,
    end_date: str | None = None,
    search: str | None = None,
    category: str | None = None,
    dynamic_filters: dict[str, Any] | None = None,
    max_rows: int = 50000,
) -> tuple[str | None, bytes, list[str]]:
    """Returns filtered pivot table data encoded as an Apache Arrow IPC stream."""
    available_list = repository.list_tables(user)
    available_map = {t["table"].lower(): t for t in available_list}

    pivot_cfg = (analytics_config or {}).get("pivot") or {}
    if not isinstance(pivot_cfg, dict):
        pivot_cfg = {}

    preferred_tbl = str(pivot_cfg.get("table") or "").strip().lower()
    meta = available_map.get(preferred_tbl) if preferred_tbl else None
    if meta is None:
        for t in requested_tables:
            meta = available_map.get(str(t).strip().lower())
            if meta is not None:
                break
    if meta is None:
        return None, b"", []

    table = meta["table"]
    if not is_safe_ident(table):
        return table, b"", []

    cols = [c["name"] for c in meta.get("columns", [])]
    period_col = pick_col(cols, ["month_year"], ["date", "data", "month", "mes", "period"])
    cat_col = pick_col(cols, ["product_category_name"], ["category", "categoria", "segment", "grupo"])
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
    arrow_bytes = repository.execute_query_arrow(
        f"SELECT * FROM {table} {where_sql} LIMIT {int(max_rows)}",
        user,
    )
    return table, arrow_bytes, cols


def stream_media_data_csv(
    *,
    requested_tables: list[str],
    analytics_config: dict[str, Any] | None,
    user: UserContext,
    start_date: str | None = None,
    end_date: str | None = None,
    search: str | None = None,
    category: str | None = None,
    dynamic_filters: dict[str, Any] | None = None,
    max_rows: int = 1_000_000,
    batch_size: int = 10_000,
):
    """Yields UTF-8 BOM semicolon-delimited CSV chunks using keyset/offset batches
    so large datasets (1M+ rows) stream with low memory overhead."""
    available_list = repository.list_tables(user)
    available_map = {t["table"].lower(): t for t in available_list}

    pivot_cfg = (analytics_config or {}).get("pivot") or {}
    if not isinstance(pivot_cfg, dict):
        pivot_cfg = {}

    preferred_tbl = str(pivot_cfg.get("table") or "").strip().lower()
    meta = available_map.get(preferred_tbl) if preferred_tbl else None
    if meta is None:
        for t in requested_tables:
            meta = available_map.get(str(t).strip().lower())
            if meta is not None:
                break
    if meta is None:
        return None, iter(())

    table = meta["table"]
    if not is_safe_ident(table):
        return table, iter(())

    cols = [c["name"] for c in meta.get("columns", [])]
    period_col = pick_col(cols, ["month_year"], ["date", "data", "month", "mes", "period"])
    cat_col = pick_col(cols, ["product_category_name"], ["category", "categoria", "segment", "grupo"])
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

    def _gen():
        buf = io.StringIO()
        writer = csv.writer(buf, delimiter=";")
        wrote_header = False
        offset = 0
        remaining = max(1, int(max_rows))

        while remaining > 0:
            limit = min(int(batch_size), remaining)
            res = repository.execute_query(
                f"SELECT * FROM {table} {where_sql} LIMIT {limit} OFFSET {offset}",
                user,
            )
            rows = res.get("rows") or []
            if not rows:
                break
            if not wrote_header:
                header_cols = list(rows[0].keys())
                buf.write("\ufeff")
                writer.writerow(header_cols)
                wrote_header = True
            else:
                header_cols = list(rows[0].keys())
            for r in rows:
                writer.writerow([r.get(c, "") for c in header_cols])
            yield buf.getvalue().encode("utf-8")
            buf.seek(0)
            buf.truncate(0)
            fetched = len(rows)
            offset += fetched
            remaining -= fetched
            if fetched < limit:
                break

    return table, _gen()


def export_pivot_xlsx(pivot_result: dict[str, Any]) -> bytes:
    """Exports the flat pivot result as an Excel (.xlsx) workbook."""
    from openpyxl import Workbook
    from openpyxl.styles import Font

    wb = Workbook()
    ws = wb.active
    ws.title = "Pivot Flat"

    cols = pivot_result.get("columns") or []
    rows = pivot_result.get("rows") or []
    ws.append(cols)
    for cell in ws[1]:
        cell.font = Font(bold=True)
    for row in rows:
        ws.append([row.get(c, "") for c in cols])

    buf = io.BytesIO()
    wb.save(buf)
    return buf.getvalue()

