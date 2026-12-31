"""Modular builder for Summary tab 2x2 chart pairs (evolution + share over time).

Each pair configured in `analytics_config.summary_charts` produces:
- `evolution`: `{labels: [...], values: [...]}` — metric aggregated per period
- `share`: `{labels: [...], series: [{name, values}]}` — 100% share breakdown
  of that metric over time grouped by `share_column` (top N + `"Outros"`).
"""

from __future__ import annotations

from typing import Any

from auth import UserContext
from data_lake.factory import repository
from .sql_helpers import (
    ALLOWED_AGGS,
    build_where_parts,
    is_safe_ident,
    join_where,
    pick_col,
)


def _safe_agg(raw: str | None) -> str:
    agg = str(raw or "SUM").strip().upper()
    if agg not in ALLOWED_AGGS or agg == "LAST":
        return "SUM"
    return agg


def _agg_expr(agg: str, col: str) -> str:
    if agg == "COUNT":
        return f"COUNT({col})"
    return f"COALESCE({agg}(TRY_CAST({col} AS DOUBLE)), 0)"


def _build_single_pair(
    *,
    idx: int,
    cfg: dict[str, Any],
    available_map: dict[str, dict[str, Any]],
    primary_meta: dict[str, Any],
    filter_kwargs: dict[str, Any],
    user: UserContext,
) -> dict[str, Any]:
    req_tbl = str(cfg.get("table") or "").strip().lower()
    meta = available_map.get(req_tbl) if req_tbl else primary_meta
    if meta is None:
        meta = primary_meta

    table = meta["table"]
    cols = [c["name"] for c in meta.get("columns", [])]
    col_low = {c.lower(): c for c in cols}

    title = str(cfg.get("title") or f"Métrica {idx + 1}").strip()
    date_col = col_low.get(str(cfg.get("date_column") or "").strip().lower()) or pick_col(
        cols, ["month_year"], ["date", "data", "month", "mes", "period"]
    )
    metric_col = col_low.get(str(cfg.get("metric_column") or "").strip().lower())
    share_col = col_low.get(str(cfg.get("share_column") or "").strip().lower())
    agg = _safe_agg(cfg.get("aggregation"))
    num_fmt = str(cfg.get("format") or "float").strip().lower()
    if num_fmt not in ("currency", "percent", "integer", "float"):
        num_fmt = "float"
    chart_type = str(cfg.get("chart_type") or "").strip().lower()
    if chart_type not in ("evolution", "share", "top"):
        chart_type = ""
    secondary_type = str(cfg.get("secondary_chart_type") or "share").strip().lower()
    if chart_type in ("share", "top"):
        secondary_type = chart_type
    if secondary_type not in ("share", "top"):
        secondary_type = "share"
    try:
        top_n = max(2, min(int(cfg.get("top_n") or 6), 15))
    except (TypeError, ValueError):
        top_n = 6

    empty_result = {
        "id": f"pair_{idx + 1}",
        "title": title,
        "table": table,
        "date_column": date_col or "",
        "metric_column": metric_col or "",
        "share_column": share_col or "",
        "aggregation": agg,
        "secondary_chart_type": secondary_type,
        "top_n": top_n,
        "evolution": {"labels": [], "values": []},
        "share": {"labels": [], "series": []},
        "top": {"labels": [], "values": []},
    }

    if (
        not is_safe_ident(table)
        or not date_col
        or not is_safe_ident(date_col)
        or not metric_col
        or not is_safe_ident(metric_col)
    ):
        return empty_result

    cat_col = pick_col(cols, ["product_category_name"], ["category", "categoria", "segment"])
    where_parts = build_where_parts(
        cols,
        period_col=date_col,
        cat_col=cat_col,
        start_date=filter_kwargs.get("start_date"),
        end_date=filter_kwargs.get("end_date"),
        search=filter_kwargs.get("search"),
        category=filter_kwargs.get("category"),
        dynamic_filters=filter_kwargs.get("dynamic_filters"),
    )
    where_sql = join_where(where_parts, require_not_null=date_col)
    period_expr = f"SUBSTRING(CAST({date_col} AS VARCHAR), 1, 7)"
    metric_expr = _agg_expr(agg, metric_col)

    # 1. Evolution over time
    try:
        evo_rows = repository.execute_query(
            f"SELECT {period_expr} AS period, ROUND({metric_expr}, 2) AS val "
            f"FROM {table} {where_sql} "
            f"GROUP BY 1 ORDER BY 1",
            user,
        )["rows"]
    except Exception:
        return empty_result

    evo_labels = [str(r["period"]) for r in evo_rows if r.get("period") is not None]
    evo_values = [float(r.get("val") or 0.0) for r in evo_rows if r.get("period") is not None]

    # 2. Secondary chart: either Share (%) over time OR Top N items by metric
    share_series: list[dict[str, Any]] = []
    top_labels: list[str] = []
    top_values: list[float] = []
    if share_col and is_safe_ident(share_col) and evo_labels:
        if secondary_type == "top":
            try:
                top_rows = repository.execute_query(
                    f"SELECT COALESCE(CAST({share_col} AS VARCHAR), '(Vazio)') AS grp, "
                    f"ROUND({metric_expr}, 2) AS val "
                    f"FROM {table} {where_sql} "
                    f"GROUP BY 1 ORDER BY val DESC LIMIT {top_n}",
                    user,
                )["rows"]
                top_labels = [str(r["grp"]) for r in top_rows if r.get("grp") is not None]
                top_values = [float(r.get("val") or 0.0) for r in top_rows if r.get("grp") is not None]
            except Exception:
                top_labels, top_values = [], []
        else:
            try:
                top_rows = repository.execute_query(
                    f"SELECT COALESCE(CAST({share_col} AS VARCHAR), '(Vazio)') AS grp, "
                    f"ABS({metric_expr}) AS mag "
                    f"FROM {table} {where_sql} "
                    f"GROUP BY 1 ORDER BY mag DESC LIMIT {top_n}",
                    user,
                )["rows"]
                top_groups = [str(r["grp"]) for r in top_rows if r.get("grp") is not None]
                top_set = set(top_groups)

                raw_share_rows = repository.execute_query(
                    f"SELECT {period_expr} AS period, "
                    f"COALESCE(CAST({share_col} AS VARCHAR), '(Vazio)') AS grp, "
                    f"{metric_expr} AS val "
                    f"FROM {table} {where_sql} "
                    f"GROUP BY 1, 2 ORDER BY 1",
                    user,
                )["rows"]

                # Bucket values into top groups + "Outros"
                by_period_group: dict[str, dict[str, float]] = {p: {} for p in evo_labels}
                has_others = False
                for r in raw_share_rows:
                    p = str(r.get("period") or "")
                    if p not in by_period_group:
                        continue
                    g_raw = str(r.get("grp") or "(Vazio)")
                    val = max(0.0, float(r.get("val") or 0.0))
                    if g_raw in top_set:
                        g_key = g_raw
                    else:
                        g_key = "Outros"
                        has_others = True
                    by_period_group[p][g_key] = by_period_group[p].get(g_key, 0.0) + val

                ordered_groups = list(top_groups)
                if has_others:
                    ordered_groups.append("Outros")

                period_totals = {
                    p: sum(by_period_group[p].values()) for p in evo_labels
                }
                for g in ordered_groups:
                    vals: list[float] = []
                    for p in evo_labels:
                        tot = period_totals[p]
                        if tot <= 0:
                            vals.append(0.0)
                        else:
                            vals.append(round((by_period_group[p].get(g, 0.0) / tot) * 100.0, 2))
                    share_series.append({"name": g, "values": vals})
            except Exception:
                share_series = []

    return {
        "id": f"pair_{idx + 1}",
        "title": title,
        "table": table,
        "date_column": date_col,
        "metric_column": metric_col,
        "share_column": share_col or "",
        "aggregation": agg,
        "format": num_fmt,
        "chart_type": chart_type or secondary_type,
        "secondary_chart_type": secondary_type,
        "top_n": top_n,
        "evolution": {"labels": evo_labels, "values": evo_values},
        "share": {"labels": evo_labels, "series": share_series},
        "top": {"labels": top_labels, "values": top_values},
    }


