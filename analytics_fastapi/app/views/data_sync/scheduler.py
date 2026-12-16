import asyncio
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import time
from typing import Any

import httpx

from config import settings
from .cascade import run_cascade_refresh
from .connectors import get_connector

_SCHEDULE_FILE = Path("data_lake/sync_schedules.json")


class DataSyncScheduler:
    """Lightweight asyncio background scheduler for periodic external DB loads
    and cascading refreshes across DuckDB views/MVs/analyses.
    """

    def __init__(self) -> None:
        self._jobs: dict[int, dict[str, Any]] = {}
        self._task: asyncio.Task | None = None
        self._running = False
        self._last_tick: str | None = None
        self._load_persisted()

    def _load_persisted(self) -> None:
        if not _SCHEDULE_FILE.exists():
            return
        try:
            raw = json.loads(_SCHEDULE_FILE.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                self._jobs = {int(k): v for k, v in raw.items()}
        except Exception:
            self._jobs = {}

    def _persist(self) -> None:
        try:
            _SCHEDULE_FILE.parent.mkdir(parents=True, exist_ok=True)
            _SCHEDULE_FILE.write_text(
                json.dumps(self._jobs, ensure_ascii=False, indent=2),
                encoding="utf-8",
            )
        except Exception:
            pass

    def register_job(self, job: dict[str, Any]) -> None:
        job_id = int(job["id"])
        freq = max(1, int(job.get("frequency_minutes") or 60))
        existing = self._jobs.get(job_id, {})
        next_run = existing.get("next_run_at") or (
            datetime.now(timezone.utc) + timedelta(minutes=freq)
        ).isoformat()
        self._jobs[job_id] = {
            "id": job_id,
            "name": job.get("name", f"Job {job_id}"),
            "source_type": job.get("source_type", "bigquery"),
            "target_table": job.get("target_table", ""),
            "source_query": job.get("source_query", ""),
            "connection_config": job.get("connection_config") or {},
            "frequency_minutes": freq,
            "is_active": bool(job.get("is_active", True)),
            "cascade_views": bool(job.get("cascade_views", True)),
            "cascade_analyses": bool(job.get("cascade_analyses", True)),
            "next_run_at": next_run,
            "last_run_at": existing.get("last_run_at"),
            "last_status": existing.get("last_status", "idle"),
        }
        self._persist()

    def unregister_job(self, job_id: int) -> None:
        self._jobs.pop(int(job_id), None)
        self._persist()

    def _fetch_job_secret(self, job_id: int | None, auth_token: str | None) -> str:
        if not job_id or not auth_token:
            return ""
        try:
            with httpx.Client(timeout=5.0) as client:
                resp = client.get(
                    f"{settings.core_django_url}/data-sync-jobs/{int(job_id)}/secret/",
                    headers={"Authorization": f"Bearer {auth_token}"},
                )
                if resp.status_code == 200:
                    return str(resp.json().get("auth_secret") or "")
        except Exception:
            pass
        return ""

    def execute_job_sync(
        self,
        job: dict[str, Any],
        auth_token: str | None = None,
    ) -> dict[str, Any]:
        t0 = time.monotonic()
        connector = get_connector(job.get("source_type", "bigquery"))
        auth_secret = self._fetch_job_secret(job.get("id"), auth_token)
        load_res = connector.load_into_duckdb(
            target_table=job["target_table"],
            source_query=job.get("source_query", ""),
            connection_config=job.get("connection_config") or {},
            auth_secret=auth_secret,
        )
        cascade_res = run_cascade_refresh(
            root_table=load_res["target_table"],
            cascade_views=bool(job.get("cascade_views", True)),
            cascade_analyses=bool(job.get("cascade_analyses", True)),
            auth_token=auth_token,
        )
        duration_ms = round((time.monotonic() - t0) * 1000.0, 2)
        now = datetime.now(timezone.utc)
        job_id = job.get("id")
        if job_id is not None and int(job_id) in self._jobs:
            entry = self._jobs[int(job_id)]
            freq = max(1, int(entry.get("frequency_minutes") or 60))
            entry["last_run_at"] = now.isoformat()
            entry["next_run_at"] = (now + timedelta(minutes=freq)).isoformat()
            entry["last_status"] = "success"
            self._persist()

        return {
            "status": "success",
            "rows_loaded": load_res["rows_loaded"],
            "mode": load_res["mode"],
            "target_table": load_res["target_table"],
            "duration_ms": duration_ms,
            **cascade_res,
        }

    async def _loop(self) -> None:
        self._running = True
        while self._running:
            self._last_tick = datetime.now(timezone.utc).isoformat()
            now = datetime.now(timezone.utc)
            for entry in list(self._jobs.values()):
                if not entry.get("is_active") or not entry.get("target_table"):
                    continue
                next_str = entry.get("next_run_at")
                try:
                    due = datetime.fromisoformat(next_str) if next_str else now
                except Exception:
                    due = now
                if now >= due:
                    try:
                        await asyncio.to_thread(self.execute_job_sync, entry, None)
                    except Exception as exc:
                        entry["last_status"] = "error"
                        entry["last_error"] = str(exc)
                        freq = max(1, int(entry.get("frequency_minutes") or 60))
                        entry["next_run_at"] = (now + timedelta(minutes=freq)).isoformat()
                        self._persist()
            await asyncio.sleep(30)

    def start(self) -> None:
        if self._task is None or self._task.done():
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
        active = [j for j in self._jobs.values() if j.get("is_active")]
        return {
            "running": self._running,
            "last_tick": self._last_tick,
            "total_jobs": len(self._jobs),
            "active_jobs": len(active),
        }


sync_scheduler = DataSyncScheduler()

