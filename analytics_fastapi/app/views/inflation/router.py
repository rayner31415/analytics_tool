import asyncio
import re
from typing import Any

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from auth import UserContext, get_current_user
from data_lake.factory import repository

router = APIRouter(prefix="/api/inflation", tags=["inflation"])

_IDENT_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")


def _safe_ident(name: str, label: str) -> str:
    cleaned = name.strip()
    if not _IDENT_RE.match(cleaned):
        raise HTTPException(status_code=400, detail=f"{label} inválido: {name}")
    return cleaned


class InflationMvRequest(BaseModel):
    table_name: str
    match_columns: list[str] = Field(min_length=1)
    descriptive_columns: list[str] = Field(default_factory=list)
    year_column: str
    month_column: str
    metric_column: str | None = None
    metric_columns: list[str] = Field(default_factory=list)
    aggregation: str = "AVG"
    missing_data_strategy: str = "ignore"  # ignore | ffill | zero
    ytd_anchor_year: int | None = None
    ytd_anchor_month: int | None = None
    mv_name: str


def _build_inflation_sql(req: InflationMvRequest) -> tuple[str, str]:
    table = _safe_ident(req.table_name, "Nome da tabela")
    match_cols = [_safe_ident(c, "Coluna de match") for c in req.match_columns]

    raw_metrics = list(req.metric_columns or [])
    if not raw_metrics and req.metric_column:
        raw_metrics = [req.metric_column]
    metric_cols: list[str] = []
    seen_metrics: set[str] = set()
    for raw_m in raw_metrics:
        m = _safe_ident(raw_m, "Coluna de métrica")
        if m not in seen_metrics:
            metric_cols.append(m)
            seen_metrics.add(m)
    if not metric_cols:
        raise HTTPException(
            status_code=400, detail="Selecione ao menos uma coluna de métrica."
        )

    reserved_aliases = {
        "ano",
        "mes",
        "ym",
        "valor_atual",
        "valor_mes_anterior",
        "valor_ano_anterior",
        "valor_ancora",
        "inflacao_mom_pct",
        "inflacao_yoy_pct",
        "inflacao_ytd_pct",
        "inflacao_ancora_pct",
    }
    desc_cols: list[str] = []
    seen_desc: set[str] = set(match_cols)
    for raw_col in req.descriptive_columns:
        col = _safe_ident(raw_col, "Coluna descritiva")
        if col not in seen_desc and col.lower() not in reserved_aliases:
            desc_cols.append(col)
            seen_desc.add(col)

    year_col = _safe_ident(req.year_column, "Coluna de ano")
    month_col = _safe_ident(req.month_column, "Coluna de mês")

    agg = req.aggregation.strip().upper()
    if agg not in {"AVG", "SUM", "MEDIAN", "MIN", "MAX"}:
        raise HTTPException(status_code=400, detail=f"Agregação inválida: {agg}")

    strategy = req.missing_data_strategy.strip().lower()
    if strategy not in {"ignore", "ffill", "zero"}:
        raise HTTPException(
            status_code=400,
            detail=f"Estratégia de missing data inválida: {strategy}",
        )

    if req.ytd_anchor_month is not None and not (1 <= req.ytd_anchor_month <= 12):
        raise HTTPException(
            status_code=400, detail="Mês âncora deve estar entre 1 e 12."
        )

    raw_mv = re.sub(r"[^a-zA-Z0-9_]", "_", req.mv_name.strip()).lower().strip("_")
    if not raw_mv:
        raise HTTPException(status_code=400, detail="Nome da Materialized View inválido.")
    mv_name = raw_mv if raw_mv.startswith("mv_") else f"mv_{raw_mv}"

    match_select = ", ".join(match_cols)
    match_join_cal = " AND ".join(f"g.{c} = b.{c}" for c in match_cols)
    match_g_cols = ", ".join(f"g.{c}" for c in match_cols)
    desc_any_value = "".join(f",\n        ANY_VALUE({c}) AS {c}" for c in desc_cols)
    desc_pass = "".join(f",\n        {c}" for c in desc_cols)
    desc_pass_final = "".join(f",\n    {c}" for c in desc_cols)
    desc_coalesce = "".join(f",\n        COALESCE(b.{c}, g.{c}) AS {c}" for c in desc_cols)

    multi = len(metric_cols) > 1
    base_metric_exprs = ",\n        ".join(
        f"{agg}(CAST({m} AS DOUBLE)) AS m_{i}" for i, m in enumerate(metric_cols)
    )
    not_null_filter = " OR ".join(f"{m} IS NOT NULL" for m in metric_cols)

    if strategy == "ignore":
        filled_metric_exprs = ",\n        ".join(
            f"m_{i}" for i in range(len(metric_cols))
        )
        filled_cte = f"""filled_monthly AS (
    SELECT
        {match_select}{desc_pass},
        ano,
        mes,
        {filled_metric_exprs}
    FROM base_monthly
)"""
    elif strategy == "zero":
        filled_metric_exprs = ",\n        ".join(
            f"COALESCE(b.m_{i}, 0.0) AS m_{i}" for i in range(len(metric_cols))
        )
        filled_cte = f"""item_bounds AS (
    SELECT
        {match_select}{desc_any_value},
        MIN(ano * 12 + mes - 1) AS min_ym,
        MAX(ano * 12 + mes - 1) AS max_ym
    FROM base_monthly
    GROUP BY {match_select}
),
calendar_grid AS (
    SELECT
        {match_select}{desc_pass},
        CAST(ym // 12 AS INTEGER) AS ano,
        CAST((ym % 12) + 1 AS INTEGER) AS mes
    FROM item_bounds,
    LATERAL generate_series(min_ym, max_ym) AS t(ym)
),
filled_monthly AS (
    SELECT
        {match_g_cols}{desc_coalesce},
        g.ano,
        g.mes,
        {filled_metric_exprs}
    FROM calendar_grid g
    LEFT JOIN base_monthly b
        ON {match_join_cal} AND g.ano = b.ano AND g.mes = b.mes
)"""
    else:  # ffill
        filled_metric_exprs = ",\n        ".join(
            f"""LAST_VALUE(b.m_{i} IGNORE NULLS) OVER (
            PARTITION BY {match_g_cols}
            ORDER BY g.ano, g.mes
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS m_{i}"""
            for i in range(len(metric_cols))
        )
        filled_cte = f"""item_bounds AS (
    SELECT
        {match_select}{desc_any_value},
        MIN(ano * 12 + mes - 1) AS min_ym,
        MAX(ano * 12 + mes - 1) AS max_ym
    FROM base_monthly
    GROUP BY {match_select}
),
calendar_grid AS (
    SELECT
        {match_select}{desc_pass},
        CAST(ym // 12 AS INTEGER) AS ano,
        CAST((ym % 12) + 1 AS INTEGER) AS mes
    FROM item_bounds,
    LATERAL generate_series(min_ym, max_ym) AS t(ym)
),
filled_monthly AS (
    SELECT
        {match_g_cols}{desc_coalesce},
        g.ano,
        g.mes,
        {filled_metric_exprs}
    FROM calendar_grid g
    LEFT JOIN base_monthly b
        ON {match_join_cal} AND g.ano = b.ano AND g.mes = b.mes
)"""

    def _anchor_expr_for(col_alias: str) -> str:
        if req.ytd_anchor_year is not None and req.ytd_anchor_month is not None:
            return (
                f"MAX(CASE WHEN ano = {int(req.ytd_anchor_year)} AND mes = {int(req.ytd_anchor_month)} "
                f"THEN {col_alias} END) OVER (PARTITION BY {match_select})"
            )
        if req.ytd_anchor_month is not None:
            return (
                f"LAST_VALUE(CASE WHEN mes = {int(req.ytd_anchor_month)} THEN {col_alias} END IGNORE NULLS) OVER (\n"
                f"            PARTITION BY {match_select}\n"
                f"            ORDER BY ym\n"
                f"            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW\n"
                f"        )"
            )
        if req.ytd_anchor_year is not None:
            return (
                f"AVG(CASE WHEN ano = {int(req.ytd_anchor_year)} "
                f"THEN {col_alias} END) OVER (PARTITION BY {match_select})"
            )
        return "CAST(NULL AS DOUBLE)"

    ytd_exprs = ",\n        ".join(
        f"""m_{i},
        AVG(m_{i}) OVER (
            PARTITION BY {match_select}, ano
            ORDER BY mes
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS ytd_{i}"""
        for i in range(len(metric_cols))
    )

    lag_exprs = ",\n        ".join(
        f"""m_{i},
        ytd_{i},
        FIRST_VALUE(m_{i}) OVER (
            PARTITION BY {match_select}
            ORDER BY ym
            RANGE BETWEEN 1 PRECEDING AND 1 PRECEDING
        ) AS prev_{i},
        FIRST_VALUE(m_{i}) OVER (
            PARTITION BY {match_select}
            ORDER BY ym
            RANGE BETWEEN 12 PRECEDING AND 12 PRECEDING
        ) AS yoy_{i},
        FIRST_VALUE(ytd_{i}) OVER (
            PARTITION BY {match_select}
            ORDER BY ym
            RANGE BETWEEN 12 PRECEDING AND 12 PRECEDING
        ) AS yoy_ytd_{i},
        {_anchor_expr_for(f'm_{i}')} AS anchor_{i}"""
        for i in range(len(metric_cols))
    )

    final_metric_blocks: list[str] = []
    for i, m in enumerate(metric_cols):
        pfx = f"{m}_" if multi else ""
        final_metric_blocks.append(
            f"""    ROUND(m_{i}, 4) AS {pfx}valor_atual,
    ROUND(prev_{i}, 4) AS {pfx}valor_mes_anterior,
    ROUND(yoy_{i}, 4) AS {pfx}valor_ano_anterior,
    ROUND(anchor_{i}, 4) AS {pfx}valor_ancora,
    ROUND(
        CASE WHEN prev_{i} IS NOT NULL AND prev_{i} <> 0
             THEN ((m_{i} - prev_{i}) / prev_{i}) * 100.0
             ELSE NULL END,
        2
    ) AS {pfx}inflacao_mom_pct,
    ROUND(
        CASE WHEN yoy_{i} IS NOT NULL AND yoy_{i} <> 0
             THEN ((m_{i} - yoy_{i}) / yoy_{i}) * 100.0
             ELSE NULL END,
        2
    ) AS {pfx}inflacao_yoy_pct,
    ROUND(
        CASE WHEN yoy_ytd_{i} IS NOT NULL AND yoy_ytd_{i} <> 0
             THEN ((ytd_{i} - yoy_ytd_{i}) / yoy_ytd_{i}) * 100.0
             ELSE NULL END,
        2
    ) AS {pfx}inflacao_ytd_pct,
    ROUND(
        CASE WHEN anchor_{i} IS NOT NULL AND anchor_{i} <> 0
             THEN ((m_{i} - anchor_{i}) / anchor_{i}) * 100.0
             ELSE NULL END,
        2
    ) AS {pfx}inflacao_ancora_pct"""
        )
    final_metrics_sql = ",\n".join(final_metric_blocks)

    sql = f"""CREATE OR REPLACE TABLE {mv_name} AS
WITH base_monthly AS (
    SELECT
        {match_select}{desc_any_value},
        CAST({year_col} AS INTEGER) AS ano,
        CAST({month_col} AS INTEGER) AS mes,
        {base_metric_exprs}
    FROM {table}
    WHERE {year_col} IS NOT NULL AND {month_col} IS NOT NULL AND ({not_null_filter})
    GROUP BY {match_select}, CAST({year_col} AS INTEGER), CAST({month_col} AS INTEGER)
),
{filled_cte},
with_ytd AS (
    SELECT
        {match_select}{desc_pass},
        ano,
        mes,
        (ano * 12 + mes) AS ym,
        {ytd_exprs}
    FROM filled_monthly
),
with_lags AS (
    SELECT
        {match_select}{desc_pass},
        ano,
        mes,
        {lag_exprs}
    FROM with_ytd
)
SELECT
    {match_select}{desc_pass_final},
    ano,
    mes,
{final_metrics_sql}
FROM with_lags
ORDER BY {match_select}, ano, mes"""

    return mv_name, sql


def _execute_mv_creation(mv_name: str, sql: str) -> dict[str, Any]:
    repository.conn.execute(sql)
    if hasattr(repository, "_record_mv_metadata"):
        repository._record_mv_metadata(sql)
    count = repository.conn.execute(f"SELECT COUNT(*) FROM {mv_name}").fetchone()[0]
    return {"mv_name": mv_name, "row_count": int(count), "sql": sql}


@router.post("/build-mv")
async def build_inflation_mv(
    payload: InflationMvRequest,
    user: UserContext = Depends(get_current_user),
) -> dict[str, Any]:
    if user.role != "admin":
        raise HTTPException(
            status_code=403,
            detail="Apenas administradores podem criar Materialized Views de inflação.",
        )
    mv_name, sql = _build_inflation_sql(payload)
    try:
        return await asyncio.to_thread(_execute_mv_creation, mv_name, sql)
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

