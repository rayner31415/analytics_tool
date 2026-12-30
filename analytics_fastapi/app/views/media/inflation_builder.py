"""Modular inflation series builder (YTD / YoY / MoM) honoring `analytics_config.inflation_pairs`."""

from __future__ import annotations

from typing import Any

from auth import UserContext
from data_lake.factory import repository
from .sql_helpers import build_where_parts, is_safe_ident, join_where, pick_col


def _compute_variation_series(
    mode: str,
    pair: dict[str, Any] | None,
    available_map: dict[str, dict[str, Any]],
    fallback_meta: dict[str, Any],
    filter_kwargs: dict[str, Any],
    user: UserContext,
) -> dict[str, Any]:
    meta = fallback_meta
    if pair and pair.get("table"):
        candidate = available_map.get(str(pair["table"]).strip().lower())
        if candidate:
            meta = candidate

    table = meta["table"]
    cols = [c["name"] for c in meta.get("columns", [])]
    col_low = {c.lower(): c for c in cols}

    date_col = (
        col_low.get(str((pair or {}).get("date_column") or "").strip().lower())
        or pick_col(cols, ["month_year"], ["date", "data", "month", "mes", "period"])
    )
    value_col = (
        col_low.get(str((pair or {}).get("value_column") or "").strip().lower())
        or pick_col(cols, ["unit_price", "total_price"], ["price", "preco", "valor", "index", "indice"])
    )

    if not date_col or not value_col or not is_safe_ident(date_col) or not is_safe_ident(value_col):
        return {
            "mode": mode,
            "table": table,
            "date_column": date_col or "",
            "value_column": value_col or "",
            "labels": [],
            "values": [],
        }

    cat_col = pick_col(cols, ["product_category_name"], ["category", "categoria", "segment", "grupo"])
    where_sql = join_where(
        build_where_parts(cols, period_col=date_col, cat_col=cat_col, **filter_kwargs),
        require_not_null=date_col,
    )

    rows = repository.execute_query(
        f"""
        SELECT
            SUBSTRING(CAST({date_col} AS VARCHAR), 1, 7) AS period,
            AVG(TRY_CAST({value_col} AS DOUBLE)) AS val
        FROM {table}
        {where_sql}
        GROUP BY period
        ORDER BY period
        LIMIT 48
        """,
        user,
    )["rows"]

    labels = [str(r["period"]) for r in rows]
    raw_vals = [float(r.get("val") or 0) for r in rows]
    base = raw_vals[0] if raw_vals and raw_vals[0] != 0 else 1.0

    # If the selected column is already a percentage (e.g. `*_inflacao_*_pct`),
    # plot its monthly average directly instead of double-differencing it.
    vlow = value_col.lower()
    is_already_pct = vlow.endswith("_pct") or "inflacao_" in vlow or "inflation_" in vlow

    pct_vals: list[float] = []
    if is_already_pct:
        pct_vals = [round(v, 2) for v in raw_vals]
    elif mode == "ytd":
        for i, v in enumerate(raw_vals):
            year = labels[i][:4]
            yr_base = next(
                (raw_vals[j] for j in range(len(labels)) if labels[j].startswith(year) and raw_vals[j] != 0),
                base,
            )
            pct_vals.append(round(((v - yr_base) / yr_base) * 100.0, 2))
    elif mode == "yoy":
        by_period = {labels[i]: raw_vals[i] for i in range(len(labels))}
        for i, v in enumerate(raw_vals):
            yr = int(labels[i][:4]) if labels[i][:4].isdigit() else 0
            prev_key = f"{yr - 1}{labels[i][4:]}"
            prev_val = by_period.get(prev_key)
            if prev_val and prev_val != 0:
                pct_vals.append(round(((v - prev_val) / prev_val) * 100.0, 2))
            else:
                pct_vals.append(round(((v - base) / base) * 100.0, 2))
    else:  # mom
        for i, v in enumerate(raw_vals):
            if i == 0 or raw_vals[i - 1] == 0:
                pct_vals.append(0.0)
            else:
                pct_vals.append(round(((v - raw_vals[i - 1]) / raw_vals[i - 1]) * 100.0, 2))

    return {
        "mode": mode,
        "table": table,
        "date_column": date_col,
        "value_column": value_col,
        "labels": labels,
        "values": pct_vals,
    }


def build_inflation_series(
    *,
    available_map: dict[str, dict[str, Any]],
    primary_meta: dict[str, Any],
    analytics_config: dict[str, Any] | None,
    filter_kwargs: dict[str, Any],
    user: UserContext,
) -> dict[str, dict[str, Any]]:
    """Computes `ytd`, `yoy`, and `mom` inflation series from configured column pairs."""
    pairs = (analytics_config or {}).get("inflation_pairs") or {}
    return {
        mode: _compute_variation_series(
            mode,
            pairs.get(mode) if isinstance(pairs, dict) else None,
            available_map,
            primary_meta,
            filter_kwargs,
            user,
        )
        for mode in ("ytd", "yoy", "mom")
    }

