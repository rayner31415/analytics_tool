"""Read-only, RBAC-enforced DuckDB query guard shared by Python and R notebooks.

Enforces:
- Strictly SELECT / WITH queries only (even for admins inside notebooks).
- Blocks DDL/DML, multi-statements, file-system scans, PRAGMA, ATTACH, COPY.
- Enforces hierarchical table RBAC (`user.allowed_tables` via repository).
- Records audit events (normal queries, unauthorized access, malicious SQL)
  so the router forwards them directly to Django's `AuditLog`.
"""

from __future__ import annotations

import re
from typing import Any

from auth import UserContext
from data_lake.factory import repository

_FORBIDDEN_SQL_RE = re.compile(
    r"\b("
    r"INSERT|UPDATE|DELETE|DROP|CREATE|ALTER|TRUNCATE|REPLACE|MERGE|"
    r"ATTACH|DETACH|INSTALL|LOAD|COPY|PRAGMA|EXPORT|IMPORT|CALL|SET|"
    r"CHECKPOINT|VACUUM|read_csv|read_csv_auto|read_parquet|read_json|"
    r"read_json_auto|read_text|read_blob|sqlite_scan|postgres_scan|"
    r"mysql_scan|httpfs|glob"
    r")\b",
    re.IGNORECASE,
)


class NotebookQuerySecurityError(PermissionError):
    """Raised when a notebook attempts a forbidden or unauthorized DuckDB query."""

    def __init__(self, message: str, event_type: str = "malicious_sql"):
        super().__init__(message)
        self.event_type = event_type


def list_authorized_tables(user: UserContext) -> list[str]:
    """Returns only the DuckDB table names the user is authorized to query."""
    raw = repository.list_tables(user)
    return [
        str(item["table"]) if isinstance(item, dict) and "table" in item else str(item)
        for item in raw
    ]


def validate_notebook_sql(sql: str, user: UserContext) -> str:
    """Validates a notebook SQL query for read-only safety and RBAC access."""
    cleaned = (sql or "").strip().rstrip(";").strip()
    if not cleaned:
        raise NotebookQuerySecurityError(
            "A consulta SQL não pode estar vazia.",
            event_type="sql_error",
        )
    if ";" in cleaned:
        raise NotebookQuerySecurityError(
            "Múltiplas instruções SQL não são permitidas em notebooks.",
            event_type="malicious_sql",
        )
    if not re.match(r"^(SELECT|WITH)\b", cleaned, re.IGNORECASE):
        raise NotebookQuerySecurityError(
            "Apenas consultas de leitura (SELECT/WITH) são permitidas em notebooks.",
            event_type="malicious_sql",
        )
    m = _FORBIDDEN_SQL_RE.search(cleaned)
    if m:
        raise NotebookQuerySecurityError(
            f"Instrução ou função SQL bloqueada em notebooks: '{m.group(1)}'.",
            event_type="malicious_sql",
        )

    # Enforce user/agency/client table permissions
    try:
        repository._assert_sql_tables_allowed(cleaned, user)
    except PermissionError as exc:
        raise NotebookQuerySecurityError(
            str(exc),
            event_type="unauthorized_access",
        ) from exc

    return cleaned


def execute_notebook_duckdb_query(
    sql: str,
    user: UserContext,
    audit_sink: list[dict[str, Any]] | None = None,
    kernel: str = "python",
    notebook_id: str = "default",
    max_rows: int = 50_000,
    params: list[Any] | None = None,
) -> dict[str, Any]:
    """Validates and executes a read-only RBAC-checked DuckDB query."""
    def _record(event_type: str, details: str, status_code: int) -> None:
        if audit_sink is not None:
            audit_sink.append(
                {
                    "event_type": event_type,
                    "details": f"[{kernel.upper()} | nb={notebook_id}] {details}"[:600],
                    "status_code": status_code,
                    "path": "/api/notebooks/duckdb",
                }
            )

    try:
        cleaned = validate_notebook_sql(sql, user)
    except NotebookQuerySecurityError as exc:
        _record(
            exc.event_type,
            f"{exc} | SQL: {(sql or '')[:260]}",
            403,
        )
        raise

    try:
        if params:
            cursor = repository.conn.execute(cleaned, params)
        else:
            cursor = repository.conn.execute(cleaned)
        columns = [desc[0] for desc in cursor.description] if cursor.description else []
        raw_rows = cursor.fetchmany(max_rows)
    except Exception as exc:
        _record("sql_error", f"{exc} | SQL: {cleaned[:260]}", 400)
        raise

    # Row-level isolation for non-global users (same policy as repository.execute_query)
    if not user.is_global:
        allowed = set(user.allowed_client_ids)
        if user.agency_id is None or not allowed:
            raw_rows = []
        else:
            agency_idx = columns.index("agency_id") if "agency_id" in columns else None
            client_idx = columns.index("client_id") if "client_id" in columns else None
            if agency_idx is not None or client_idx is not None:
                raw_rows = [
                    row
                    for row in raw_rows
                    if (agency_idx is None or row[agency_idx] == user.agency_id)
                    and (client_idx is None or row[client_idx] in allowed)
                ]

    rows = [
        {
            col: (val.isoformat() if hasattr(val, "isoformat") else val)
            for col, val in zip(columns, row)
        }
        for row in raw_rows
    ]
    _record(
        "sql_query",
        f"OK ({len(rows)} linhas) | SQL: {cleaned[:260]}",
        200,
    )
    return {"columns": columns, "rows": rows}

