from .base import ClientReportProvider
from .retail_price_report import RetailPriceReportProvider

_DEFAULT_PROVIDER = RetailPriceReportProvider()

# Registry mapping client codes to custom report providers.
# To add a new client with custom logic, register its provider here.
CLIENT_REPORT_PROVIDERS: dict[str, ClientReportProvider] = {
    "CLI-ALFA": _DEFAULT_PROVIDER,
    "CLI-BETA": _DEFAULT_PROVIDER,
    "CLI-TECH": _DEFAULT_PROVIDER,
    "CLI-EURO": _DEFAULT_PROVIDER,
}


def get_report_provider(client_code: str) -> ClientReportProvider:
    return CLIENT_REPORT_PROVIDERS.get(client_code, _DEFAULT_PROVIDER)

