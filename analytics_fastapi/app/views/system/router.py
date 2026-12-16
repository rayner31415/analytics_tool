from collections import deque
from dataclasses import dataclass, field
from datetime import datetime, timezone
import os
import shutil
import time
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from auth import UserContext, get_current_user
from data_lake.factory import repository

router = APIRouter(prefix="/api/system", tags=["system"])


@dataclass
class SystemState:
    start_time: float = field(default_factory=time.monotonic)
    llm_max_tokens: int = 1024
    blocked_ips: set[str] = field(default_factory=set)
    request_logs: deque[dict[str, Any]] = field(default_factory=lambda: deque(maxlen=120))


system_state = SystemState()


def _require_admin(user: UserContext = Depends(get_current_user)) -> UserContext:
    if user.role != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas administradores podem acessar o monitor do sistema.",
        )
    return user


def _read_cpu_percent() -> float:
    try:
        import psutil  # type: ignore

        return float(psutil.cpu_percent(interval=0.0))
    except Exception:
        try:
            load1, _, _ = os.getloadavg()
            cpus = os.cpu_count() or 1
            return round(min(100.0, (load1 / cpus) * 100.0), 1)
        except Exception:
            return 0.0


def _read_memory_info() -> dict[str, float]:
    try:
        import psutil  # type: ignore

        vm = psutil.virtual_memory()
        return {
            "percent": round(float(vm.percent), 1),
            "used_gb": round(vm.used / (1024**3), 2),
            "total_gb": round(vm.total / (1024**3), 2),
        }
    except Exception:
        try:
            meminfo: dict[str, int] = {}
            with open("/proc/meminfo", encoding="utf-8") as f:
                for line in f:
                    parts = line.split(":")
                    if len(parts) == 2:
                        val = int(parts[1].strip().split()[0])
                        meminfo[parts[0]] = val
            total_kb = meminfo.get("MemTotal", 1)
            avail_kb = meminfo.get("MemAvailable", total_kb)
            used_kb = max(0, total_kb - avail_kb)
            return {
                "percent": round((used_kb / total_kb) * 100.0, 1),
                "used_gb": round((used_kb * 1024) / (1024**3), 2),
                "total_gb": round((total_kb * 1024) / (1024**3), 2),
            }
        except Exception:
            return {"percent": 0.0, "used_gb": 0.0, "total_gb": 0.0}


def _read_disk_info() -> dict[str, float]:
    try:
        usage = shutil.disk_usage("/")
        return {
            "percent": round((usage.used / usage.total) * 100.0, 1),
            "used_gb": round(usage.used / (1024**3), 2),
            "total_gb": round(usage.total / (1024**3), 2),
        }
    except Exception:
        return {"percent": 0.0, "used_gb": 0.0, "total_gb": 0.0}


def record_request_log(
    ip: str,
    method: str,
    path: str,
    status_code: int,
    duration_ms: float,
) -> None:
    system_state.request_logs.appendleft(
        {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "ip": ip,
            "method": method,
            "path": path,
            "status_code": status_code,
            "duration_ms": round(duration_ms, 1),
        }
    )


class LlmTokensPayload(BaseModel):
    max_tokens: int = Field(ge=64, le=8192)


class IpPayload(BaseModel):
    ip: str = Field(min_length=3, max_length=64)


@router.get("/metrics")
def get_system_metrics(_: UserContext = Depends(_require_admin)):
    return {
        "cpu_percent": _read_cpu_percent(),
        "memory": _read_memory_info(),
        "disk": _read_disk_info(),
        "uptime_seconds": int(time.monotonic() - system_state.start_time),
        "llm_max_tokens": system_state.llm_max_tokens,
        "blocked_ips": sorted(system_state.blocked_ips),
        "recent_requests": list(system_state.request_logs),
    }


@router.post("/llm-tokens")
def update_llm_tokens(
    payload: LlmTokensPayload,
    _: UserContext = Depends(_require_admin),
):
    system_state.llm_max_tokens = payload.max_tokens
    return {"llm_max_tokens": system_state.llm_max_tokens}


@router.post("/block-ip")
def block_ip(
    payload: IpPayload,
    _: UserContext = Depends(_require_admin),
):
    ip = payload.ip.strip()
    system_state.blocked_ips.add(ip)
    return {"blocked_ips": sorted(system_state.blocked_ips)}


@router.post("/unblock-ip")
def unblock_ip(
    payload: IpPayload,
    _: UserContext = Depends(_require_admin),
):
    ip = payload.ip.strip()
    system_state.blocked_ips.discard(ip)
    return {"blocked_ips": sorted(system_state.blocked_ips)}


@router.post("/hard-reset")
def hard_reset(user: UserContext = Depends(_require_admin)):
    system_state.llm_max_tokens = 1024
    system_state.request_logs.clear()
    try:
        repository.clear_user_session(user)
    except Exception:
        pass
    return {
        "status": "reset_completed",
        "llm_max_tokens": system_state.llm_max_tokens,
    }

