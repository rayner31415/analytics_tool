"""Modular evolution time-series and category breakdown builder for media summaries."""

from __future__ import annotations

from typing import Any

from auth import UserContext
from data_lake.factory import repository
from .sql_helpers import build_where_parts, join_where


def build_evolution_and_categories(
    *,
    primary_meta: dict[str, Any],
    revenue_col: str | None,
    qty_col: str | None,
    unit_col: str | None,
    period_col: str | None,
    cat_col: str | None,
    filter_kwargs: dict[str, Any],
    factor: float,
    user: UserContext,
) -> tuple[dict[str, list[Any]], list[dict[str, Any]]]:
    table = primary_meta["table"]
    cols = [c["name"] for c in primary_meta.get("columns", [])]
    where_parts = build_where_parts(cols, period_col=period_col, cat_col=cat_col, **filter_kwargs)

    rev_expr = f"COALESCE(SUM(TRY_CAST({revenue_col} AS DOUBLE)), 0)" if revenue_col else "0"
    qty_expr = f"COALESCE(SUM(TRY_CAST({qty_col} AS DOUBLE)), 0)" if qty_col else "COUNT(*)"
    unit_expr = f"COALESCE(AVG(TRY_CAST({unit_col} AS DOUBLE)), 0)" if unit_col else "0"

    evo_labels: list[str] = []
    evo_revenue: list[float] = []
    evo_qty: list[int] = []
    evo_avg_price: list[float] = []

    if period_col:
        evo_where = join_where(where_parts, require_not_null=period_col)
        evo_rows = repository.execute_query(
            f"""
            SELECT
                SUBSTRING(CAST({period_col} AS VARCHAR), 1, 7) AS period,
                ROUND({rev_expr}, 2) AS revenue,
                ROUND({qty_expr}, 0) AS qty,
                ROUND({unit_expr}, 2) AS avg_price
            FROM {table}
            {evo_where}
            GROUP BY period
            ORDER BY period
            LIMIT 36
            """,
            user,
        )["rows"]
        for r in evo_rows:
            evo_labels.append(str(r["period"]))
            evo_revenue.append(round(float(r.get("revenue") or 0) * factor, 2))
            evo_qty.append(int(round(float(r.get("qty") or 0) * factor)))
            evo_avg_price.append(round(float(r.get("avg_price") or 0), 2))

    categories: list[dict[str, Any]] = []
    if cat_col:
        cat_where = join_where(where_parts)
        cat_rows = repository.execute_query(
            f"""
            SELECT
                COALESCE(CAST({cat_col} AS VARCHAR), 'Outros') AS category,
                ROUND({rev_expr}, 2) AS revenue,
                ROUND({qty_expr}, 0) AS qty
            FROM {table}
            {cat_where}
            GROUP BY category
            ORDER BY revenue DESC
            LIMIT 10
            """,
            user,
        )["rows"]
        cat_total_rev = sum(float(r.get("revenue") or 0) for r in cat_rows) or 1.0
        for r in cat_rows:
            raw_rev = float(r.get("revenue") or 0)
            categories.append(
                {
                    "name": str(r["category"]),
                    "revenue": round(raw_rev * factor, 2),
                    "qty": int(round(float(r.get("qty") or 0) * factor)),
                    "share_pct": round((raw_rev / cat_total_rev) * 100.0, 1),
                }
            )

    evolution = {
        "labels": evo_labels,
        "revenue": evo_revenue,
        "qty": evo_qty,
        "avg_price": evo_avg_price,
    }
    return evolution, categories

