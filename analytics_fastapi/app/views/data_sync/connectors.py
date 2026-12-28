from datetime import datetime, timezone
import json
from pathlib import Path
import random
import re
from typing import Any

from data_lake.factory import repository

_IDENT_RE = re.compile(r"^[a-zA-Z_][a-zA-Z0-9_]*$")


def safe_table_name(name: str) -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9_]", "_", (name or "").strip()).lower().strip("_")
    if not cleaned or not _IDENT_RE.match(cleaned):
        raise ValueError(f"Nome de tabela destino inválido: {name}")
    return cleaned


class BaseExternalConnector:
    """Modular connector contract for external RDBMS / Data Warehouse ingestion."""

    source_type: str = "generic"

    def load_into_duckdb(
        self,
        *,
        target_table: str,
        source_query: str = "",
        connection_config: dict[str, Any] | None = None,
        auth_secret: str = "",
    ) -> dict[str, Any]:
        """Loads or refreshes `target_table` in DuckDB.

        For hypothetical/demo external databases (BigQuery, Oracle, SQL Server,
        PostgreSQL, MySQL), reloads from matching local demo CSV if present,
        refreshes the existing DuckDB table with updated sync timestamp, or
        creates a realistic synthetic dataset when the target table is new.
        """
        tbl = safe_table_name(target_table)
        now_iso = datetime.now(timezone.utc).isoformat()
        existing = repository._existing_tables()
        demo_csv = Path(repository.demo_data_dir) / f"{tbl}.csv"

        if demo_csv.exists():
            repository.conn.execute(
                f"CREATE OR REPLACE TABLE {tbl} AS "
                f"SELECT *, CAST(? AS VARCHAR) AS _synced_at "
                f"FROM read_csv_auto(?, ignore_errors=true)",
                [now_iso, str(demo_csv)],
            )
            mode = "demo_csv_reload"
        elif tbl in existing:
            cols = [
                r[0]
                for r in repository.conn.execute(f"DESCRIBE {tbl}").fetchall()
                if r[0] != "_synced_at"
            ]
            col_select = ", ".join(cols) if cols else "*"
            repository.conn.execute(
                f"CREATE OR REPLACE TABLE {tbl} AS "
                f"SELECT {col_select}, CAST(? AS VARCHAR) AS _synced_at FROM {tbl}",
                [now_iso],
            )
            mode = "incremental_refresh"
        else:
            # Generate realistic hypothetical rows for a brand-new external table
            rng = random.Random()
            rows = []
            categories = ["Varejo", "Tecnologia", "Alimentos", "Logística", "Saúde"]
            regions = ["Sudeste", "Sul", "Nordeste", "Centro-Oeste", "Norte"]
            for i in range(1, 121):
                year = 2024 + (i % 3)
                month = ((i - 1) % 12) + 1
                rows.append(
                    (
                        i,
                        self.source_type,
                        categories[i % len(categories)],
                        regions[i % len(regions)],
                        year,
                        month,
                        round(rng.uniform(50.0, 2500.0), 2),
                        rng.randint(1, 150),
                        now_iso,
                    )
                )
            repository.conn.execute(
                f"CREATE OR REPLACE TABLE {tbl} ("
                "id INTEGER, source_db VARCHAR, category VARCHAR, region VARCHAR, "
                "year INTEGER, month INTEGER, revenue DOUBLE, qty INTEGER, _synced_at VARCHAR)"
            )
            repository.conn.executemany(
                f"INSERT INTO {tbl} VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                rows,
            )
            mode = "synthetic_external_load"

        row_count = int(
            repository.conn.execute(f"SELECT COUNT(*) FROM {tbl}").fetchone()[0]
        )
        return {
            "target_table": tbl,
            "source_type": self.source_type,
            "mode": mode,
            "rows_loaded": row_count,
            "synced_at": now_iso,
        }