def build_summary_chart_pairs(
    *,
    available_map: dict[str, dict[str, Any]],
    primary_meta: dict[str, Any],
    analytics_config: dict[str, Any] | None,
    filter_kwargs: dict[str, Any],
    user: UserContext,
) -> list[dict[str, Any]]:
    """Builds up to 2 chart pairs (evolution + share over time) for the Summary tab."""
    raw_pairs = (analytics_config or {}).get("summary_charts")
    if not isinstance(raw_pairs, list) or not raw_pairs:
        return []

    results: list[dict[str, Any]] = []
    for idx, item in enumerate(raw_pairs[:2]):
        if not isinstance(item, dict):
            continue
        results.append(
            _build_single_pair(
                idx=idx,
                cfg=item,
                available_map=available_map,
                primary_meta=primary_meta,
                filter_kwargs=filter_kwargs,
                user=user,
            )
        )
    return results


def build_inflation_extra_charts(
    *,
    available_map: dict[str, dict[str, Any]],
    primary_meta: dict[str, Any],
    analytics_config: dict[str, Any] | None,
    filter_kwargs: dict[str, Any],
    user: UserContext,
) -> dict[str, list[dict[str, Any]]]:
    """Builds up to 2 complementary charts (evolution / share / top) for each
    inflation tab (`ytd`, `yoy`, `mom`)."""
    raw = (analytics_config or {}).get("inflation_extra_charts")
    out: dict[str, list[dict[str, Any]]] = {"ytd": [], "yoy": [], "mom": []}
    if not isinstance(raw, dict):
        return out

    for mode in ("ytd", "yoy", "mom"):
        items = raw.get(mode)
        if not isinstance(items, list):
            continue
        for idx, item in enumerate(items[:2]):
            if not isinstance(item, dict):
                continue
            out[mode].append(
                _build_single_pair(
                    idx=idx,
                    cfg=item,
                    available_map=available_map,
                    primary_meta=primary_meta,
                    filter_kwargs=filter_kwargs,
                    user=user,
                )
            )
    return out


