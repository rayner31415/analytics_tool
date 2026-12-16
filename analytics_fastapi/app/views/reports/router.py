from fastapi import APIRouter, Depends, HTTPException, Query

from auth import UserContext, get_current_user
from .registry import get_report_provider

router = APIRouter(prefix="/api/reports", tags=["reports"])


@router.get("/dashboard")
def get_client_dashboard_report(
    client_code: str = Query(..., description="Código do cliente no workspace"),
    user: UserContext = Depends(get_current_user),
):
    try:
        provider = get_report_provider(client_code)
        return provider.get_dashboard_report(client_code, user)
    except Exception as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Erro ao gerar relatório para {client_code}: {exc}",
        ) from exc

