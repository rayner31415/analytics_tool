"""Modular messaging & error-sanitization utilities for `analytics_fastapi`.

Goals:
1. Convert low-level backend exceptions into clear, user-friendly messages.
2. Prevent leaking internal server filesystem paths, usernames, venv/site-packages
   layouts, or stack traces to the frontend (especially in Python & R notebooks).
"""

from __future__ import annotations

import re
from typing import Any

# Ordered from most-specific to most-general so replacements stay readable.
_PATH_RULES: list[tuple[re.Pattern[str], str]] = [
    # Notebook workspace directories (Linux & Windows)
    (
        re.compile(
            r"(?:[A-Za-z]:)?[\\/][^\s'\":,)]*notebook_workspaces[\\/][^\s'\":,)]*[\\/]([^\s'\"\\/:,)]+)",
            re.IGNORECASE,
        ),
        r"<workspace>/\1",
    ),
    (
        re.compile(
            r"(?:[A-Za-z]:)?[\\/][^\s'\":,)]*notebook_workspaces[\\/][^\s'\":,)]*",
            re.IGNORECASE,
        ),
        "<workspace>",
    ),
    # Temporary R/Python session directories
    (
        re.compile(
            r"(?:[A-Za-z]:)?[\\/][^\s'\":,)]*nb_r_session_[^\s'\":,)]*[\\/]([^\s'\"\\/:,)]+)",
            re.IGNORECASE,
        ),
        r"<session>/\1",
    ),
    (
        re.compile(
            r"(?:[A-Za-z]:)?[\\/][^\s'\":,)]*nb_r_session_[^\s'\":,)]*",
            re.IGNORECASE,
        ),
        "<session>",
    ),
    # Python site-packages / stdlib frames
    (
        re.compile(
            r"(?:[A-Za-z]:)?[\\/][^\s'\":,)]*site-packages[\\/]+([^\s'\":,)]+)",
            re.IGNORECASE,
        ),
        r"<lib>/\1",
    ),
    (
        re.compile(
            r"(?:[A-Za-z]:)?[\\/][^\s'\":,)]*\.venv[\\/]+([^\s'\":,)]+)",
            re.IGNORECASE,
        ),
        r"<env>/\1",
    ),
    # App / home / system absolute paths (Linux)
    (
        re.compile(r"/var/home/[^/\s'\":,)]+[^\s'\":,)]*"),
        "<server>",
    ),
    (
        re.compile(r"/home/[^/\s'\":,)]+[^\s'\":,)]*"),
        "<server>",
    ),
    (
        re.compile(r"/root/[^\s'\":,)]*"),
        "<server>",
    ),
    (
        re.compile(r"/app/app/views/notebooks/([^\s'\":,)]+)"),
        r"<kernel>/\1",
    ),
    (
        re.compile(r"/app/[^\s'\":,)]+"),
        "<server>",
    ),
    (
        re.compile(r"/usr/(?:local/)?lib(?:64)?/[^\s'\":,)]+"),
        "<stdlib>",
    ),
    (
        re.compile(r"/tmp/[^\s'\":,)]+"),
        "<tmp>",
    ),
    # Absolute Windows paths (e.g. C:\Users\foo\bar or C:/Program Files/...)
    (
        re.compile(r"[A-Za-z]:[\\/][^\s'\":,)]+"),
        "<server>",
    ),
]

# Internal kernel runner frame markers to hide from notebook tracebacks when user frames exist.
_INTERNAL_FRAME_RE = re.compile(
    r"(?:kernel_manager\.py|r_duckdb_bridge\.py|magics\.py|widgets_shim\.py|"
    r"site-packages|lib64/python|\.venv|runner\.R|exec\(compiled_body|"
    r"eval\(compiled_expr)",
    re.IGNORECASE,
)


def sanitize_paths(text: str) -> str:
    """Replaces server filesystem paths in `text` with safe placeholders."""
    if not text:
        return text
    out = str(text)
    for pattern, replacement in _PATH_RULES:
        out = pattern.sub(replacement, out)
    return out


def sanitize_traceback_text(tb: str) -> str:
    """Redacts server paths and drops noisy internal kernel frames from a traceback."""
    if not tb:
        return ""
    raw_lines = tb.splitlines()
    # Keep header/exception/user `<notebook>` frames while omitting internal harness lines
    sanitized_lines: list[str] = []
    skip_indented_source = False
    for line in raw_lines:
        stripped = line.strip()
        if stripped.startswith('File "') and _INTERNAL_FRAME_RE.search(stripped):
            skip_indented_source = True
            continue
        if skip_indented_source:
            if line.startswith("    ") and not stripped.startswith('File "'):
                continue
            skip_indented_source = False
        sanitized_lines.append(sanitize_paths(line))
    return "\n".join(sanitized_lines).strip()


def sanitize_notebook_error(ename: str, evalue: str, tb_lines: list[str]) -> tuple[str, str, list[str]]:
    """Sanitizes a notebook error payload (Python or R) so host paths never leak."""
    safe_ename = sanitize_paths(str(ename or "Error"))
    safe_evalue = sanitize_paths(str(evalue or ""))
    joined = "\n".join(str(x) for x in (tb_lines or []))
    safe_tb_text = sanitize_traceback_text(joined)
    safe_tb = safe_tb_text.splitlines() if safe_tb_text else []
    return safe_ename, safe_evalue, safe_tb


def friendly_api_error(
    exc: Exception | str,
    *,
    status_code: int = 400,
    context: str = "",
) -> dict[str, Any]:
    """Returns a standardized, sanitized error envelope for HTTP responses."""
    raw = str(exc or "").strip()
    low = raw.lower()
    safe_raw = sanitize_paths(raw)

    if status_code == 401 or "token" in low and "inválido" in low:
        return {
            "code": "unauthorized",
            "severity": "error",
            "message": "Sessão expirada ou inválida. Faça login novamente.",
            "detail": "Sessão expirada ou inválida. Faça login novamente.",
        }
    if status_code == 403 or "permissão" in low or "permission" in low:
        return {
            "code": "forbidden",
            "severity": "warning",
            "message": "Você não tem permissão para realizar esta ação.",
            "detail": "Você não tem permissão para realizar esta ação.",
        }
    if status_code == 404 or "not found" in low or "não encontrad" in low:
        return {
            "code": "not_found",
            "severity": "warning",
            "message": context or "O recurso solicitado não foi encontrado.",
            "detail": context or "O recurso solicitado não foi encontrado.",
        }
    if "catalog error" in low or "does not exist" in low:
        return {
            "code": "table_not_found",
            "severity": "warning",
            "message": "Tabela ou coluna não encontrada na base de dados.",
            "detail": safe_raw[:240],
        }
    if "binder error" in low or "parser error" in low or "syntax error" in low:
        return {
            "code": "query_syntax",
            "severity": "warning",
            "message": "Há um erro de sintaxe ou referência inválida na consulta.",
            "detail": safe_raw[:240],
        }
    if "timeout" in low or "timed out" in low:
        return {
            "code": "timeout",
            "severity": "warning",
            "message": "A operação demorou mais que o esperado e foi cancelada. Tente novamente.",
            "detail": "A operação demorou mais que o esperado e foi cancelada.",
        }
    if status_code >= 500:
        msg = context or "Ocorreu um erro interno ao processar sua solicitação."
        return {
            "code": "internal_error",
            "severity": "error",
            "message": msg,
            "detail": msg,
        }

    msg = safe_raw[:320] if safe_raw else (context or "Não foi possível concluir a operação.")
    return {
        "code": "bad_request",
        "severity": "error",
        "message": msg,
        "detail": msg,
    }

