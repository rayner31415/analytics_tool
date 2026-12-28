"""Background asyncio scheduler for periodic notebook execution backed by
`core_django` (`NotebookSchedule` / `NotebookScheduleRun` / `AuditLog`).

Uses an HMAC-SHA256 service key derived from `DJANGO_SECRET_KEY` (never stores
user JWTs on disk) so background runs always fetch the latest notebook cells
from `core_django` and persist execution + AuditLog records reliably even after
a FastAPI restart.
"""

from __future__ import annotations

import asyncio
from datetime import datetime, timezone
import hashlib
import hmac
import time
from typing import Any

import httpx

from auth import UserContext
from config import settings
from views.notebooks.kernel_manager import kernel_manager
from views.notebooks.security import validate_notebook_code

_INTERNAL_HEADER = "X-Internal-Service-Key"
_INTERNAL_SALT = b"notebook-scheduler-v1"


def internal_service_headers() -> dict[str, str]:
    key = hmac.new(
        (settings.django_secret_key or "").encode("utf-8"),
        _INTERNAL_SALT,
        hashlib.sha256,
    ).hexdigest()
    return {_INTERNAL_HEADER: key}


class NotebookScheduler:
    """Lightweight asyncio scheduler executing `core_django` NotebookSchedules."""

    def __init__(self, poll_seconds: int = 15) -> None:
        self._poll_seconds = poll_seconds
        self._task: asyncio.Task | None = None
        self._running = False
        self._last_tick: str | None = None
        self._in_flight: set[int] = set()
        self._last_error: str | None = None

    def start(self) -> None:
        if self._running:
            return
        self._running = True
        self._task = asyncio.create_task(self._loop())

    async def stop(self) -> None:
        self._running = False
        if self._task is not None:
            self._task.cancel()
            try:
                await self._task
            except asyncio.CancelledError:
                pass
            self._task = None

    def status(self) -> dict[str, Any]:
        return {
            "running": self._running,
            "last_tick": self._last_tick,
            "poll_seconds": self._poll_seconds,
            "in_flight": sorted(self._in_flight),
            "last_error": self._last_error,
            "backend": "core_django",
        }

    def _build_owner_context(self, bundle: dict[str, Any]) -> UserContext:
        raw_tables = bundle.get("owner_allowed_tables")
        allowed_tables = set(raw_tables) if isinstance(raw_tables, list) else None
        return UserContext(
            user_id=int(bundle["owner_user_id"]),
            username=str(bundle.get("owner_username") or "scheduled"),
            email=str(bundle.get("owner_email") or ""),
            role=str(bundle.get("owner_role") or "viewer"),
            allowed_tables=allowed_tables,
        )

    def _execute_cells_sync(
        self,
        bundle: dict[str, Any],
        run_tag: str,
    ) -> dict[str, Any]:
        """Executes all code cells of the live notebook sequentially in an isolated session."""
        kernel = str(bundle.get("kernel") or "python")
        schedule_id = bundle["id"]
        notebook_id = f"sched-{schedule_id}-{run_tag}"
        timeout_seconds = max(5, min(180, int(bundle.get("timeout_seconds") or 60)))
        user = self._build_owner_context(bundle)
        cells = bundle.get("cells") or []

        started_t = time.perf_counter()
        cells_total = 0
        cells_ok = 0
        cells_error = 0
        security_blocked = False
        error_summary = ""
        audit_events: list[dict[str, Any]] = []

        try:
            for idx, cell in enumerate(cells):
                if not isinstance(cell, dict):
                    continue
                if cell.get("cell_type", "code") != "code":
                    continue
                source = cell.get("source", "")
                if isinstance(source, list):
                    source = "".join(str(s) for s in source)
                source = str(source or "")
                if not source.strip():
                    continue

                cells_total += 1
                violation = validate_notebook_code(kernel, source)
                if violation:
                    cells_error += 1
                    security_blocked = True
                    error_summary = f"Célula {idx + 1}: bloqueada por segurança ({violation})"
                    audit_events.append(
                        {
                            "event_type": "malicious_notebook",
                            "details": (
                                f"[SCHED | {kernel.upper()} | sched={schedule_id} | "
                                f"nb={bundle.get('notebook_id')}] {violation} | CODE: {source[:220]}"
                            ),
                            "status_code": 403,
                        }
                    )
                    break

                res = kernel_manager.execute_cell(
                    user=user,
                    notebook_id=notebook_id,
                    kernel=kernel,
                    code=source,
                    timeout_seconds=timeout_seconds,
                )
                for ev in res.get("audit_events") or []:
                    audit_events.append(ev)

                if res.get("status") == "error":
                    cells_error += 1
                    err_outputs = [
                        o for o in (res.get("outputs") or []) if o.get("type") == "error"
                    ]
                    if err_outputs:
                        error_summary = (
                            f"Célula {idx + 1}: "
                            f"{err_outputs[0].get('ename', 'Error')}: "
                            f"{err_outputs[0].get('evalue', '')}"
                        )[:400]
                    else:
                        error_summary = f"Célula {idx + 1}: erro de execução."
                    break
                cells_ok += 1
        finally:
            try:
                kernel_manager.restart_session(user=user, notebook_id=notebook_id, kernel=kernel)
            except Exception:
                pass

        duration_ms = round((time.perf_counter() - started_t) * 1000.0, 2)
        if security_blocked:
            run_status = "blocked"
        elif cells_error > 0:
            run_status = "error"
        else:
            run_status = "success"

        return {
            "status": run_status,
            "duration_ms": duration_ms,
            "cells_total": cells_total,
            "cells_ok": cells_ok,
            "cells_error": cells_error,
            "error_summary": error_summary,
            "audit_events": audit_events,
        }

    async def execute_bundle(
        self,
        bundle: dict[str, Any],
        *,
        trigger: str = "scheduled",
    ) -> dict[str, Any]:
        schedule_id = int(bundle["id"])
        if schedule_id in self._in_flight:
            return {
                "schedule": schedule_id,
                "status": "skipped",
                "error_summary": "Execução anterior ainda em andamento.",
            }

        self._in_flight.add(schedule_id)
        started_at = datetime.now(timezone.utc)
        run_tag = str(int(time.time()))
        try:
            result = await asyncio.to_thread(self._execute_cells_sync, bundle, run_tag)
        finally:
            self._in_flight.discard(schedule_id)
        finished_at = datetime.now(timezone.utc)

        payload = {
            "trigger": trigger,
            "started_at": started_at.isoformat(),
            "finished_at": finished_at.isoformat(),
            **result,
        }
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.post(
                f"{settings.core_django_url}/notebook-schedules/{schedule_id}/record_run/",
                headers=internal_service_headers(),
                json=payload,
            )
            resp.raise_for_status()
            return resp.json()

    async def execute_schedule_by_id(
        self,
        schedule_id: int,
        *,
        trigger: str = "manual",
    ) -> dict[str, Any]:
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.get(
                f"{settings.core_django_url}/notebook-schedules/{schedule_id}/bundle/",
                headers=internal_service_headers(),
            )
            resp.raise_for_status()
            bundle = resp.json()
        return await self.execute_bundle(bundle, trigger=trigger)

    async def _loop(self) -> None:
        while self._running:
            self._last_tick = datetime.now(timezone.utc).isoformat()
            try:
                async with httpx.AsyncClient(timeout=10.0) as client:
                    resp = await client.get(
                        f"{settings.core_django_url}/notebook-schedules/due/",
                        headers=internal_service_headers(),
                    )
                    if resp.status_code == 200:
                        self._last_error = None
                        for bundle in (resp.json().get("schedules") or []):
                            await self.execute_bundle(bundle, trigger="scheduled")
                    else:
                        self._last_error = f"HTTP {resp.status_code} ao consultar /due/"
            except Exception as exc:
                self._last_error = str(exc)[:240]
            await asyncio.sleep(self._poll_seconds)


notebook_scheduler = NotebookScheduler()
