"""Orchestrator combining modular media summary builders backed by DuckDB.

Each part of the summary lives in its own focused module for easy maintenance:
- `sql_helpers.py`: identifier/literal safety, table validation, WHERE predicates
- `kpi_builder.py`: custom KPIs from `analytics_config.kpis` (with default fallback)
- `filter_builder.py`: categories, date range, and distinct values for `filter_columns`
- `inflation_builder.py`: YTD / YoY / MoM series from `analytics_config.inflation_pairs`
- `evolution_builder.py`: monthly evolution and top category breakdown
"""

from __future__ import annotations

from typing import Any

from auth import UserContext
from data_lake.factory import repository
from .evolution_builder import build_evolution_and_categories
from .filter_builder import build_filters_meta
from .inflation_builder import build_inflation_series
from .kpi_builder import build_kpis
from .sql_helpers import pick_col, resolve_tables_status
from .summary_charts_builder import (
    build_inflation_extra_charts,
    build_summary_chart_pairs,
    build_volume_grid_charts,
)


def build_media_channel_summary(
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
) -> dict[str, Any]:
    available_list = repository.list_tables(user)
    available_map = {t["table"].lower(): t for t in available_list}

    tables_status, primary_meta = resolve_tables_status(
        requested_tables, available_map, user
    )
    if primary_meta is None:
        return {
            "channel_code": channel_code,
            "primary_table": None,
            "tables_status": tables_status,
            "available_categories": [],
            "date_range": {"min_date": None, "max_date": None},
            "dynamic_filters": [],
            "kpis": [],
            "evolution": {"labels": [], "revenue": [], "qty": [], "avg_price": []},
            "categories": [],
            "inflation": {"ytd": {}, "yoy": {}, "mom": {}},
            "summary_charts": [],
            "inflation_extra_charts": {"ytd": [], "yoy": [], "mom": []},
            "volume_grid": [],
        }

    table = primary_meta["table"]
    col_names = [c["name"] for c in primary_meta.get("columns", [])]
    factor = 1.0

    revenue_col = pick_col(col_names, ["total_price"], ["total", "price", "valor"])
    qty_col = pick_col(col_names, ["qty"], ["qty", "qtd", "volume"])
    unit_col = pick_col(col_names, ["unit_price"], []) or revenue_col
    period_col = pick_col(col_names, ["month_year"], ["date", "data", "month", "mes"])
    cat_col = pick_col(
        col_names,
        ["product_category_name"],
        ["category", "categoria", "segment", "grupo"],
    )

    filter_kwargs = {
        "start_date": start_date,
        "end_date": end_date,
        "search": search,
        "category": category,
        "dynamic_filters": dynamic_filters,
    }

    filters_meta = build_filters_meta(
        primary_meta=primary_meta,
        analytics_config=analytics_config,
        cat_col=cat_col,
        period_col=period_col,
        user=user,
    )
    kpis = build_kpis(
        available_map=available_map,
        primary_meta=primary_meta,
        analytics_config=analytics_config,
        filter_kwargs=filter_kwargs,
        factor=factor,
        user=user,
    )
    evolution, categories = build_evolution_and_categories(
        primary_meta=primary_meta,
        revenue_col=revenue_col,
        qty_col=qty_col,
        unit_col=unit_col,
        period_col=period_col,
        cat_col=cat_col,
        filter_kwargs=filter_kwargs,
        factor=factor,
        user=user,
    )
    inflation = build_inflation_series(
        available_map=available_map,
        primary_meta=primary_meta,
        analytics_config=analytics_config,
        filter_kwargs=filter_kwargs,
        user=user,
    )
    summary_charts = build_summary_chart_pairs(
        available_map=available_map,
        primary_meta=primary_meta,
        analytics_config=analytics_config,
        filter_kwargs=filter_kwargs,
        user=user,
    )
    inflation_extra_charts = build_inflation_extra_charts(
        available_map=available_map,
        primary_meta=primary_meta,
        analytics_config=analytics_config,
        filter_kwargs=filter_kwargs,
        user=user,
    )
    volume_grid = build_volume_grid_charts(
        available_map=available_map,
        primary_meta=primary_meta,
        analytics_config=analytics_config,
        filter_kwargs=filter_kwargs,
        user=user,
    )

    return {
        "channel_code": channel_code,
        "primary_table": table,
        "tables_status": tables_status,
        **filters_meta,
        "kpis": kpis,
        "evolution": evolution,
        "categories": categories,
        "inflation": inflation,
        "summary_charts": summary_charts,
        "inflation_extra_charts": inflation_extra_charts,
        "volume_grid": volume_grid,
    }
