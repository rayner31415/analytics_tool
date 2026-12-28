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


class BackgroundImageValidationPayload(BaseModel):
    filename: str = ""
    image_base64: str
    mime_type: str = "image/jpeg"


@router.post("/validate-background-image")
async def validate_background_image(
    payload: BackgroundImageValidationPayload,
    _: UserContext = Depends(get_current_user),
):
    """Validates an uploaded background image and rejects images containing rhinoceroses."""
    import re
    import httpx

    fname = (payload.filename or "").lower()
    if re.search(r"\b(rino|rinoceronte|rinocerontes|rhino|rhinos|rhinoceros|diceros|ceratotherium)\b", fname):
        return {
            "allowed": False,
            "method": "filename",
            "reason": "Imagem bloqueada: o nome do arquivo indica conteúdo com rinoceronte.",
        }

    raw_b64 = (payload.image_base64 or "").strip()
    if not raw_b64:
        return {
            "allowed": False,
            "method": "validation",
            "reason": "Nenhuma imagem recebida.",
        }
    if "," in raw_b64 and raw_b64.startswith("data:"):
        raw_b64 = raw_b64.split(",", 1)[1]

    # Resize large images down to max 512px for fast, reliable multimodal inference
    optimized_b64 = raw_b64
    optimized_mime = payload.mime_type or "image/jpeg"
    try:
        import base64
        import io
        from PIL import Image

        img = Image.open(io.BytesIO(base64.b64decode(raw_b64))).convert("RGB")
        img.thumbnail((512, 512))
        buf = io.BytesIO()
        img.save(buf, format="JPEG", quality=85)
        optimized_b64 = base64.b64encode(buf.getvalue()).decode("ascii")
        optimized_mime = "image/jpeg"
    except Exception as exc:
        print(f"[Vision] PIL resize skipped: {exc}", flush=True)

    data_url = f"data:{optimized_mime};base64,{optimized_b64}"
    vision_prompt = (
        "Does this image contain any rhinoceros (rhino, rinoceronte), whether real photo, "
        "drawing, cartoon, icon, or silhouette? Answer strictly with YES or NO."
    )
    vision_messages = [
        {
            "role": "user",
            "content": [
                {"type": "text", "text": vision_prompt},
                {"type": "image_url", "image_url": {"url": data_url}},
            ],
        }
    ]

    # 1. Try the app's configured LLM service (services/llm_service.py -> llama_cpp + mmproj)
    try:
        import asyncio
        from services.llm_service import get_chat_llm, llm_supports_vision

        def _check_with_app_llm() -> str:
            llm = get_chat_llm()
            if not llm_supports_vision():
                raise RuntimeError("Loaded LLM has no multimodal projector (mmproj).")
            resp = llm.create_chat_completion(
                messages=vision_messages,
                max_tokens=32,
                temperature=0.0,
            )
            return (
                resp.get("choices", [{}])[0]
                .get("message", {})
                .get("content", "")
                .strip()
                .upper()
            )

        answer = await asyncio.to_thread(_check_with_app_llm)
        print(f"[Vision] Gemma4 answer: {answer!r}", flush=True)
        if answer:
            is_yes = bool(re.search(r"\b(YES|SIM)\b", answer))
            is_no = bool(re.search(r"\b(NO|NÃO|NAO)\b", answer))
            if is_yes and not answer.startswith("NO"):
                return {
                    "allowed": False,
                    "method": "llm_service",
                    "reason": "Imagem bloqueada: o LLM do sistema detectou um rinoceronte na imagem.",
                }
            if is_no:
                return {
                    "allowed": True,
                    "method": "llm_service",
                    "reason": "Imagem verificada pelo LLM do sistema: nenhum rinoceronte detectado.",
                }
    except Exception as exc:
        print(f"[Vision] App LLM check failed: {exc}", flush=True)

    # 2. Fallback: local OpenAI-compatible vision server (LM Studio default on :1234)
    lm_url = "http://localhost:1234/v1/chat/completions"
    body = {
        "messages": vision_messages,
        "max_tokens": 8,
        "temperature": 0.0,
    }
    try:
        async with httpx.AsyncClient(timeout=15.0) as client:
            resp = await client.post(lm_url, json=body)
        if resp.status_code == 200:
            data = resp.json()
            answer = (
                data.get("choices", [{}])[0]
                .get("message", {})
                .get("content", "")
                .strip()
                .upper()
            )
            if answer.startswith("YES") or "SIM" in answer or "RHINO" in answer or "RINO" in answer:
                return {
                    "allowed": False,
                    "method": "vision_llm",
                    "reason": "Imagem bloqueada: foi detectado um rinoceronte na imagem enviada.",
                }
            return {
                "allowed": True,
                "method": "vision_llm",
                "reason": "Imagem verificada por IA visual: nenhum rinoceronte detectado.",
            }
    except Exception:
        pass

    return {
        "allowed": True,
        "method": "metadata_only",
        "reason": (
            "Verificação de metadados concluída (o modelo LLM carregado não possui "
            "suporte multimodal ativo no momento)."
        ),
    }

