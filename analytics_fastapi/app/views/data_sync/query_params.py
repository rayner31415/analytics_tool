"""Typed query parameter and dynamic date-macro helpers for ETL connectors.

Supports:
1. BigQuery typed `ScalarQueryParameter` and `ArrayQueryParameter` via
   `QueryJobConfig` (ideal for TVFs such as
   ``SELECT * FROM `project.dataset.my_tvf`(@data_inicio, @data_fim, @ufs)``).
   Supported scalar types: ``STRING``, ``INT64``, ``FLOAT64``, ``BOOL``,
   ``DATE``, ``DATETIME``, ``TIMESTAMP``.
   Supported array types: ``ARRAY<STRING>``, ``ARRAY<INT64>``, ``ARRAY<FLOAT64>``,
   ``ARRAY<BOOL>``, ``ARRAY<DATE>``, ``ARRAY<DATETIME>``, ``ARRAY<TIMESTAMP>``.
   Array values accept either a JSON list (``["SP", "RJ"]``) or comma-separated
   items (``SP, RJ``), with date macros resolved per element.
2. Dynamic date/time macros in parameter values and SQL text:
   - ``{{today}}`` -> ``YYYY-MM-DD`` (UTC)
   - ``{{yesterday}}`` -> ``YYYY-MM-DD`` (UTC)
   - ``{{days_ago:N}}`` -> ``YYYY-MM-DD`` (UTC)
   - ``{{days_ahead:N}}`` -> ``YYYY-MM-DD`` (UTC)
   - ``{{month_start}}`` -> first day of current month (``YYYY-MM-DD``)
   - ``{{year_start}}`` -> ``YYYY-01-01``
   - ``{{now}}`` -> ISO-8601 UTC timestamp (``YYYY-MM-DDTHH:MM:SSZ``)
"""

from __future__ import annotations

import json
import re
from datetime import datetime, timedelta, timezone
from typing import Any

SUPPORTED_BQ_SCALAR_TYPES = {
    "STRING",
    "INT64",
    "FLOAT64",
    "BOOL",
    "DATE",
    "DATETIME",
    "TIMESTAMP",
}

SUPPORTED_BQ_PARAM_TYPES = SUPPORTED_BQ_SCALAR_TYPES | {
    f"ARRAY<{t}>" for t in SUPPORTED_BQ_SCALAR_TYPES
}

_PARAM_NAME_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
_ARRAY_TYPE_RE = re.compile(r"^ARRAY<\s*([A-Z0-9_]+)\s*>$", re.IGNORECASE)
_MACRO_RE = re.compile(
    r"\{\{\s*(today|yesterday|now|month_start|year_start|days_ago:\d+|days_ahead:\d+)\s*\}\}",
    re.IGNORECASE,
)


def _eval_macro(token: str, now: datetime) -> str:
    t = token.strip().lower()
    if t == "today":
        return now.strftime("%Y-%m-%d")
    if t == "yesterday":
        return (now - timedelta(days=1)).strftime("%Y-%m-%d")
    if t == "now":
        return now.strftime("%Y-%m-%dT%H:%M:%SZ")
    if t == "month_start":
        return now.strftime("%Y-%m-01")
    if t == "year_start":
        return now.strftime("%Y-01-01")
    if t.startswith("days_ago:"):
        days = int(t.split(":", 1)[1])
        return (now - timedelta(days=days)).strftime("%Y-%m-%d")
    if t.startswith("days_ahead:"):
        days = int(t.split(":", 1)[1])
        return (now + timedelta(days=days)).strftime("%Y-%m-%d")
    return f"{{{{{token}}}}}"


def resolve_macros(text: str, now: datetime | None = None) -> str:
    """Replaces ``{{...}}`` date/time macros inside a string or SQL query."""
    if not text or "{{" not in text:
        return text
    ref = now or datetime.now(timezone.utc)
    return _MACRO_RE.sub(lambda m: _eval_macro(m.group(1), ref), text)


