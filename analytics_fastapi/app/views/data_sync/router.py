import asyncio
from typing import Any

from fastapi import APIRouter, Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials
from pydantic import BaseModel, Field

from auth import UserContext, bearer_scheme, get_current_user
from .scheduler import sync_scheduler

router = APIRouter(prefix="/api/data-sync", tags=["data-sync"])


class DataSyncRunRequest(BaseModel):
    id: int | None = None
    name: str = "Carga Externa"
    source_type: str = "bigquery"
    target_table: str
    source_query: str = ""
    connection_config: dict[str, Any] = Field(default_factory=dict)
    frequency_minutes: int = 60
    is_active: bool = True
    cascade_views: bool = True
    cascade_analyses: bool = True


def _require_admin(user: UserContext) -> None:
    if user.role != "admin":
        raise HTTPException(
            status_code=403,
            detail="Apenas administradores podem gerenciar cargas agendadas.",
        )


@router.get("/status")
async def get_scheduler_status(user: UserContext = Depends(get_current_user)):
    _require_admin(user)
    return sync_scheduler.status()


@router.post("/register")
async def register_sync_job(
    payload: DataSyncRunRequest,
    user: UserContext = Depends(get_current_user),
):
    _require_admin(user)
    if payload.id is not None:
        sync_scheduler.register_job(payload.model_dump())
    return {"registered": True, "scheduler": sync_scheduler.status()}


@router.delete("/unregister/{job_id}")
async def unregister_sync_job(
    job_id: int,
    user: UserContext = Depends(get_current_user),
):
    _require_admin(user)
    sync_scheduler.unregister_job(job_id)
    return {"unregistered": True, "scheduler": sync_scheduler.status()}


@router.post("/run")
async def run_sync_job_now(
    payload: DataSyncRunRequest,
    user: UserContext = Depends(get_current_user),
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
):
    _require_admin(user)
    token = credentials.credentials if credentials else None
    try:
        if payload.id is not None:
            sync_scheduler.register_job(payload.model_dump())
        return await asyncio.to_thread(
            sync_scheduler.execute_job_sync,
            payload.model_dump(),
            token,
        )
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

