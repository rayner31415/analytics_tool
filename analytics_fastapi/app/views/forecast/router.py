"""FastAPI router for RBAC-protected LSTM time-series forecasting on DuckDB tables."""

from __future__ import annotations

import asyncio
import re
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field

from auth import UserContext, get_current_user
from data_lake.factory import repository
from views.forecast.lstm_engine import (
    detect_engine,
    predict_with_artifact,
    train_and_forecast,
)
from views.forecast import model_store

router = APIRouter(prefix="/api/forecast", tags=["forecast"])

_SAFE_IDENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_ALLOWED_AGGS = {"sum": "SUM", "mean": "AVG", "avg": "AVG", "count": "COUNT", "max": "MAX", "min": "MIN"}


class LstmForecastRequest(BaseModel):
    table: str
    date_col: str
    target_col: str
    agg: str = Field(default="sum")
    group_col: str | None = None
    group_value: str | None = None
    lookback: int = Field(default=7, ge=2, le=60)
    horizon: int = Field(default=12, ge=1, le=120)
    epochs: int = Field(default=35, ge=5, le=200)
    hidden_size: int = Field(default=16, ge=4, le=64)
    learning_rate: float = Field(default=0.01, gt=0.0, le=0.2)
    val_ratio: float = Field(default=0.2, ge=0.0, le=0.5)
    patience: int = Field(default=12, ge=0, le=50)
    use_log_transform: bool = False
    use_differencing: bool = False


class SaveLstmModelRequest(BaseModel):
    name: str
    table: str
    date_col: str
    target_col: str
    agg: str = "sum"
    group_col: str | None = None
    group_value: str | None = None
    horizon: int = 12
    engine: str = "numpy_lstm"
    metrics: dict[str, Any] = Field(default_factory=dict)
    artifact: dict[str, Any]


class PredictSavedModelRequest(BaseModel):
    horizon: int | None = Field(default=None, ge=1, le=120)


def _assert_ident(name: str, label: str) -> str:
    cleaned = (name or "").strip()
    if not _SAFE_IDENT.match(cleaned):
        raise HTTPException(status_code=400, detail=f"{label} inválido: '{cleaned}'.")
    return cleaned


@router.get("/engine")
async def get_engine(user: UserContext = Depends(get_current_user)):
    return {"engine": detect_engine()}


@router.get("/tables")
async def list_forecast_tables(user: UserContext = Depends(get_current_user)):
    info = repository.list_tables(user)
    names = [
        str(t.get("table") or t.get("name") or "")
        for t in info
        if isinstance(t, dict) and (t.get("table") or t.get("name"))
    ]
    return {"tables": names, "engine": detect_engine()}


@router.get("/columns")
async def list_forecast_columns(
    table: str = Query(...),
    user: UserContext = Depends(get_current_user),
):
    tbl = _assert_ident(table, "Tabela")
    try:
        repository._assert_sql_tables_allowed(f"SELECT * FROM {tbl} LIMIT 1", user)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc))

    try:
        desc = repository.conn.execute(f"DESCRIBE {tbl}").fetchall()
    except Exception as exc:
        raise HTTPException(status_code=400, detail=f"Erro ao ler colunas: {exc}")

    columns = [{"name": row[0], "type": str(row[1]).upper()} for row in desc]
    date_candidates = [
        c["name"]
        for c in columns
        if any(k in c["type"] for k in ("DATE", "TIME"))
        or any(k in c["name"].lower() for k in ("date", "data", "month", "year", "periodo", "dia", "mes"))
    ]
    numeric_candidates = [
        c["name"]
        for c in columns
        if any(k in c["type"] for k in ("INT", "DOUBLE", "FLOAT", "DECIMAL", "NUMERIC", "REAL"))
    ]
    return {
        "table": tbl,
        "columns": columns,
        "date_candidates": date_candidates or [c["name"] for c in columns],
        "numeric_candidates": numeric_candidates or [c["name"] for c in columns],
    }