class BigQueryConnector(BaseExternalConnector):
    source_type = "bigquery"

    def load_into_duckdb(
        self,
        *,
        target_table: str,
        source_query: str = "",
        connection_config: dict[str, Any] | None = None,
        auth_secret: str = "",
    ) -> dict[str, Any]:
        """Executes a real BigQuery query using a Service Account JSON when
        `google-cloud-bigquery` and credentials are available; otherwise falls
        back cleanly to local/simulated refresh.
        """
        secret = (auth_secret or "").strip()
        query = (source_query or "").strip()
        if secret and query:
            try:
                sa_info = json.loads(secret)
                from google.cloud import bigquery  # type: ignore
                from google.oauth2 import service_account  # type: ignore

                tbl = safe_table_name(target_table)
                now_iso = datetime.now(timezone.utc).isoformat()
                creds = service_account.Credentials.from_service_account_info(
                    sa_info,
                    scopes=["https://www.googleapis.com/auth/bigquery.readonly"],
                )
                project_id = (
                    (connection_config or {}).get("host")
                    or sa_info.get("project_id")
                )
                from views.data_sync.query_params import (
                    build_bigquery_job_config,
                    extract_query_params,
                    resolve_macros,
                )

                resolved_query = resolve_macros(query)
                params = extract_query_params(connection_config)
                job_config = build_bigquery_job_config(params, bigquery)
                bq_client = bigquery.Client(credentials=creds, project=project_id)
                arrow_table = bq_client.query(
                    resolved_query, job_config=job_config
                ).to_arrow()
                repository.conn.register("_bq_ingest_arrow", arrow_table)
                try:
                    repository.conn.execute(
                        f"CREATE OR REPLACE TABLE {tbl} AS "
                        f"SELECT *, CAST(? AS VARCHAR) AS _synced_at FROM _bq_ingest_arrow",
                        [now_iso],
                    )
                finally:
                    repository.conn.unregister("_bq_ingest_arrow")

                row_count = int(
                    repository.conn.execute(f"SELECT COUNT(*) FROM {tbl}").fetchone()[0]
                )
                return {
                    "target_table": tbl,
                    "source_type": self.source_type,
                    "mode": "bigquery_service_account",
                    "rows_loaded": row_count,
                    "params_used": len(params),
                    "synced_at": now_iso,
                }
            except ImportError:
                # google-cloud-bigquery not installed: fall through to simulated load
                pass

        return super().load_into_duckdb(
            target_table=target_table,
            source_query=source_query,
            connection_config=connection_config,
            auth_secret=auth_secret,
        )


class _RdbmsConnector(BaseExternalConnector):
    """Base connector for relational databases authenticated with user/password."""

    default_port: int = 5432

    def _parse_host_port(
        self, connection_config: dict[str, Any] | None
    ) -> tuple[str, int, str, str]:
        cfg = connection_config or {}
        raw_host = str(cfg.get("host") or "").strip()
        raw_port = str(cfg.get("port") or "").strip()
        database = str(cfg.get("database") or "").strip()
        username = str(cfg.get("username") or "").strip()

        host = raw_host
        port = self.default_port
        if ":" in raw_host and not raw_port:
            h_part, p_part = raw_host.rsplit(":", 1)
            if p_part.isdigit():
                host = h_part.strip()
                port = int(p_part)
        elif raw_port.isdigit():
            port = int(raw_port)
        return host, port, database, username

    def _open_connection(
        self,
        *,
        host: str,
        port: int,
        database: str,
        username: str,
        password: str,
    ) -> Any:
        raise NotImplementedError

    def load_into_duckdb(
        self,
        *,
        target_table: str,
        source_query: str = "",
        connection_config: dict[str, Any] | None = None,
        auth_secret: str = "",
    ) -> dict[str, Any]:
        host, port, database, username = self._parse_host_port(connection_config)
        password = (auth_secret or "").strip()
        query = (source_query or "").strip()

        if host and username and password and query:
            try:
                import pandas as pd

                conn = self._open_connection(
                    host=host,
                    port=port,
                    database=database,
                    username=username,
                    password=password,
                )
                from views.data_sync.query_params import resolve_macros

                resolved_query = resolve_macros(query)
                try:
                    cur = conn.cursor()
                    try:
                        cur.execute(resolved_query)
                        cols = [d[0] for d in (cur.description or [])]
                        rows = cur.fetchall()
                    finally:
                        cur.close()
                finally:
                    conn.close()

                tbl = safe_table_name(target_table)
                now_iso = datetime.now(timezone.utc).isoformat()
                df = pd.DataFrame(rows, columns=cols)
                repository.conn.register("_rdbms_ingest_df", df)
                try:
                    repository.conn.execute(
                        f"CREATE OR REPLACE TABLE {tbl} AS "
                        f"SELECT *, CAST(? AS VARCHAR) AS _synced_at FROM _rdbms_ingest_df",
                        [now_iso],
                    )
                finally:
                    repository.conn.unregister("_rdbms_ingest_df")

                row_count = int(
                    repository.conn.execute(f"SELECT COUNT(*) FROM {tbl}").fetchone()[0]
                )
                return {
                    "target_table": tbl,
                    "source_type": self.source_type,
                    "mode": f"{self.source_type}_user_password",
                    "rows_loaded": row_count,
                    "synced_at": now_iso,
                }
            except ImportError:
                # Optional DB driver not installed: fall through to simulated load
                pass

        return super().load_into_duckdb(
            target_table=target_table,
            source_query=source_query,
            connection_config=connection_config,
            auth_secret=auth_secret,
        )


