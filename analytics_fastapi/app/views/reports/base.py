from abc import ABC, abstractmethod
from typing import Any

from auth import UserContext


class ClientReportProvider(ABC):
    """Abstract report provider for a client workspace."""

    @abstractmethod
    def get_dashboard_report(
        self,
        client_code: str,
        user: UserContext,
    ) -> dict[str, Any]:
        """Returns KPIs and evolution series for the client dashboard."""