@router.post("/run")
async def run_lstm_forecast(
    body: LstmForecastRequest,
    user: UserContext = Depends(get_current_user),
):
    tbl = _assert_ident(body.table, "Tabela")
    date_col = _assert_ident(body.date_col, "Coluna de data")
    target_col = _assert_ident(body.target_col, "Coluna alvo")
    agg_sql = _ALLOWED_AGGS.get(body.agg.lower())
    if not agg_sql:
        raise HTTPException(status_code=400, detail=f"Agregação inválida: '{body.agg}'.")

    where_sql = ""
    params: list[Any] = []
    if body.group_col and body.group_value is not None and str(body.group_value).strip() != "":
        grp_col = _assert_ident(body.group_col, "Coluna de filtro")
        where_sql = f"WHERE CAST({grp_col} AS VARCHAR) = ?"
        params.append(str(body.group_value).strip())

    sql = (
        f"SELECT CAST({date_col} AS VARCHAR) AS dt, {agg_sql}(CAST({target_col} AS DOUBLE)) AS val "
        f"FROM {tbl} {where_sql} "
        f"GROUP BY dt ORDER BY dt ASC"
    )
    try:
        repository._assert_sql_tables_allowed(sql, user)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc))

    try:
        rows = repository.conn.execute(sql, params).fetchall() if params else repository.conn.execute(sql).fetchall()
    except Exception as exc:
        raise HTTPException(status_code=400, detail=f"Erro ao agregar série temporal: {exc}")

    dates = [str(r[0]) for r in rows if r[0] is not None and r[1] is not None]
    values = [float(r[1]) for r in rows if r[0] is not None and r[1] is not None]

    try:
        result = await asyncio.to_thread(
            train_and_forecast,
            dates,
            values,
            lookback=body.lookback,
            horizon=body.horizon,
            epochs=body.epochs,
            hidden_size=body.hidden_size,
            learning_rate=body.learning_rate,
            val_ratio=body.val_ratio,
            patience=body.patience,
            use_log_transform=body.use_log_transform,
            use_differencing=body.use_differencing,
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    return {
        "table": tbl,
        "date_col": date_col,
        "target_col": target_col,
        "agg": body.agg,
        "group_col": body.group_col,
        "group_value": body.group_value,
        **result,
    }


def _fetch_series(
    user: UserContext,
    table: str,
    date_col: str,
    target_col: str,
    agg: str,
    group_col: str | None = None,
    group_value: str | None = None,
) -> tuple[list[str], list[float]]:
    tbl = _assert_ident(table, "Tabela")
    dcol = _assert_ident(date_col, "Coluna de data")
    tcol = _assert_ident(target_col, "Coluna alvo")
    agg_sql = _ALLOWED_AGGS.get(agg.lower())
    if not agg_sql:
        raise HTTPException(status_code=400, detail=f"Agregação inválida: '{agg}'.")
    where_sql = ""
    params: list[Any] = []
    if group_col and group_value is not None and str(group_value).strip() != "":
        gcol = _assert_ident(group_col, "Coluna de filtro")
        where_sql = f"WHERE CAST({gcol} AS VARCHAR) = ?"
        params.append(str(group_value).strip())
    sql = (
        f"SELECT CAST({dcol} AS VARCHAR) AS dt, {agg_sql}(CAST({tcol} AS DOUBLE)) AS val "
        f"FROM {tbl} {where_sql} GROUP BY dt ORDER BY dt ASC"
    )
    try:
        repository._assert_sql_tables_allowed(sql, user)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc))
    rows = repository.conn.execute(sql, params).fetchall() if params else repository.conn.execute(sql).fetchall()
    dates = [str(r[0]) for r in rows if r[0] is not None and r[1] is not None]
    values = [float(r[1]) for r in rows if r[0] is not None and r[1] is not None]
    return dates, values


@router.get("/models")
async def list_saved_models(user: UserContext = Depends(get_current_user)):
    uid = user.user_id or user.username
    return {"models": model_store.list_models(uid)}


@router.post("/models")
async def save_trained_model(
    body: SaveLstmModelRequest,
    user: UserContext = Depends(get_current_user),
):
    uid = user.user_id or user.username
    saved = model_store.save_model(
        uid,
        name=body.name,
        table=_assert_ident(body.table, "Tabela"),
        date_col=_assert_ident(body.date_col, "Coluna de data"),
        target_col=_assert_ident(body.target_col, "Coluna alvo"),
        agg=body.agg,
        group_col=body.group_col,
        group_value=body.group_value,
        horizon=body.horizon,
        metrics=body.metrics,
        artifact=body.artifact,
        engine=body.engine,
    )
    return saved


@router.post("/models/{model_id}/predict")
async def predict_saved_model(
    model_id: str,
    body: PredictSavedModelRequest | None = None,
    user: UserContext = Depends(get_current_user),
):
    uid = user.user_id or user.username
    try:
        record = model_store.load_model(uid, model_id)
    except FileNotFoundError:
        raise HTTPException(status_code=404, detail="Modelo não encontrado.")
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    dates, values = _fetch_series(
        user,
        record["table"],
        record["date_col"],
        record["target_col"],
        record.get("agg", "sum"),
        record.get("group_col"),
        record.get("group_value"),
    )
    horizon = (body.horizon if body and body.horizon else record.get("horizon", 12))
    try:
        result = await asyncio.to_thread(
            predict_with_artifact,
            record["artifact"],
            dates,
            values,
            horizon=int(horizon),
            metrics=record.get("metrics"),
        )
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    return {
        "model_id": record["id"],
        "model_name": record["name"],
        "table": record["table"],
        "date_col": record["date_col"],
        "target_col": record["target_col"],
        "agg": record.get("agg", "sum"),
        **result,
    }


@router.delete("/models/{model_id}")
async def delete_saved_model(
    model_id: str,
    user: UserContext = Depends(get_current_user),
):
    uid = user.user_id or user.username
    try:
        deleted = model_store.delete_model(uid, model_id)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    if not deleted:
        raise HTTPException(status_code=404, detail="Modelo não encontrado.")
    return {"deleted": True, "id": model_id}

