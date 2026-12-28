"""FastAPI router for scheduled notebook executions, backed by `core_django`."""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, Request
import httpx
from pydantic import BaseModel, Field

from auth import UserContext, get_current_user
from config import settings
from views.notebooks.scheduler import notebook_scheduler

router = APIRouter(prefix="/api/notebooks/schedules", tags=["notebook-schedules"])


class NotebookScheduleCreateRequest(BaseModel):
    name: str = Field(..., min_length=1, max_length=120)
    notebook_id: int | str
    notebook_title: str = Field(default="")
    kernel: str = Field(default="python", pattern="^(python|r)$")
    cells: list[dict[str, Any]] = Field(default_factory=list)
    schedule_type: str = Field(default="interval", pattern="^(interval|daily)$")
    frequency_minutes: int = Field(default=60, ge=1, le=10080)
    time_of_day: str | None = Field(default=None)
    timeout_seconds: int = Field(default=60, ge=5, le=180)
    is_active: bool = Field(default=True)


class NotebookScheduleUpdateRequest(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=120)
    schedule_type: str | None = Field(default=None, pattern="^(interval|daily)$")
    frequency_minutes: int | None = Field(default=None, ge=1, le=10080)
    time_of_day: str | None = None
    timeout_seconds: int | None = Field(default=None, ge=5, le=180)
    is_active: bool | None = None


def _auth_headers(request: Request) -> dict[str, str]:
    auth = request.headers.get("authorization", "")
    if not auth:
        raise HTTPException(status_code=401, detail="Authorization header ausente.")
    return {"Authorization": auth}


def _raise_from_django(resp: httpx.Response) -> None:
    try:
        detail = resp.json()
    except Exception:
        detail = resp.text[:400]
    raise HTTPException(status_code=resp.status_code, detail=detail)


@router.get("/status")
async def scheduler_status(user: UserContext = Depends(get_current_user)):
    return notebook_scheduler.status()


@router.get("/runs/all")
async def list_all_runs(
    request: Request,
    limit: int = Query(default=50, ge=1, le=200),
    user: UserContext = Depends(get_current_user),
):
    async with httpx.AsyncClient(timeout=10.0) as client:
        resp = await client.get(
            f"{settings.core_django_url}/notebook-schedules/runs_all/",
            headers=_auth_headers(request),
            params={"limit": limit},
        )
    if resp.status_code != 200:
        _raise_from_django(resp)
    return resp.json()


@router.get("")
async def list_schedules(
    request: Request,
    notebook_id: str | None = Query(default=None),
    user: UserContext = Depends(get_current_user),
):
    params = {"notebook_id": notebook_id} if notebook_id else None
    async with httpx.AsyncClient(timeout=10.0) as client:
        resp = await client.get(
            f"{settings.core_django_url}/notebook-schedules/",
            headers=_auth_headers(request),
            params=params,
        )
    if resp.status_code != 200:
        _raise_from_django(resp)
    data = resp.json()
    schedules = data.get("results", data) if isinstance(data, dict) else data
    return {"schedules": schedules}


@router.post("")
async def create_schedule(
    body: NotebookScheduleCreateRequest,
    request: Request,
    user: UserContext = Depends(get_current_user),
):
    try:
        notebook_pk = int(body.notebook_id)
    except (TypeError, ValueError):
        raise HTTPException(
            status_code=400,
            detail="Salve o notebook no core_django antes de agendar.",
        )

    payload = {
        "name": body.name,
        "notebook": notebook_pk,
        "schedule_type": body.schedule_type,
        "frequency_minutes": body.frequency_minutes,
        "time_of_day": body.time_of_day,
        "timeout_seconds": body.timeout_seconds,
        "is_active": body.is_active,
    }
    async with httpx.AsyncClient(timeout=10.0) as client:
        resp = await client.post(
            f"{settings.core_django_url}/notebook-schedules/",
            headers=_auth_headers(request),
            json=payload,
        )
    if resp.status_code not in (200, 201):
        _raise_from_django(resp)
    return resp.json()


@router.put("/{schedule_id}")
async def update_schedule(
    schedule_id: int,
    body: NotebookScheduleUpdateRequest,
    request: Request,
    user: UserContext = Depends(get_current_user),
):
    patch = {k: v for k, v in body.model_dump().items() if v is not None}
    async with httpx.AsyncClient(timeout=10.0) as client:
        resp = await client.patch(
            f"{settings.core_django_url}/notebook-schedules/{schedule_id}/",
            headers=_auth_headers(request),
            json=patch,
        )
    if resp.status_code != 200:
        _raise_from_django(resp)
    return resp.json()


@router.post("/{schedule_id}/toggle")
async def toggle_schedule(
    schedule_id: int,
    request: Request,
    user: UserContext = Depends(get_current_user),
):
    async with httpx.AsyncClient(timeout=10.0) as client:
        resp = await client.post(
            f"{settings.core_django_url}/notebook-schedules/{schedule_id}/toggle/",
            headers=_auth_headers(request),
        )
    if resp.status_code != 200:
        _raise_from_django(resp)
    return resp.json()


@router.post("/{schedule_id}/run")
async def run_schedule_now(
    schedule_id: int,
    request: Request,
    user: UserContext = Depends(get_current_user),
):
    # Verify caller permissions against core_django first
    async with httpx.AsyncClient(timeout=10.0) as client:
        check = await client.get(
            f"{settings.core_django_url}/notebook-schedules/{schedule_id}/",
            headers=_auth_headers(request),
        )
    if check.status_code != 200:
        _raise_from_django(check)
    return await notebook_scheduler.execute_schedule_by_id(
        schedule_id,
        trigger="manual",
    )


@router.delete("/{schedule_id}")
async def delete_schedule(
    schedule_id: int,
    request: Request,
    user: UserContext = Depends(get_current_user),
):
    async with httpx.AsyncClient(timeout=10.0) as client:
        resp = await client.delete(
            f"{settings.core_django_url}/notebook-schedules/{schedule_id}/",
            headers=_auth_headers(request),
        )
    if resp.status_code not in (200, 204):
        _raise_from_django(resp)
    return {"deleted": True, "id": schedule_id}


@router.get("/{schedule_id}/runs")
async def list_schedule_runs(
    schedule_id: int,
    request: Request,
    limit: int = Query(default=50, ge=1, le=200),
    user: UserContext = Depends(get_current_user),
):
    async with httpx.AsyncClient(timeout=10.0) as client:
        resp = await client.get(
            f"{settings.core_django_url}/notebook-schedules/{schedule_id}/runs/",
            headers=_auth_headers(request),
            params={"limit": limit},
        )
    if resp.status_code != 200:
        _raise_from_django(resp)
    return resp.json()