class OracleConnector(_RdbmsConnector):
    source_type = "oracle"
    default_port = 1521

    def _open_connection(
        self,
        *,
        host: str,
        port: int,
        database: str,
        username: str,
        password: str,
    ) -> Any:
        import oracledb  # type: ignore

        dsn = f"{host}:{port}/{database}" if database else f"{host}:{port}"
        return oracledb.connect(user=username, password=password, dsn=dsn)


class SqlServerConnector(_RdbmsConnector):
    source_type = "sqlserver"
    default_port = 1433

    def _open_connection(
        self,
        *,
        host: str,
        port: int,
        database: str,
        username: str,
        password: str,
    ) -> Any:
        try:
            import pymssql  # type: ignore

            return pymssql.connect(
                server=host,
                port=port,
                user=username,
                password=password,
                database=database,
            )
        except ImportError:
            import pyodbc  # type: ignore

            conn_str = (
                f"DRIVER={{ODBC Driver 18 for SQL Server}};"
                f"SERVER={host},{port};DATABASE={database};"
                f"UID={username};PWD={password};TrustServerCertificate=yes;"
            )
            return pyodbc.connect(conn_str)


class PostgresConnector(_RdbmsConnector):
    source_type = "postgres"
    default_port = 5432

    def _open_connection(
        self,
        *,
        host: str,
        port: int,
        database: str,
        username: str,
        password: str,
    ) -> Any:
        try:
            import psycopg  # type: ignore

            return psycopg.connect(
                host=host,
                port=port,
                dbname=database,
                user=username,
                password=password,
            )
        except ImportError:
            import psycopg2  # type: ignore

            return psycopg2.connect(
                host=host,
                port=port,
                dbname=database,
                user=username,
                password=password,
            )


class MySqlConnector(_RdbmsConnector):
    source_type = "mysql"
    default_port = 3306

    def _open_connection(
        self,
        *,
        host: str,
        port: int,
        database: str,
        username: str,
        password: str,
    ) -> Any:
        try:
            import pymysql  # type: ignore

            return pymysql.connect(
                host=host,
                port=port,
                user=username,
                password=password,
                database=database,
            )
        except ImportError:
            import mysql.connector  # type: ignore

            return mysql.connector.connect(
                host=host,
                port=port,
                user=username,
                password=password,
                database=database,
            )


class DemoCsvConnector(BaseExternalConnector):
    source_type = "demo_csv"


CONNECTOR_REGISTRY: dict[str, type[BaseExternalConnector]] = {
    "bigquery": BigQueryConnector,
    "oracle": OracleConnector,
    "sqlserver": SqlServerConnector,
    "postgres": PostgresConnector,
    "mysql": MySqlConnector,
    "demo_csv": DemoCsvConnector,
}


def get_connector(source_type: str) -> BaseExternalConnector:
    cls = CONNECTOR_REGISTRY.get((source_type or "").lower(), BaseExternalConnector)
    return cls()

