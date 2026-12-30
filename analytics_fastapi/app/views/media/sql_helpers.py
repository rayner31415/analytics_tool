"""Shared SQL safety, table resolution, and WHERE-clause helpers for media summaries."""

from __future__ import annotations

import re
from typing import Any

from auth import UserContext
from data_lake.factory import repository

SAFE_IDENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
ALLOWED_AGGS = {"SUM", "AVG", "COUNT", "MIN", "MAX", "LAST"}


def sql_literal(val: str) -> str:
    """Safely escapes a string literal for DuckDB SQL queries."""
    return "'" + str(val).replace("'", "''") + "'"


def is_safe_ident(name: str | None) -> bool:
    return bool(name and SAFE_IDENT.match(str(name).strip()))


def pick_col(cols: list[str], preferred: list[str], patterns: list[str]) -> str | None:
    low = {c.lower(): c for c in cols}
    for p in preferred:
        if p.lower() in low:
            return low[p.lower()]
    for pat in patterns:
        found = next((c for c in cols if pat in c.lower()), None)
        if found:
            return found
    return None


def resolve_tables_status(
    requested_tables: list[str],
    available_map: dict[str, dict[str, Any]],
    user: UserContext,
) -> tuple[list[dict[str, Any]], dict[str, Any] | None]:
    """Validates requested tables against accessible DuckDB tables and counts rows."""
    cleaned: list[str] = []
    seen: set[str] = set()
    for raw in requested_tables:
        name = str(raw).strip()
        if not name or not is_safe_ident(name):
            continue
        if name.lower() not in seen:
            seen.add(name.lower())
            cleaned.append(name)

    if not cleaned:
        return [], None

    tables_status: list[dict[str, Any]] = []
    primary_meta: dict[str, Any] | None = None

    for name in cleaned:
        meta = available_map.get(name.lower())
        if not meta:
            tables_status.append(
                {
                    "name": name,
                    "exists": False,
                    "row_count": 0,
                    "columns_count": 0,
                }
            )
            continue
        actual = meta["table"]
        try:
            row = repository.execute_query(f"SELECT COUNT(*) AS cnt FROM {actual}", user)["rows"][0]
            row_count = int(row.get("cnt") or 0)
        except Exception:
            row_count = 0
        tables_status.append(
            {
                "name": actual,
                "exists": True,
                "row_count": row_count,
                "columns_count": len(meta.get("columns", [])),
            }
        )
        if primary_meta is None:
            primary_meta = meta

    return tables_status, primary_meta


def build_where_parts(
    col_names: list[str],
    *,
    period_col: str | None,
    cat_col: str | None,
    start_date: str | None = None,
    end_date: str | None = None,
    search: str | None = None,
    category: str | None = None,
    dynamic_filters: dict[str, Any] | None = None,
) -> list[str]:
    """Builds safe SQL WHERE predicate list applicable to a given table's columns."""
    col_lower = {c.lower(): c for c in col_names}
    parts: list[str] = []

    if period_col and start_date and re.match(r"^\d{4}-\d{2}(-\d{2})?$", start_date.strip()):
        sd = start_date.strip()
        if len(sd) == 7:
            sd = f"{sd}-01"
        parts.append(f"SUBSTRING(CAST({period_col} AS VARCHAR), 1, 10) >= {sql_literal(sd)}")

    if period_col and end_date and re.match(r"^\d{4}-\d{2}(-\d{2})?$", end_date.strip()):
        ed = end_date.strip()
        if len(ed) == 7:
            ed = f"{ed}-31"
        parts.append(f"SUBSTRING(CAST({period_col} AS VARCHAR), 1, 10) <= {sql_literal(ed)}")

    if cat_col and category and category.strip():
        parts.append(f"CAST({cat_col} AS VARCHAR) = {sql_literal(category.strip())}")

    if search and search.strip():
        pat = sql_literal(f"%{search.strip()}%")
        or_cols = [c for c in [cat_col, col_lower.get("product_id")] if c]
        if or_cols:
            cond = " OR ".join(f"LOWER(CAST({c} AS VARCHAR)) LIKE LOWER({pat})" for c in or_cols)
            parts.append(f"({cond})")

    if isinstance(dynamic_filters, dict):
        for raw_col, raw_val in dynamic_filters.items():
            if raw_val is None or str(raw_val).strip() == "":
                continue
            actual_col = col_lower.get(str(raw_col).strip().lower())
            if not actual_col or not is_safe_ident(actual_col):
                continue
            if isinstance(raw_val, list):
                lits = ", ".join(sql_literal(str(v)) for v in raw_val if str(v).strip())
                if lits:
                    parts.append(f"CAST({actual_col} AS VARCHAR) IN ({lits})")
            else:
                parts.append(f"CAST({actual_col} AS VARCHAR) = {sql_literal(str(raw_val).strip())}")

    return parts


def join_where(parts: list[str], *, require_not_null: str | None = None) -> str:
    all_parts = list(parts)
    if require_not_null and is_safe_ident(require_not_null):
        all_parts.append(f"{require_not_null} IS NOT NULL")
    return f"WHERE {' AND '.join(all_parts)}" if all_parts else ""

