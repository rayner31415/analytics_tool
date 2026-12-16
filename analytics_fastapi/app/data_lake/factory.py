import os

from .base import AnalyticalRepository
from .repository import DuckDBRepository


def create_repository() -> AnalyticalRepository:
    """Factory that instantiates the configured analytical repository."""
    backend = os.environ.get("DATA_SOURCE_BACKEND", "duckdb").lower()
    if backend == "duckdb":
        return DuckDBRepository()
    raise ValueError(
        f"Conector '{backend}' ainda não implementado. "
        "Implemente AnalyticalRepository para bigquery, postgres, sqlserver ou oracle."
    )


repository: AnalyticalRepository = create_repository()

