"""Modular filter metadata builder honoring `analytics_config.filter_columns`."""

from __future__ import annotations

from typing import Any

from auth import UserContext
from data_lake.factory import repository
from .sql_helpers import is_safe_ident, sql_literal


def build_filters_meta(
    *,
    primary_meta: dict[str, Any],
    analytics_config: dict[str, Any] | None,
    cat_col: str | None,
    period_col: str | None,
    user: UserContext,
) -> dict[str, Any]:
    """Returns `available_categories`, `date_range`, and distinct options for configured `filter_columns`."""
    table = primary_meta["table"]
    col_names = [c["name"] for c in primary_meta.get("columns", [])]
    col_low = {c.lower(): c for c in col_names}

    available_categories: list[str] = []
    if cat_col and is_safe_ident(cat_col):
        try:
            rows = repository.execute_query(
                f"SELECT DISTINCT {cat_col} AS cat FROM {table} "
                f"WHERE {cat_col} IS NOT NULL ORDER BY cat LIMIT 100",
                user,
            )["rows"]
            available_categories = [str(r["cat"]) for r in rows if r.get("cat") is not None]
        except Exception:
            available_categories = []

    min_date: str | None = None
    max_date: str | None = None
    if period_col and is_safe_ident(period_col):
        try:
            dr = repository.execute_query(
                f"SELECT SUBSTRING(CAST(MIN({period_col}) AS VARCHAR), 1, 10) AS mn, "
                f"SUBSTRING(CAST(MAX({period_col}) AS VARCHAR), 1, 10) AS mx "
                f"FROM {table} WHERE {period_col} IS NOT NULL",
                user,
            )["rows"][0]
            min_date = str(dr["mn"]) if dr.get("mn") else None
            max_date = str(dr["mx"]) if dr.get("mx") else None
        except Exception:
            pass

    configured_filters = (analytics_config or {}).get("filter_columns")
    dynamic_filters: list[dict[str, Any]] = []
    if isinstance(configured_filters, list):
        for raw_col in configured_filters:
            actual = col_low.get(str(raw_col).strip().lower())
            if not actual or not is_safe_ident(actual):
                continue
            try:
                rows = repository.execute_query(
                    f"SELECT DISTINCT {actual} AS val FROM {table} "
                    f"WHERE {actual} IS NOT NULL ORDER BY val LIMIT 100",
                    user,
                )["rows"]
                options = [str(r["val"]) for r in rows if r.get("val") is not None]
                dynamic_filters.append({"column": actual, "options": options})
            except Exception:
                continue

    return {
        "available_categories": available_categories,
        "date_range": {"min_date": min_date, "max_date": max_date},
        "dynamic_filters": dynamic_filters,
    }


def get_filter_options_page(
    *,
    requested_tables: list[str],
    column: str,
    user: UserContext,
    search: str | None = None,
    offset: int = 0,
    limit: int = 50,
    analytics_config: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Returns a paginated, server-side searched page of distinct filter values."""
    available_list = repository.list_tables(user)
    available_map = {t["table"].lower(): t for t in available_list}

    preferred = str((analytics_config or {}).get("primary_table") or "").strip().lower()
    meta = available_map.get(preferred) if preferred else None
    if meta is None:
        for t in requested_tables:
            meta = available_map.get(str(t).strip().lower())
            if meta is not None:
                break
    if meta is None:
        return {"table": None, "column": column, "options": [], "has_more": False, "offset": 0, "limit": limit}

    table = meta["table"]
    col_names = [c["name"] for c in meta.get("columns", [])]
    col_low = {c.lower(): c for c in col_names}
    actual = col_low.get(column.strip().lower())
    if not actual or not is_safe_ident(actual) or not is_safe_ident(table):
        return {"table": table, "column": column, "options": [], "has_more": False, "offset": 0, "limit": limit}

    safe_limit = max(1, min(int(limit), 200))
    safe_offset = max(0, int(offset))
    where_parts = [f"{actual} IS NOT NULL"]
    term = (search or "").strip()
    if term:
        where_parts.append(f"LOWER(CAST({actual} AS VARCHAR)) LIKE {sql_literal(f'%{term.lower()}%')}")
    where_sql = "WHERE " + " AND ".join(where_parts)

    # Fetch limit + 1 to detect `has_more` without an extra COUNT(*)
    # Preserve exact database values (no CAST / no strip) for NVARCHAR compatibility
    rows = repository.execute_query(
        f"SELECT DISTINCT {actual} AS val "
        f"FROM {table} {where_sql} "
        f"ORDER BY val LIMIT {safe_limit + 1} OFFSET {safe_offset}",
        user,
    )["rows"]
    has_more = len(rows) > safe_limit
    options = [str(r["val"]) for r in rows[:safe_limit] if r.get("val") is not None]
    return {
        "table": table,
        "column": actual,
        "options": options,
        "has_more": has_more,
        "offset": safe_offset,
        "limit": safe_limit,
    }

