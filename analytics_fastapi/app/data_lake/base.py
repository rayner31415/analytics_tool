from abc import ABC, abstractmethod
from typing import Any

from auth import UserContext


class AnalyticalRepository(ABC):
    """Abstract contract for analytical data sources (DuckDB, BigQuery, Postgres, etc.)."""

    @abstractmethod
    def list_tables(self, user: UserContext | None = None) -> list[dict[str, Any]]:
        """Lists available tables and their columns for the given user."""

    @abstractmethod
    def execute_query(self, sql: str, user: UserContext) -> dict[str, Any]:
        """Executes a read-only query with user/agency isolation."""

    def load_user_csv(
        self,
        filename: str,
        content: bytes,
        user: UserContext,
        table_name: str | None = None,
    ) -> dict[str, Any]:
        raise NotImplementedError("Upload de CSV temporário não suportado neste conector.")

    def clear_user_session(self, user: UserContext) -> None:
        return None
