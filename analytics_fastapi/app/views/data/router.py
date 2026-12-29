import asyncio
from fastapi import APIRouter, Body, Depends, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import Response, StreamingResponse
import httpx
from pydantic import BaseModel

from auth import UserContext, get_current_user
from config import settings
from data_lake.factory import repository

router = APIRouter(prefix="/api", tags=["data"])


class SqlQueryRequest(BaseModel):
    sql: str


class RenameTableRequest(BaseModel):
    new_name: str


@router.get("/tables")
def list_tables(user: UserContext = Depends(get_current_user)):
    return {
        "user": user.username,
        "role": user.role,
        "agency_id": user.agency_id,
        "tables": repository.list_tables(user),
    }


async def _log_audit(request: Request, event_type: str, details: str, status_code: int) -> None:
    auth_header = request.headers.get("authorization", "")
    if not auth_header:
        return
    try:
        async with httpx.AsyncClient(timeout=2.0) as client:
            await client.post(
                f"{settings.core_django_url}/audit/log_event/",
                headers={"Authorization": auth_header},
                json={
                    "method": "POST",
                    "path": "/api/query",
                    "event_type": event_type,
                    "details": details,
                    "status_code": status_code,
                },
            )
    except Exception:
        pass


@router.post("/query")
async def run_query(
    body: SqlQueryRequest,
    request: Request,
    user: UserContext = Depends(get_current_user),
):
    try:
        res = repository.execute_query(body.sql, user)
        await _log_audit(request, "sql_query", body.sql[:500], 200)
        return res
    except ValueError as exc:
        await _log_audit(request, "malicious_sql", f"{exc} | SQL: {body.sql[:300]}", 400)
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:
        await _log_audit(request, "sql_error", f"{exc} | SQL: {body.sql[:300]}", 400)
        raise HTTPException(status_code=400, detail=f"Erro na query: {exc}") from exc


@router.post("/upload-csv")
async def upload_csv(
    file: UploadFile = File(...),
    table_name: str | None = Form(None),
    user: UserContext = Depends(get_current_user),
):
    if not file.filename or not file.filename.lower().endswith(".csv"):
        raise HTTPException(status_code=400, detail="Envie um arquivo .csv válido.")
    content = await file.read()
    if not content:
        raise HTTPException(status_code=400, detail="O arquivo CSV está vazio.")
    try:
        return repository.load_user_csv(file.filename, content, user, table_name)
    except Exception as exc:
        raise HTTPException(status_code=400, detail=f"Erro ao carregar CSV: {exc}") from exc


@router.delete("/session")
def clear_session(user: UserContext = Depends(get_current_user)):
    repository.clear_user_session(user)
    return {"status": "cleared"}


@router.patch("/tables/{table_name}")
def rename_temp_table(
    table_name: str,
    body: RenameTableRequest,
    user: UserContext = Depends(get_current_user),
):
    try:
        return repository.rename_user_csv(table_name, body.new_name, user)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.post("/tables/{table_name}/persist")
def persist_temp_table(
    table_name: str,
    user: UserContext = Depends(get_current_user),
):
    try:
        return repository.persist_user_csv(table_name, user)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.post("/query/stream")
def stream_query(
    payload: SqlQueryRequest,
    user: UserContext = Depends(get_current_user),
):
    try:
        generator = repository.stream_query(payload.sql, user)
        return StreamingResponse(generator, media_type="application/x-ndjson")
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.post("/query/arrow")
async def query_arrow(
    request: Request,
    user: UserContext = Depends(get_current_user),
):
    sql = ""
    try:
        body = await request.json()
        sql = str(body.get("sql", ""))
        data = await asyncio.to_thread(repository.execute_query_arrow, sql, user)
        return Response(
            content=data,
            media_type="application/vnd.apache.arrow.stream",
        )
    except ValueError as exc:
        await _log_audit(request, "malicious_sql", f"{exc} | SQL: {sql[:300]}", 400)
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:
        await _log_audit(request, "sql_error", f"{exc} | SQL: {sql[:300]}", 400)
        raise HTTPException(status_code=400, detail=f"Erro na query: {exc}") from exc


@router.delete("/tables/{table_name}")
def delete_temp_table(
    table_name: str,
    user: UserContext = Depends(get_current_user),
):
    try:
        repository.delete_user_csv(table_name, user)
        return {"status": "deleted", "table": table_name}
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc


@router.post("/tables/{table_name}/persist")
def persist_temp_table(
    table_name: str,
    user: UserContext = Depends(get_current_user),
):
    try:
        return repository.persist_user_csv(table_name, user)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

