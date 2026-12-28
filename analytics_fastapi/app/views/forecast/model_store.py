"""Per-user JSON persistence store for trained LSTM forecast models.

Stores weights, preprocessing parameters (min/max, log/differencing flags),
table/column config, and validation metrics inside:
`analytics_fastapi/app/data_lake/lstm_models/<user_id>/<model_id>.json`.

Zero database migrations required and safe for both Linux and Windows deploys.
"""

from __future__ import annotations

import json
import os
import re
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

_BASE_DIR = Path(__file__).resolve().parents[2] / "data_lake" / "lstm_models"
_SAFE_ID_RE = re.compile(r"^[A-Za-z0-9_-]{4,64}$")


def _user_dir(user_id: str | int) -> Path:
    safe_uid = re.sub(r"[^A-Za-z0-9_-]", "_", str(user_id or "anon"))
    d = _BASE_DIR / safe_uid
    d.mkdir(parents=True, exist_ok=True)
    return d


def _model_path(user_id: str | int, model_id: str) -> Path:
    mid = (model_id or "").strip()
    if not _SAFE_ID_RE.match(mid):
        raise ValueError("ID de modelo inválido.")
    return _user_dir(user_id) / f"{mid}.json"


def save_model(
    user_id: str | int,
    *,
    name: str,
    table: str,
    date_col: str,
    target_col: str,
    agg: str,
    group_col: str | None,
    group_value: str | None,
    horizon: int,
    metrics: dict[str, Any],
    artifact: dict[str, Any],
    engine: str = "numpy_lstm",
) -> dict[str, Any]:
    model_id = f"lstm_{uuid.uuid4().hex[:12]}"
    created_at = datetime.now(timezone.utc).isoformat()
    record = {
        "id": model_id,
        "name": (name or f"Modelo {table}").strip()[:120],
        "table": table,
        "date_col": date_col,
        "target_col": target_col,
        "agg": agg,
        "group_col": group_col,
        "group_value": group_value,
        "horizon": int(horizon),
        "engine": engine,
        "metrics": metrics,
        "created_at": created_at,
        "artifact": artifact,
    }
    target = _model_path(user_id, model_id)
    tmp = target.with_suffix(".tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(record, f, ensure_ascii=False)
    os.replace(tmp, target)
    return _public_summary(record)


def _public_summary(record: dict[str, Any]) -> dict[str, Any]:
    return {
        k: v
        for k, v in record.items()
        if k != "artifact"
    }


def list_models(user_id: str | int) -> list[dict[str, Any]]:
    d = _user_dir(user_id)
    items: list[dict[str, Any]] = []
    for p in sorted(d.glob("*.json"), key=lambda x: x.stat().st_mtime, reverse=True):
        try:
            with open(p, encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, dict) and data.get("id"):
                items.append(_public_summary(data))
        except Exception:
            continue
    return items


def load_model(user_id: str | int, model_id: str) -> dict[str, Any]:
    p = _model_path(user_id, model_id)
    if not p.exists():
        raise FileNotFoundError("Modelo LSTM não encontrado.")
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def delete_model(user_id: str | int, model_id: str) -> bool:
    p = _model_path(user_id, model_id)
    if not p.exists():
        return False
    p.unlink()
    return True

