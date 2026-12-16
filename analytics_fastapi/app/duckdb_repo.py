import os
import re
from typing import Any

import duckdb

from .auth import UserContext
from .config import settings

_FORBIDDEN_SQL = re.compile(
    r"\b(DROP|DELETE|INSERT|UPDATE|ALTER|CREATE|TRUNCATE|ATTACH|DETACH|COPY|PRAGMA)\b",
    re.IGNORECASE,
)


class DuckDBRepository:
    """Analytical repository backed by DuckDB with agency/client row-level isolation."""

    def __init__(self, db_path: str = settings.duckdb_path):
        os.makedirs(os.path.dirname(db_path) or ".", exist_ok=True)
        self.conn = duckdb.connect(db_path)
        self._seed_demo_tables()

    def _seed_demo_tables(self) -> None:
        self.conn.execute(
            """
            CREATE TABLE IF NOT EXISTS analytics_events (
                event_id INTEGER,
                agency_id INTEGER,
                client_id INTEGER,
                client_name VARCHAR,
                event_name VARCHAR,
                sessions INTEGER,
                revenue DOUBLE,
                event_date DATE
            );
            """
        )
        count = self.conn.execute("SELECT COUNT(*) FROM analytics_events").fetchone()[0]
        if count == 0:
            self.conn.execute(
                """
                INSERT INTO analytics_events VALUES
                    (1, 1, 1, 'Banco Alfa', 'page_view', 1420, 2400.0, '2026-12-01'),
                    (2, 1, 1, 'Banco Alfa', 'purchase', 310, 8900.0, '2026-12-02'),
                    (3, 1, 2, 'Varejo Beta', 'page_view', 980, 1200.0, '2026-12-01'),
                    (4, 1, 2, 'Varejo Beta', 'checkout', 215, 4300.0, '2026-12-03'),
                    (5, 2, 3, 'Tech Corp', 'signup', 540, 5100.0, '2026-12-02'),
                    (6, 3, 4, 'Finanças Euro', 'purchase', 410, 7600.0, '2026-12-03');
                """
            )

    def list_tables(self) -> list[dict[str, Any]]:
        rows = self.conn.execute("SHOW TABLES").fetchall()
        tables = []
        for (table_name,) in rows:
            cols = self.conn.execute(f"DESCRIBE {table_name}").fetchall()
            tables.append(
                {
                    "table": table_name,
                    "columns": [{"name": c[0], "type": c[1]} for c in cols],
                }
            )
        return tables

    def execute_query(self, sql: str, user: UserContext) -> dict[str, Any]:
        cleaned = sql.strip().rstrip(";")
        if not cleaned:
            raise ValueError("A consulta SQL não pode estar vazia.")
        if _FORBIDDEN_SQL.search(cleaned):
            raise ValueError("Apenas consultas de leitura (SELECT) são permitidas.")

        # Row-level isolation by agency/client
        if not user.is_global:
            if user.agency_id is None:
                return {"columns": [], "rows": []}
            scoped_sql = f"""
                SELECT * FROM ({cleaned}) AS _q
                WHERE agency_id = {int(user.agency_id)}
            """
            if user.allowed_client_ids:
                ids = ", ".join(str(int(cid)) for cid in user.allowed_client_ids)
                scoped_sql += f" AND client_id IN ({ids})"
            cleaned = scoped_sql

        cursor = self.conn.execute(cleaned)
        columns = [desc[0] for desc in cursor.description] if cursor.description else []
        raw_rows = cursor.fetchall()
        rows = [
            {col: (val.isoformat() if hasattr(val, "isoformat") else val) for col, val in zip(columns, row)}
            for row in raw_rows
        ]
        return {"columns": columns, "rows": rows}