def cast_param_value(raw_value: Any, param_type: str) -> Any:
    """Converts a resolved scalar value to the Python type expected by BigQuery."""
    if raw_value is None:
        return None
    ptype = param_type.upper()
    s = str(raw_value).strip()
    if ptype == "INT64":
        return int(s)
    if ptype == "FLOAT64":
        return float(s.replace(",", "."))
    if ptype == "BOOL":
        return s.lower() in {"1", "true", "sim", "yes", "t", "y"}
    # STRING, DATE, DATETIME, TIMESTAMP are accepted as ISO strings by BigQuery.
    return s


def _parse_array_items(raw_value: Any, element_type: str, now: datetime) -> list[Any]:
    """Parses a JSON array, Python list, or comma-separated string into typed items."""
    if raw_value is None:
        return []
    if isinstance(raw_value, list):
        items = raw_value
    else:
        s = str(raw_value).strip()
        if not s:
            return []
        if s.startswith("[") and s.endswith("]"):
            parsed = json.loads(s)
            if not isinstance(parsed, list):
                raise ValueError("Valor de parâmetro ARRAY inválido: esperado uma lista JSON.")
            items = parsed
        else:
            items = [part.strip() for part in s.split(",") if part.strip()]

    result: list[Any] = []
    for item in items:
        if item is None:
            result.append(None)
        else:
            macro_val = resolve_macros(str(item), now)
            result.append(cast_param_value(macro_val, element_type))
    return result


def extract_query_params(
    connection_config: dict[str, Any] | None,
    now: datetime | None = None,
) -> list[dict[str, Any]]:
    """Extracts, validates, resolves macros, and casts ``connection_config['query_params']``."""
    raw_list = (connection_config or {}).get("query_params")
    if not isinstance(raw_list, list):
        return []

    ref = now or datetime.now(timezone.utc)
    resolved: list[dict[str, Any]] = []
    seen_names: set[str] = set()

    for item in raw_list:
        if not isinstance(item, dict):
            continue
        name = str(item.get("name") or "").strip().lstrip("@")
        if not name or not _PARAM_NAME_RE.match(name):
            raise ValueError(
                f"Nome de parâmetro SQL inválido: '{name}'. Use apenas letras, números e _."
            )
        if name in seen_names:
            raise ValueError(f"Parâmetro SQL duplicado: '@{name}'.")
        seen_names.add(name)

        ptype = str(item.get("type") or "STRING").strip().upper()
        array_match = _ARRAY_TYPE_RE.match(ptype)
        if array_match:
            elem_type = array_match.group(1).upper()
            if elem_type not in SUPPORTED_BQ_SCALAR_TYPES:
                raise ValueError(
                    f"Tipo de elemento não suportado para '@{name}': '{ptype}'."
                )
            typed_values = _parse_array_items(item.get("value", ""), elem_type, ref)
            resolved.append(
                {
                    "name": name,
                    "type": f"ARRAY<{elem_type}>",
                    "element_type": elem_type,
                    "value": typed_values,
                }
            )
            continue

        if ptype not in SUPPORTED_BQ_SCALAR_TYPES:
            raise ValueError(
                f"Tipo de parâmetro não suportado para '@{name}': '{ptype}'."
            )

        raw_val = item.get("value", "")
        macro_val = resolve_macros(str(raw_val), ref) if raw_val is not None else None
        typed_val = cast_param_value(macro_val, ptype)
        resolved.append({"name": name, "type": ptype, "value": typed_val})

    return resolved


def build_bigquery_job_config(
    params: list[dict[str, Any]],
    bigquery_module: Any,
) -> Any | None:
    """Builds a ``bigquery.QueryJobConfig`` from resolved parameters, or None if empty."""
    if not params:
        return None
    bq_params = []
    for p in params:
        elem_type = p.get("element_type")
        if elem_type:
            bq_params.append(
                bigquery_module.ArrayQueryParameter(p["name"], elem_type, p["value"])
            )
        else:
            bq_params.append(
                bigquery_module.ScalarQueryParameter(p["name"], p["type"], p["value"])
            )
    return bigquery_module.QueryJobConfig(query_parameters=bq_params)
