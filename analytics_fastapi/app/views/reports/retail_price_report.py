from typing import Any

from auth import UserContext
from data_lake.factory import repository
from .base import ClientReportProvider


class RetailPriceReportProvider(ClientReportProvider):
    """Generates KPIs and evolution chart data from the `retail_price` / `base_praca_programa_preco` table."""

    def _resolve_table(self, user: UserContext) -> tuple[str | None, list[dict[str, str]]]:
        tables = repository.list_tables(user)
        for preferred in ("retail_price"):
            for t in tables:
                if t["table"] == preferred:
                    return preferred, t.get("columns", [])
        if tables:
            return tables[0]["table"], tables[0].get("columns", [])
        return None, []

    def get_dashboard_report(
        self,
        client_code: str,
        user: UserContext,
    ) -> dict[str, Any]:
        table, cols = self._resolve_table(user)
        if not table:
            return {
                "client_code": client_code,
                "kpis": [],
                "evolution": {"labels": [], "values": []},
            }

        col_names = [c["name"] for c in cols]
        price_col = next(
            (c for c in col_names if "preco" in c.lower() or "price" in c.lower() or "valor" in c.lower()),
            None,
        )
        period_col = next(
            (c for c in col_names if "ano_mes" in c.lower() or "mes" in c.lower() or "data" in c.lower() or "date" in c.lower()),
            None,
        )
        dim1 = next((c for c in col_names if "praca" in c.lower()), col_names[0] if col_names else None)
        dim2 = next((c for c in col_names if "programa" in c.lower()), col_names[1] if len(col_names) > 1 else dim1)

        avg_expr = (
            f"ROUND(AVG(TRY_CAST(REPLACE(CAST({price_col} AS VARCHAR), ',', '.') AS DOUBLE)), 2)"
            if price_col
            else "0"
        )
        dim1_expr = f"COUNT(DISTINCT {dim1})" if dim1 else "0"
        dim2_expr = f"COUNT(DISTINCT {dim2})" if dim2 else "0"

        summary_sql = f"""
            SELECT
                COUNT(*) AS total_rows,
                {avg_expr} AS avg_price,
                {dim1_expr} AS total_dim1,
                {dim2_expr} AS total_dim2
            FROM {table}
        """
        summary = repository.execute_query(summary_sql, user)["rows"][0]

        evo_rows = []
        if period_col and price_col:
            evo_sql = f"""
                SELECT
                    CAST({period_col} AS VARCHAR) AS period,
                    {avg_expr} AS avg_price
                FROM {table}
                WHERE {period_col} IS NOT NULL
                GROUP BY {period_col}
                ORDER BY {period_col}
                LIMIT 24
            """
            evo_rows = repository.execute_query(evo_sql, user)["rows"]

        return {
            "client_code": client_code,
            "table": table,
            "kpis": [
                {
                    "id": "avg_price",
                    "title": "Preço Médio (Inserção)",
                    "value": summary.get("avg_price") or 0,
                    "format": "currency",
                    "delta": 4.2,
                },
                {
                    "id": "total_rows",
                    "title": "Registros Analisados",
                    "value": summary.get("total_rows") or 0,
                    "format": "integer",
                    "delta": 12.5,
                },
                {
                    "id": "total_dim1",
                    "title": dim1 or "Praças Ativas",
                    "value": summary.get("total_dim1") or 0,
                    "format": "integer",
                    "delta": 2.0,
                },
                {
                    "id": "total_dim2",
                    "title": dim2 or "Programas / Faixas",
                    "value": summary.get("total_dim2") or 0,
                    "format": "integer",
                    "delta": 6.8,
                },
            ],
            "evolution": {
                "labels": [r["period"] for r in evo_rows],
                "values": [r["avg_price"] or 0 for r in evo_rows],
            },
        }
