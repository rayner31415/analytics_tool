from fastapi import APIRouter, Depends, HTTPException, Query

from auth import UserContext, get_current_user
from .service import build_media_channel_summary

router = APIRouter(prefix="/api/media", tags=["media"])


@router.get("/summary")
def get_media_channel_summary(
    channel_code: str = Query(..., description="Código do meio de mídia"),
    tables: str = Query(
        "retail_price",
        description="Lista separada por vírgula das tabelas DuckDB vinculadas ao meio",
    ),
    start_date: str | None = Query(None, description="Data inicial (YYYY-MM-DD)"),
    end_date: str | None = Query(None, description="Data final (YYYY-MM-DD)"),
    search: str | None = Query(None, description="Filtro de busca textual"),
    category: str | None = Query(None, description="Filtro exato por categoria"),
    user: UserContext = Depends(get_current_user),
):
    table_list = [t.strip() for t in tables.split(",") if t.strip()]
    try:
        return build_media_channel_summary(
            channel_code=channel_code,
            requested_tables=table_list,
            user=user,
            start_date=start_date,
            end_date=end_date,
            search=search,
            category=category,
        )
    except Exception as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Erro ao gerar sumário do meio de mídia '{channel_code}': {exc}",
        ) from exc

