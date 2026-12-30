"""Modular filter metadata builder honoring `analytics_config.filter_columns`."""

from __future__ import annotations

from typing import Any

from auth import UserContext
from data_lake.factory import repository
from .sql_helpers import is_safe_ident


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
                f"SELECT DISTINCT CAST({cat_col} AS VARCHAR) AS cat FROM {table} "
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
                    f"SELECT DISTINCT CAST({actual} AS VARCHAR) AS val FROM {table} "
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

