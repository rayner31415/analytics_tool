"""FastAPI router for JupyterLab-style Python & R notebook execution,
live widgets, static security validation, and Django AuditLog capture.
"""

from __future__ import annotations

import asyncio
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Request
import httpx
from pydantic import BaseModel, Field

from auth import UserContext, get_current_user
from config import settings
from views.notebooks.kernel_manager import kernel_manager
from views.notebooks.security import validate_notebook_code

router = APIRouter(prefix="/api/notebooks", tags=["notebooks"])


class NotebookExecuteRequest(BaseModel):
    notebook_id: str = Field(default="default")
    kernel: str = Field(default="python", pattern="^(python|r)$")
    code: str = Field(default="")
    timeout_seconds: int = Field(default=60, ge=5, le=180)


class NotebookRestartRequest(BaseModel):
    notebook_id: str = Field(default="default")
    kernel: str = Field(default="python", pattern="^(python|r)$")


class NotebookWidgetEventRequest(BaseModel):
    notebook_id: str = Field(default="default")
    widget_id: str
    event_type: str = Field(default="change", pattern="^(change|click)$")
    value: Any = None
    values: dict[str, Any] | None = None


class NotebookCompleteRequest(BaseModel):
    notebook_id: str = Field(default="default")
    kernel: str = Field(default="python", pattern="^(python|r)$")
    code: str = Field(default="")
    cursor_pos: int = Field(default=0, ge=0)


async def _log_notebook_audit(
    request: Request,
    event_type: str,
    details: str,
    status_code: int,
    path: str = "/api/notebooks/execute",
) -> None:
    auth_header = request.headers.get("authorization", "")
    if not auth_header:
        return
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            resp = await client.post(
                f"{settings.core_django_url}/audit/log_event/",
                headers={"Authorization": auth_header},
                json={
                    "method": "POST",
                    "path": path,
                    "event_type": event_type,
                    "details": details[:1800],
                    "status_code": status_code,
                },
            )
            if resp.status_code not in (200, 201):
                print(f"[audit] Falha ao registrar {event_type}: HTTP {resp.status_code} - {resp.text[:200]}")
    except Exception as exc:
        print(f"[audit] Erro ao enviar evento {event_type}: {exc}")


@router.get("/kernels")
async def list_kernels(user: UserContext = Depends(get_current_user)):
    return {"kernels": kernel_manager.available_kernels()}


@router.post("/execute")
async def execute_cell(
    body: NotebookExecuteRequest,
    request: Request,
    user: UserContext = Depends(get_current_user),
):
    violation = validate_notebook_code(body.kernel, body.code)
    if violation:
        await _log_notebook_audit(
            request,
            event_type="malicious_notebook",
            details=f"[{body.kernel.upper()} | nb={body.notebook_id}] {violation} | CODE: {body.code[:260]}",
            status_code=403,
        )
        return {
            "execution_count": None,
            "status": "error",
            "duration_ms": 0.0,
            "outputs": [
                {
                    "output_type": "error",
                    "ename": "SecurityViolationError",
                    "evalue": f"Ação bloqueada e registrada na auditoria: {violation}",
                    "traceback": [
                        f"SecurityViolationError: {violation}",
                        "Esta tentativa foi registrada no log de auditoria de segurança.",
                    ],
                }
            ],
        }

    try:
        result = await asyncio.to_thread(
            kernel_manager.execute_cell,
            user,
            body.notebook_id,
            body.kernel,
            body.code,
            body.timeout_seconds,
        )
        # Forward any per-query DuckDB audit events (allowed, unauthorized, malicious SQL)
        for ev in result.pop("audit_events", []) or []:
            await _log_notebook_audit(
                request,
                event_type=str(ev.get("event_type", "sql_query")),
                details=str(ev.get("details", "")),
                status_code=int(ev.get("status_code", 200)),
                path=str(ev.get("path", "/api/notebooks/duckdb")),
            )
        if result.get("status") == "error":
            await _log_notebook_audit(
                request,
                event_type="notebook_error",
                details=f"[{body.kernel.upper()} | nb={body.notebook_id}] Erro na execução | CODE: {body.code[:220]}",
                status_code=400,
            )
        else:
            await _log_notebook_audit(
                request,
                event_type="notebook_exec",
                details=f"[{body.kernel.upper()} | nb={body.notebook_id}] OK ({result.get('duration_ms', 0)}ms)",
                status_code=200,
            )
        return result
    except Exception as exc:
        await _log_notebook_audit(
            request,
            event_type="notebook_error",
            details=f"[{body.kernel.upper()} | nb={body.notebook_id}] {exc}",
            status_code=500,
        )
        raise HTTPException(status_code=500, detail=f"Erro ao executar célula: {exc}") from exc


@router.post("/widget-event")
async def trigger_widget_event(
    body: NotebookWidgetEventRequest,
    request: Request,
    user: UserContext = Depends(get_current_user),
):
    try:
        result = await asyncio.to_thread(
            kernel_manager.handle_widget_event,
            user,
            body.notebook_id,
            body.widget_id,
            body.values,
            body.value,
            body.event_type,
        )
        return result
    except Exception as exc:
        await _log_notebook_audit(
            request,
            event_type="notebook_error",
            details=f"[widget={body.widget_id} | nb={body.notebook_id}] {exc}",
            status_code=500,
            path="/api/notebooks/widget-event",
        )
        raise HTTPException(
            status_code=500, detail=f"Erro no callback do widget: {exc}"
        ) from exc


@router.post("/complete")
async def complete_code(
    body: NotebookCompleteRequest,
    user: UserContext = Depends(get_current_user),
):
    return await asyncio.to_thread(
        kernel_manager.complete_code,
        user,
        body.notebook_id,
        body.kernel,
        body.code,
        body.cursor_pos,
    )


@router.post("/restart")
async def restart_kernel(
    body: NotebookRestartRequest,
    request: Request,
    user: UserContext = Depends(get_current_user),
):
    await _log_notebook_audit(
        request,
        event_type="notebook_restart",
        details=f"Kernel {body.kernel.upper()} reiniciado (nb={body.notebook_id})",
        status_code=200,
        path="/api/notebooks/restart",
    )
    return kernel_manager.restart_kernel(user, body.notebook_id, body.kernel)
