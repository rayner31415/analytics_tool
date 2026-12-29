import os
from pathlib import Path
import re
import time
import tempfile
from typing import Any

import duckdb

from auth import UserContext
from config import settings
from .base import AnalyticalRepository

_FORBIDDEN_SQL = re.compile(
    r"\b(DROP|DELETE|INSERT|UPDATE|ALTER|CREATE|TRUNCATE|ATTACH|DETACH|COPY|PRAGMA)\b",
    re.IGNORECASE,
)


class DuckDBRepository(AnalyticalRepository):
    """Isolated DuckDB analytical repository located in `data_lake/`."""

    def __init__(
        self,
        db_path: str = settings.duckdb_path,
        demo_data_dir: str = "data_lake/demo_data",
    ):
        os.makedirs(os.path.dirname(db_path) or ".", exist_ok=True)
        self.conn = duckdb.connect(db_path)
        self.conn.execute("SET preserve_insertion_order = false;")
        self.conn.execute("SET threads = 2;")
        os.makedirs("/tmp/duckdb_spill", exist_ok=True)
        self.conn.execute("SET memory_limit = '1GB';")
        self.conn.execute("SET memory_limit = '2GB';")
        self.conn.execute("SET temp_directory = '/tmp/duckdb_spill';")
        self.demo_data_dir = Path(demo_data_dir)
        self._user_temp_tables: dict[int, set[str]] = {}
        self.conn.execute(
            "CREATE TABLE IF NOT EXISTS _mv_metadata "
            "(table_name VARCHAR PRIMARY KEY, sql_definition VARCHAR)"
        )
        self._load_demo_data()

    def _existing_tables(self) -> set[str]:
        return {row[0] for row in self.conn.execute("SHOW TABLES").fetchall()}

    def _load_demo_data(self) -> None:
        existing = self._existing_tables()

        # 1. Load CSVs directly inside data_lake/demo_data/
        if self.demo_data_dir.exists():
            for csv_file in sorted(self.demo_data_dir.glob("*.csv")):
                table_name = re.sub(r"[^a-zA-Z0-9_]", "_", csv_file.stem).lower()
                if table_name not in existing:
                    self.conn.execute(
                        f"CREATE TABLE {table_name} AS SELECT * FROM read_csv_auto(?, ignore_errors=true)",
                        [str(csv_file)],
                    )
                    existing.add(table_name)

            # 2. Expose consolidated files as a lazy VIEW to avoid OOM on large CSV sets
            consolidados_dir = self.demo_data_dir / "consolidados"
            if consolidados_dir.exists() and "consolidados" not in existing:
                csv_glob = consolidados_dir / "*.csv"
                parquet_glob = consolidados_dir / "*.parquet"
                if any(consolidados_dir.glob("*.parquet")):
                    self.conn.execute(
                        f"CREATE VIEW consolidados AS SELECT * FROM read_parquet('{parquet_glob}')"
                    )
                elif any(consolidados_dir.glob("*.csv")):
                    self.conn.execute(
                        f"CREATE VIEW consolidados AS SELECT * FROM read_csv_auto('{csv_glob}', union_by_name=true, ignore_errors=true)"
                    )

    def is_table_allowed(self, table_name: str, user: UserContext | None) -> bool:
        """Checks hierarchical table access (Agency -> Client -> User)."""
        if user is None or user.role in {"admin", "manager_global"} or user.allowed_tables is None:
            return True
        user_temps = self._user_temp_tables.get(user.user_id, set())
        if table_name in user_temps:
            return True
        return table_name.lower() in user.allowed_tables

    def _assert_sql_tables_allowed(self, sql: str, user: UserContext) -> None:
        """Blocks SQL referencing any DuckDB table the user is not authorized to access."""
        if user.role in {"admin", "manager_global"} or user.allowed_tables is None:
            return
        existing_lower = {t.lower(): t for t in self._existing_tables() if t != "_mv_metadata"}
        cte_names = {
            m.group(1).lower()
            for m in re.finditer(
                r"(?:\bWITH\b|,)\s*([a-zA-Z_][a-zA-Z0-9_]*)\s+AS\s*\(",
                sql,
                re.IGNORECASE,
            )
        }
        referenced = {
            m.group(1).strip('"').lower()
            for m in re.finditer(
                r"\b(?:FROM|JOIN|DESCRIBE|TABLE)\s+(\"[^\"]+\"|[a-zA-Z_][a-zA-Z0-9_]*)",
                sql,
                re.IGNORECASE,
            )
        }
        for tbl_lower in referenced:
            if tbl_lower in cte_names:
                continue
            real_name = existing_lower.get(tbl_lower)
            if real_name and not self.is_table_allowed(real_name, user):
                raise PermissionError(
                    f"Acesso negado à tabela '{real_name}'. Você não possui permissão para consultar esta tabela."
                )

    def list_tables(self, user: UserContext | None = None) -> list[dict[str, Any]]:
        rows = self.conn.execute("SHOW TABLES").fetchall()
        user_temps = self._user_temp_tables.get(user.user_id, set()) if user else set()
        all_other_temps = {
            t
            for uid, tables in self._user_temp_tables.items()
            if user is None or uid != user.user_id
            for t in tables
        }

        view_names = {
            r[0]
            for r in self.conn.execute(
                "SELECT view_name FROM duckdb_views() WHERE internal = false"
            ).fetchall()
        }

        mv_defs = {
            r[0]: r[1]
            for r in self.conn.execute(
                "SELECT table_name, sql_definition FROM _mv_metadata"
            ).fetchall()
        }

        tables = []
        for (table_name,) in rows:
            if table_name == "_mv_metadata" or table_name in all_other_temps:
                continue
            if not self.is_table_allowed(table_name, user):
                continue
            cols = self.conn.execute(f"DESCRIBE {table_name}").fetchall()
            if table_name in view_names:
                kind = "view"
            elif table_name.startswith("mv_"):
                kind = "materialized_view"
            else:
                kind = "table"
            entry: dict[str, Any] = {
                "table": table_name,
                "temporary": table_name in user_temps,
                "kind": kind,
                "columns": [{"name": c[0], "type": c[1]} for c in cols],
            }
            if kind == "materialized_view" and user and user.role == "admin" and table_name in mv_defs:
                entry["sql_definition"] = mv_defs[table_name]
            tables.append(entry)
        return tables

    def _record_mv_metadata(self, cleaned: str) -> None:
        m_create = re.match(
            r"^CREATE(?:\s+OR\s+REPLACE)?\s+(?:TABLE|VIEW)\s+([a-zA-Z0-9_]+)\s+AS\b",
            cleaned,
            re.IGNORECASE,
        )
        if m_create and m_create.group(1).lower().startswith("mv_"):
            tname = m_create.group(1)
            self.conn.execute(
                "INSERT OR REPLACE INTO _mv_metadata (table_name, sql_definition) VALUES (?, ?)",
                [tname, cleaned],
            )
            return
        m_drop = re.match(
            r"^DROP\s+(?:TABLE|VIEW)\s+(?:IF\s+EXISTS\s+)?([a-zA-Z0-9_]+)",
            cleaned,
            re.IGNORECASE,
        )
        if m_drop and m_drop.group(1).lower().startswith("mv_"):
            self.conn.execute(
                "DELETE FROM _mv_metadata WHERE table_name = ?",
                [m_drop.group(1)],
            )

    def execute_query(self, sql: str, user: UserContext) -> dict[str, Any]:
        cleaned = sql.strip().rstrip(";")
        if not cleaned:
            raise ValueError("A consulta SQL não pode estar vazia.")
        if ";" in cleaned:
            raise ValueError("Múltiplas instruções SQL não são permitidas.")
        is_admin_ddl = user.role == "admin" and bool(
            re.match(
                r"^(CREATE(\s+OR\s+REPLACE)?|DROP)\s+(TABLE|VIEW)\b",
                cleaned,
                re.IGNORECASE,
            )
        )
        if not is_admin_ddl:
            if not re.match(r"^(SELECT|WITH)\b", cleaned, re.IGNORECASE):
                raise ValueError("Apenas consultas de leitura (SELECT/WITH) são permitidas.")
            if _FORBIDDEN_SQL.search(cleaned) or re.search(
                r"\b(read_csv|read_csv_auto|read_parquet|read_json|read_json_auto|sqlite_scan|postgres_scan|attach|detach|install|load|copy|pragma)\b",
                cleaned,
                re.IGNORECASE,
            ):
                raise ValueError("Apenas consultas de leitura (SELECT) são permitidas.")
        self._assert_sql_tables_allowed(cleaned, user)

        t0 = time.monotonic()
        cursor = self.conn.execute(cleaned)
        if is_admin_ddl:
            self._record_mv_metadata(cleaned)
        columns = [desc[0] for desc in cursor.description] if cursor.description else []
        raw_rows = cursor.fetchmany(100000)
        print(
            f"[DuckDB] Query executed in {time.monotonic() - t0:.3f}s ({len(raw_rows)} rows)",
            flush=True,
        )

        # Apply row-level isolation for non-global users
        if not user.is_global:
            allowed = set(user.allowed_client_ids)
            if user.agency_id is None or not allowed:
                return {"columns": columns, "rows": []}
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
        return {"columns": columns, "rows": rows}

    def stream_query(
        self,
        sql: str,
        user: UserContext,
        chunk_size: int = 5000,
    ):
        """Streams all query rows in NDJSON chunks without loading everything into RAM."""
        import json

        cleaned = sql.strip().rstrip(";")
        if not cleaned:
            raise ValueError("A consulta SQL não pode estar vazia.")
        if ";" in cleaned:
            raise ValueError("Múltiplas instruções SQL não são permitidas.")
        is_admin_ddl = user.role == "admin" and bool(
            re.match(
                r"^(CREATE(\s+OR\s+REPLACE)?|DROP)\s+(TABLE|VIEW)\b",
                cleaned,
                re.IGNORECASE,
            )
        )
        if not is_admin_ddl:
            if not re.match(r"^(SELECT|WITH)\b", cleaned, re.IGNORECASE):
                raise ValueError("Apenas consultas de leitura (SELECT/WITH) são permitidas.")
            if _FORBIDDEN_SQL.search(cleaned) or re.search(
                r"\b(read_csv|read_csv_auto|read_parquet|read_json|read_json_auto|sqlite_scan|postgres_scan|attach|detach|install|load|copy|pragma)\b",
                cleaned,
                re.IGNORECASE,
            ):
                raise ValueError("Apenas consultas de leitura (SELECT) são permitidas.")
        self._assert_sql_tables_allowed(cleaned, user)

        t0 = time.monotonic()
        cursor = self.conn.execute(cleaned)
        if is_admin_ddl:
            self._record_mv_metadata(cleaned)
        print(
            f"[DuckDB] Stream query executed in {time.monotonic() - t0:.3f}s",
            flush=True,
        )
        columns = [desc[0] for desc in cursor.description] if cursor.description else []
        allowed = set(user.allowed_client_ids)
        agency_idx = columns.index("agency_id") if "agency_id" in columns else None
        client_idx = columns.index("client_id") if "client_id" in columns else None

        while True:
            batch = cursor.fetchmany(chunk_size)
            if not batch:
                break
            if not user.is_global:
                if user.agency_id is None or not allowed:
                    break
                if agency_idx is not None or client_idx is not None:
                    batch = [
                        row
                        for row in batch
                        if (agency_idx is None or row[agency_idx] == user.agency_id)
                        and (client_idx is None or row[client_idx] in allowed)
                    ]
            for row in batch:
                obj = {
                    col: (val.isoformat() if hasattr(val, "isoformat") else val)
                    for col, val in zip(columns, row)
                }
                yield json.dumps(obj, ensure_ascii=False) + "\n"

    def execute_query_arrow(self, sql: str, user: UserContext) -> bytes:
        """Executes a read-only query and returns an Apache Arrow IPC stream."""
        import pyarrow as pa
        import pyarrow.compute as pc
        import pyarrow.ipc as ipc

        cleaned = sql.strip().rstrip(";")
        if not cleaned:
            raise ValueError("A consulta SQL não pode estar vazia.")
        if ";" in cleaned:
            raise ValueError("Múltiplas instruções SQL não são permitidas.")
        is_admin_ddl = user.role == "admin" and bool(
            re.match(
                r"^(CREATE(\s+OR\s+REPLACE)?|DROP)\s+(TABLE|VIEW)\b",
                cleaned,
                re.IGNORECASE,
            )
        )
        if not is_admin_ddl:
            if not re.match(r"^(SELECT|WITH)\b", cleaned, re.IGNORECASE):
                raise ValueError("Apenas consultas de leitura (SELECT/WITH) são permitidas.")
            if _FORBIDDEN_SQL.search(cleaned) or re.search(
                r"\b(read_csv|read_csv_auto|read_parquet|read_json|read_json_auto|sqlite_scan|postgres_scan|attach|detach|install|load|copy|pragma)\b",
                cleaned,
                re.IGNORECASE,
            ):
                raise ValueError("Apenas consultas de leitura (SELECT) são permitidas.")
        self._assert_sql_tables_allowed(cleaned, user)

        t0 = time.monotonic()
        cursor = self.conn.execute(cleaned)
        if is_admin_ddl:
            self._record_mv_metadata(cleaned)
        arrow_table = cursor.fetch_arrow_table()

        if not user.is_global:
            allowed = list(user.allowed_client_ids)
            if user.agency_id is None or not allowed:
                arrow_table = arrow_table.slice(0, 0)
            else:
                cols = set(arrow_table.column_names)
                if "agency_id" in cols:
                    arrow_table = arrow_table.filter(
                        pc.equal(arrow_table["agency_id"], user.agency_id)
                    )
                if "client_id" in cols:
                    arrow_table = arrow_table.filter(
                        pc.is_in(arrow_table["client_id"], value_set=pa.array(allowed))
                    )

        sink = pa.BufferOutputStream()
        with ipc.new_stream(sink, arrow_table.schema) as writer:
            writer.write_table(arrow_table)
        data = sink.getvalue().to_pybytes()
        print(
            f"[DuckDB-Arrow] Query + IPC in {time.monotonic() - t0:.3f}s "
            f"({arrow_table.num_rows} rows, {len(data)} bytes)",
            flush=True,
        )
        return data

    def load_user_csv(
        self,
        filename: str,
        content: bytes,
        user: UserContext,
        table_name: str | None = None,
    ) -> dict[str, Any]:
        raw_name = table_name or Path(filename).stem
        safe_name = re.sub(r"[^a-zA-Z0-9_]", "_", raw_name).lower().strip("_") or "upload"
        scoped_table = f"u{user.user_id}_{safe_name}"

        with tempfile.NamedTemporaryFile(suffix=".csv", delete=False) as tmp:
            tmp.write(content)
            tmp_path = tmp.name

        try:
            self.conn.execute(
                f"CREATE OR REPLACE TEMP TABLE {scoped_table} AS SELECT * FROM read_csv_auto(?, ignore_errors=true)",
                [tmp_path],
            )
            self._user_temp_tables.setdefault(user.user_id, set()).add(scoped_table)
            cols = self.conn.execute(f"DESCRIBE {scoped_table}").fetchall()
            count = self.conn.execute(f"SELECT COUNT(*) FROM {scoped_table}").fetchone()[0]
        finally:
            if os.path.exists(tmp_path):
                os.remove(tmp_path)

        return {
            "table": scoped_table,
            "temporary": True,
            "row_count": count,
            "columns": [{"name": c[0], "type": c[1]} for c in cols],
        }

    def clear_user_session(self, user: UserContext) -> None:
        tables = self._user_temp_tables.pop(user.user_id, set())
        for table_name in tables:
            self.conn.execute(f"DROP TABLE IF EXISTS {table_name}")

    def rename_user_csv(
        self,
        old_name: str,
        new_name: str,
        user: UserContext,
    ) -> dict[str, Any]:
        user_temps = self._user_temp_tables.get(user.user_id, set())
        if old_name not in user_temps:
            raise PermissionError("Apenas tabelas CSV temporárias do usuário podem ser renomeadas.")
        safe_new = re.sub(r"[^a-zA-Z0-9_]", "_", new_name).lower().strip("_")
        if not safe_new:
            raise ValueError("Nome de tabela inválido.")
        new_scoped = safe_new if safe_new.startswith(f"u{user.user_id}_") else f"u{user.user_id}_{safe_new}"
        self.conn.execute(f"ALTER TABLE {old_name} RENAME TO {new_scoped}")
        user_temps.discard(old_name)
        user_temps.add(new_scoped)
        return {"old_name": old_name, "new_name": new_scoped}

    def delete_user_csv(self, table_name: str, user: UserContext) -> None:
        user_temps = self._user_temp_tables.get(user.user_id, set())
        if table_name not in user_temps:
            raise PermissionError("Apenas tabelas CSV temporárias do usuário podem ser excluídas.")
        self.conn.execute(f"DROP TABLE IF EXISTS {table_name}")
        user_temps.discard(table_name)

    def persist_user_csv(self, table_name: str, user: UserContext) -> dict[str, Any]:
        user_temps = self._user_temp_tables.get(user.user_id, set())
        if table_name not in user_temps:
            raise PermissionError("Apenas tabelas CSV temporárias do usuário podem ser salvas permanentemente.")
        user_temps.discard(table_name)
        return {"table": table_name, "temporary": False}