def build_volume_grid_charts(
    *,
    available_map: dict[str, dict[str, Any]],
    primary_meta: dict[str, Any],
    analytics_config: dict[str, Any] | None,
    filter_kwargs: dict[str, Any],
    user: UserContext,
) -> list[dict[str, Any]]:
    """Builds up to 6 configurable Volume tab items (`evolution`, `share`, `top`,
    or `perspective`) for Client ↔ MediaChannel links."""
    raw = (analytics_config or {}).get("volume_grid")
    if not isinstance(raw, list) or not raw:
        return []

    out: list[dict[str, Any]] = []
    for idx, item in enumerate(raw[:6]):
        if not isinstance(item, dict):
            continue
        item_type = str(item.get("type") or item.get("chart_type") or "evolution").strip().lower()
        if item_type == "perspective":
            req_tbl = str(item.get("table") or "").strip()
            resolved = available_map.get(req_tbl.lower(), primary_meta)
            out.append(
                {
                    "id": f"vol_{idx + 1}",
                    "title": str(item.get("title") or f"Explorador {idx + 1}").strip(),
                    "chart_type": "perspective",
                    "table": resolved["table"] if resolved else req_tbl,
                }
            )
            continue
        built = _build_single_pair(
            idx=idx,
            cfg={**item, "chart_type": item_type},
            available_map=available_map,
            primary_meta=primary_meta,
            filter_kwargs=filter_kwargs,
            user=user,
        )
        built["id"] = f"vol_{idx + 1}"
        out.append(built)
    return out

