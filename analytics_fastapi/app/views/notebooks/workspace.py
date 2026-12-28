"""Per-user, per-notebook isolated filesystem workspace helpers.

Resolves the exact directory managed by `core_django` (`NotebookWorkspaceFile`):
  <media_root>/notebook_workspaces/user_<user_id>/nb_<notebook_id>/

All helper functions enforce path-traversal protection so notebook code can
only read files inside the authenticated user's own workspace folder.
"""

from __future__ import annotations

import os
import re
from pathlib import Path

_DEFAULT_ROOT = (
    Path(__file__).resolve().parents[4] / "core_django" / "media" / "notebook_workspaces"
)


def _safe_segment(raw: str | int, prefix: str) -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9_-]", "_", str(raw or "default"))
    return f"{prefix}_{cleaned}"


def get_workspace_dir(user_id: str | int, notebook_id: str | int) -> Path:
    root = Path(os.environ.get("NOTEBOOK_WORKSPACES_ROOT", str(_DEFAULT_ROOT))).resolve()
    ws_dir = (
        root
        / _safe_segment(user_id, "user")
        / _safe_segment(notebook_id, "nb")
    ).resolve()
    # Defense-in-depth containment check
    if not str(ws_dir).startswith(str(root)):
        raise PermissionError("Caminho de workspace inválido.")
    ws_dir.mkdir(parents=True, exist_ok=True)
    return ws_dir


def resolve_workspace_file(user_id: str | int, notebook_id: str | int, filename: str) -> Path:
    ws_dir = get_workspace_dir(user_id, notebook_id)
    base = os.path.basename((filename or "").strip())
    if not base or base in {".", ".."}:
        raise ValueError("Nome de arquivo inválido.")
    target = (ws_dir / base).resolve()
    if not str(target).startswith(str(ws_dir) + os.sep):
        raise PermissionError("Acesso fora do workspace do notebook bloqueado.")
    return target


def list_workspace_files(user_id: str | int, notebook_id: str | int) -> list[str]:
    ws_dir = get_workspace_dir(user_id, notebook_id)
    return sorted(
        p.name for p in ws_dir.iterdir() if p.is_file() and not p.name.startswith(".")
    )

