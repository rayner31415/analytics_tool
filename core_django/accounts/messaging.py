"""Modular DRF exception handler & user-friendly error formatting.

Normalizes API error responses into:
    {
        "code": "...",
        "severity": "error" | "warning",
        "message": "Mensagem clara para o usuário",
        "detail": "Mensagem clara para o usuário",
        "fields": { ... }  # optional field-level validation messages
    }

Prevents leaking raw stack traces, SQL internals, or server paths to the frontend.
"""

from __future__ import annotations

import logging
import re

from django.db import IntegrityError
from rest_framework import status
from rest_framework.response import Response
from rest_framework.views import exception_handler

logger = logging.getLogger(__name__)

_PATH_RE = re.compile(r"(?:/var/home/|/home/|/root/|/app/|/usr/|/tmp/|[A-Za-z]:[\\/])\S+")


def _scrub(text: str) -> str:
    return _PATH_RE.sub("<server>", str(text or "")).strip()


def _flatten_errors(data) -> tuple[str, dict[str, str]]:
    fields: dict[str, str] = {}
    messages: list[str] = []

    if isinstance(data, dict):
        for key, val in data.items():
            if isinstance(val, list):
                msg = "; ".join(_scrub(x) for x in val)
            else:
                msg = _scrub(val)
            if key in ("detail", "non_field_errors", "message"):
                messages.append(msg)
            else:
                fields[str(key)] = msg
                messages.append(f"{key}: {msg}")
    elif isinstance(data, list):
        messages.extend(_scrub(x) for x in data)
    else:
        messages.append(_scrub(data))

    combined = " | ".join(m for m in messages if m)
    return combined, fields


def custom_exception_handler(exc, context):
    response = exception_handler(exc, context)

    if response is None:
        if isinstance(exc, IntegrityError):
            logger.warning("IntegrityError in %s: %s", context.get("view"), exc)
            msg = "Registro duplicado ou conflito de dados. Verifique os campos informados."
            return Response(
                {
                    "code": "conflict",
                    "severity": "warning",
                    "message": msg,
                    "detail": msg,
                },
                status=status.HTTP_409_CONFLICT,
            )
        logger.exception("Unhandled DRF exception in %s", context.get("view"))
        msg = "Ocorreu um erro interno ao processar sua solicitação. Tente novamente."
        return Response(
            {
                "code": "internal_error",
                "severity": "error",
                "message": msg,
                "detail": msg,
            },
            status=status.HTTP_500_INTERNAL_SERVER_ERROR,
        )

    code_map = {
        400: ("validation_error", "warning", "Verifique os dados informados."),
        401: ("unauthorized", "error", "Sessão expirada ou credenciais inválidas."),
        403: ("forbidden", "warning", "Você não tem permissão para executar esta ação."),
        404: ("not_found", "warning", "O registro solicitado não foi encontrado."),
        405: ("method_not_allowed", "warning", "Operação não permitida."),
        429: ("throttled", "warning", "Muitas requisições em sequência. Aguarde um instante."),
    }
    err_code, severity, fallback = code_map.get(
        response.status_code,
        ("api_error", "error", "Não foi possível concluir a operação."),
    )
    combined, fields = _flatten_errors(response.data)
    message = combined or fallback

    payload = {
        "code": err_code,
        "severity": severity,
        "message": message,
        "detail": message,
    }
    if fields:
        payload["fields"] = fields

    response.data = payload
    return response

