"""Modular KPI builder honoring `analytics_config.kpis` with default fallback.

Supports `SUM`, `AVG`, `COUNT`, `MIN`, `MAX`, and `LAST` (most recent value),
and attaches a per-KPI 12-month `sparkline` computed directly from the selected
column and aggregation.
"""

from __future__ import annotations

from typing import Any

from auth import UserContext
from data_lake.factory import repository
from .sql_helpers import ALLOWED_AGGS, build_where_parts, is_safe_ident, join_where, pick_col


def _agg_sql(agg: str, col: str) -> str:
    if agg == "COUNT":
        return f"COUNT({col})"
    if agg == "LAST":
        return f"AVG(TRY_CAST({col} AS DOUBLE))"
    return f"COALESCE({agg}(TRY_CAST({col} AS DOUBLE)), 0)"


def _compute_last_12m_sparkline(
    table: str,
    col: str,
    agg: str,
    period_col: str | None,
    base_where_parts: list[str],
    factor: float,
    user: UserContext,
) -> tuple[list[float], float | None, float | None, str | None]:
    """Returns `(sparkline_12m, latest_val, delta_pct, last_period)` for the selected column."""
    if not period_col or not is_safe_ident(period_col):
        return [], None, None, None

    where_sql = join_where(base_where_parts, require_not_null=period_col)
    expr = _agg_sql(agg, col)
    try:
        rows = repository.execute_query(
            f"""
            SELECT
                SUBSTRING(CAST({period_col} AS VARCHAR), 1, 7) AS period,
                ROUND({expr}, 2) AS val
            FROM {table}
            {where_sql}
            GROUP BY period
            ORDER BY period DESC
            LIMIT 12
            """,
            user,
        )["rows"]
    except Exception:
        return [], None, None, None

    if not rows:
        return [], None, None, None

    rows.reverse()
    apply_factor = False
    series = [
        round(float(r.get("val") or 0) * (factor if apply_factor else 1.0), 2)
        for r in rows
    ]
    latest = series[-1]
    last_period = str(rows[-1].get("period") or "") or None
    delta: float | None = None
    if len(series) >= 2 and series[-2] != 0:
        delta = round(((series[-1] - series[-2]) / abs(series[-2])) * 100.0, 1)
    return series, latest, delta, last_period


def _compute_custom_kpi(
    spec: dict[str, Any],
    available_map: dict[str, dict[str, Any]],
    fallback_table: str,
    filter_kwargs: dict[str, Any],
    factor: float,
    user: UserContext,
) -> dict[str, Any] | None:
    title = str(spec.get("title") or "").strip()
    tbl_name = str(spec.get("table") or fallback_table).strip()
    col_name = str(spec.get("column") or "").strip()
    agg = str(spec.get("aggregation") or "SUM").strip().upper()
    fmt = str(spec.get("format") or "float").strip().lower()

    if agg not in ALLOWED_AGGS:
        agg = "SUM"

    meta = available_map.get(tbl_name.lower())
    if not meta:
        return None

    actual_tbl = meta["table"]
    cols = [c["name"] for c in meta.get("columns", [])]
    col_low = {c.lower(): c for c in cols}
    actual_col = col_low.get(col_name.lower())
    if not actual_col or not is_safe_ident(actual_col):
        return None

    period_col = pick_col(cols, ["month_year"], ["date", "data", "month", "mes", "period"])
    cat_col = pick_col(cols, ["product_category_name"], ["category", "categoria", "segment", "grupo"])
    where_parts = build_where_parts(cols, period_col=period_col, cat_col=cat_col, **filter_kwargs)
    where_sql = join_where(where_parts)

    sparkline, latest_from_series, delta_from_series, last_period = _compute_last_12m_sparkline(
        actual_tbl,
        actual_col,
        agg,
        period_col,
        where_parts,
        factor,
        user,
    )

    if agg == "LAST":
        if latest_from_series is not None:
            raw_val = latest_from_series
        else:
            try:
                order_clause = (
                    f"ORDER BY {period_col} DESC" if period_col and is_safe_ident(period_col) else ""
                )
                row = repository.execute_query(
                    f"SELECT ROUND(TRY_CAST({actual_col} AS DOUBLE), 2) AS val "
                    f"FROM {actual_tbl} {where_sql} {order_clause} LIMIT 1",
                    user,
                )["rows"][0]
                raw_val = float(row.get("val") or 0)
            except Exception:
                raw_val = 0.0
        val = round(raw_val, 2)
    else:
        expr = _agg_sql(agg, actual_col)
        try:
            row = repository.execute_query(
                f"SELECT ROUND({expr}, 2) AS val FROM {actual_tbl} {where_sql}",
                user,
            )["rows"][0]
            raw_val = float(row.get("val") or 0)
        except Exception:
            raw_val = 0.0
        apply_factor = False
        val = round(raw_val * factor, 2) if apply_factor else round(raw_val, 2)

    if fmt == "integer":
        val = int(round(val))

    return {
        "id": f"custom_{actual_tbl}_{actual_col}_{agg.lower()}",
        "title": title or f"{agg}({actual_col})",
        "value": val,
        "format": fmt,
        "delta": delta_from_series if delta_from_series is not None else 0.0,
        "sparkline": sparkline,
        "last_period": last_period,
        "table": actual_tbl,
        "column": actual_col,
        "aggregation": agg,
    }


def build_kpis(
    *,
    available_map: dict[str, dict[str, Any]],
    primary_meta: dict[str, Any],
    analytics_config: dict[str, Any] | None,
    filter_kwargs: dict[str, Any],
    factor: float,
    user: UserContext,
) -> list[dict[str, Any]]:
    """Returns configured custom KPIs, or default summary KPIs if none are defined."""
    raw_specs = (analytics_config or {}).get("kpis")
    if isinstance(raw_specs, list) and len(raw_specs) > 0:
        custom_kpis: list[dict[str, Any]] = []
        for spec in raw_specs:
            if not isinstance(spec, dict):
                continue
            item = _compute_custom_kpi(
                spec,
                available_map,
                primary_meta["table"],
                filter_kwargs,
                factor,
                user,
            )
            if item is not None:
                custom_kpis.append(item)
        if custom_kpis:
            return custom_kpis

    # Default KPIs (each with its own 12-month sparkline)
    table = primary_meta["table"]
    cols = [c["name"] for c in primary_meta.get("columns", [])]
    defaults = [
        ("Investimento / Receita", pick_col(cols, ["total_price"], ["total", "price", "valor"]), "SUM", "currency"),
        ("Volume (Qtd.)", pick_col(cols, ["qty"], ["qty", "qtd", "volume"]), "SUM", "integer"),
        ("Preço Médio Unitário", pick_col(cols, ["unit_price"], ["price", "preco"]), "AVG", "currency"),
        ("Alcance / Clientes", pick_col(cols, ["customers"], ["client", "customer"]), "SUM", "integer"),
    ]
    out: list[dict[str, Any]] = []
    for title, col, agg, fmt in defaults:
        if not col:
            continue
        item = _compute_custom_kpi(
            {"title": title, "table": table, "column": col, "aggregation": agg, "format": fmt},
            available_map,
            table,
            filter_kwargs,
            factor,
            user,
        )
        if item is not None:
            out.append(item)
    return out
