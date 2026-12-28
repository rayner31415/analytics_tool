"""Ephemeral loopback HTTP bridge giving R notebook cells safe, read-only,
RBAC-enforced access to DuckDB (`list_tables()` and `query_duckdb(sql)`).

Why loopback IPC instead of opening `analytics.duckdb` directly from R?
1. DuckDB uses a single-process file lock held by FastAPI.
2. R never touches the database file or sees any JWT/credentials.
3. Every query runs through `duckdb_guard.execute_notebook_duckdb_query`
   with strict read-only validation, RBAC table enforcement, and AuditLog capture.
"""

from __future__ import annotations

import csv
import http.server
import io
import json
import secrets
import threading
import urllib.parse
from typing import Any

from auth import UserContext
from views.notebooks.duckdb_guard import (
    NotebookQuerySecurityError,
    execute_notebook_duckdb_query,
    list_authorized_tables,
)


class NotebookDuckDBBridge:
    """Context manager running a single-execution loopback server on 127.0.0.1:0."""

    def __init__(
        self,
        user: UserContext,
        notebook_id: str,
        audit_sink: list[dict[str, Any]],
    ):
        self.user = user
        self.notebook_id = notebook_id
        self.audit_sink = audit_sink
        self.token = secrets.token_urlsafe(24)
        self._server: http.server.ThreadingHTTPServer | None = None
        self._thread: threading.Thread | None = None
        self.port: int = 0

    def __enter__(self) -> "NotebookDuckDBBridge":
        bridge = self

        class _Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, format: str, *args: Any) -> None:
                # Silence access logs so notebook stderr stays clean
                return

            def _send(self, code: int, body: bytes, content_type: str = "text/plain; charset=utf-8") -> None:
                self.send_response(code)
                self.send_header("Content-Type", content_type)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_GET(self) -> None:
                parsed = urllib.parse.urlparse(self.path)
                expected_prefix = f"/{bridge.token}/"
                if not parsed.path.startswith(expected_prefix):
                    self._send(403, b"Forbidden")
                    return

                action = parsed.path[len(expected_prefix):]
                if action == "tables":
                    try:
                        tables = list_authorized_tables(bridge.user)
                        self._send(200, ("\n".join(tables)).encode("utf-8"))
                    except Exception as exc:
                        self._send(500, str(exc).encode("utf-8"))
                    return

                if action == "query":
                    params = urllib.parse.parse_qs(parsed.query)
                    sql = params.get("sql", [""])[0]
                    raw_bound = params.get("params", [""])[0]
                    bound_params: list[Any] | None = None
                    if raw_bound:
                        try:
                            decoded = json.loads(raw_bound)
                            if isinstance(decoded, dict):
                                from views.notebooks.sql_magic import bind_sql_params

                                sql, bound_params = bind_sql_params(sql, decoded)
                            elif isinstance(decoded, list):
                                bound_params = decoded
                        except Exception as exc:
                            self._send(400, f"Parâmetros SQL inválidos: {exc}".encode("utf-8"))
                            return
                    try:
                        res = execute_notebook_duckdb_query(
                            sql=sql,
                            user=bridge.user,
                            audit_sink=bridge.audit_sink,
                            kernel="r",
                            notebook_id=bridge.notebook_id,
                            params=bound_params,
                        )
                    except NotebookQuerySecurityError as exc:
                        self._send(403, str(exc).encode("utf-8"))
                        return
                    except Exception as exc:
                        self._send(400, str(exc).encode("utf-8"))
                        return

                    buf = io.StringIO()
                    cols = res["columns"]
                    writer = csv.writer(buf)
                    if cols:
                        writer.writerow(cols)
                        for row in res["rows"]:
                            writer.writerow([row.get(c, "") for c in cols])
                    self._send(200, buf.getvalue().encode("utf-8"), "text/csv; charset=utf-8")
                    return

                if action == "excel":
                    params = urllib.parse.parse_qs(parsed.query)
                    raw_file = params.get("file", [""])[0]
                    raw_sheet = params.get("sheet", [""])[0]
                    try:
                        from views.notebooks.workspace import resolve_workspace_file

                        file_path = resolve_workspace_file(
                            bridge.user.user_id,
                            bridge.notebook_id,
                            raw_file,
                        )
                        if not file_path.exists():
                            self._send(404, f"Arquivo não encontrado no workspace: {raw_file}".encode("utf-8"))
                            return
                        import pandas as pd

                        kwargs: dict[str, Any] = {}
                        if raw_sheet != "":
                            try:
                                kwargs["sheet_name"] = int(raw_sheet)
                            except ValueError:
                                kwargs["sheet_name"] = raw_sheet
                        df = pd.read_excel(file_path, **kwargs)
                        csv_bytes = df.to_csv(index=False).encode("utf-8")
                        self._send(200, csv_bytes, "text/csv; charset=utf-8")
                    except Exception as exc:
                        self._send(400, f"Erro ao ler Excel: {exc}".encode("utf-8"))
                    return

                self._send(404, b"Not found")

        self._server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _Handler)
        self.port = int(self._server.server_address[1])
        self._thread = threading.Thread(target=self._server.serve_forever, daemon=True)
        self._thread.start()
        return self

    def __exit__(self, exc_type: Any, exc: Any, tb: Any) -> None:
        if self._server is not None:
            try:
                self._server.shutdown()
                self._server.server_close()
            except Exception:
                pass
            self._server = None
        self._thread = None

    @property
    def base_url(self) -> str:
        return f"http://127.0.0.1:{self.port}/{self.token}"

