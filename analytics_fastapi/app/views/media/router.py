from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query
from fastapi.responses import Response, StreamingResponse
from pydantic import BaseModel, Field

from auth import UserContext, get_current_user
from .excel_report_builder import build_media_excel_workbook
from .filter_builder import get_filter_options_page
from .pivot_builder import (
    build_flat_pivot,
    export_pivot_csv,
    export_pivot_xlsx,
    get_media_pivot_arrow,
    get_media_pivot_rows,
    stream_media_data_csv,
)
from .service import build_media_channel_summary

router = APIRouter(prefix="/api/media", tags=["media"])


class MediaSummaryRequest(BaseModel):
    channel_code: str
    tables: list[str] = Field(default_factory=list)
    start_date: str | None = None
    end_date: str | None = None
    search: str | None = None
    category: str | None = None
    analytics_config: dict[str, Any] = Field(default_factory=dict)
    dynamic_filters: dict[str, Any] = Field(default_factory=dict)


class MediaFilterOptionsRequest(BaseModel):
    tables: list[str] = Field(default_factory=list)
    column: str
    search: str | None = None
    offset: int = 0
    limit: int = 50
    analytics_config: dict[str, Any] = Field(default_factory=dict)


@router.post("/filter-options")
def post_media_filter_options(
    payload: MediaFilterOptionsRequest,
    user: UserContext = Depends(get_current_user),
):
    """Returns a paginated, server-side searched page of distinct filter values."""
    try:
        return get_filter_options_page(
            requested_tables=payload.tables,
            column=payload.column,
            user=user,
            search=payload.search,
            offset=payload.offset,
            limit=payload.limit,
            analytics_config=payload.analytics_config,
        )
    except Exception as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Erro ao carregar opções de filtro '{payload.column}': {exc}",
        ) from exc


@router.post("/summary")
def post_media_channel_summary(
    payload: MediaSummaryRequest,
    user: UserContext = Depends(get_current_user),
):
    try:
        return build_media_channel_summary(
            channel_code=payload.channel_code,
            requested_tables=payload.tables,
            user=user,
            start_date=payload.start_date,
            end_date=payload.end_date,
            search=payload.search,
            category=payload.category,
            analytics_config=payload.analytics_config,
            dynamic_filters=payload.dynamic_filters,
        )
    except Exception as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Erro ao gerar sumário do meio de mídia '{payload.channel_code}': {exc}",
        ) from exc


@router.get("/summary")
def get_media_channel_summary(
    channel_code: str = Query(..., description="Código do meio de mídia"),
    tables: str = Query(
        "",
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


@router.post("/pivot-data/arrow")
def post_media_pivot_data_arrow(
    payload: MediaSummaryRequest,
    user: UserContext = Depends(get_current_user),
):
    """Returns filtered pivot table rows as an Apache Arrow IPC binary stream."""
    try:
        table, arrow_bytes, cols = get_media_pivot_arrow(
            requested_tables=payload.tables,
            analytics_config=payload.analytics_config,
            user=user,
            start_date=payload.start_date,
            end_date=payload.end_date,
            search=payload.search,
            category=payload.category,
            dynamic_filters=payload.dynamic_filters,
        )
        return Response(
            content=arrow_bytes,
            media_type="application/vnd.apache.arrow.stream",
            headers={
                "X-Pivot-Table": table or "",
                "X-Pivot-Columns": ",".join(cols),
                "Access-Control-Expose-Headers": "X-Pivot-Table, X-Pivot-Columns",
            },
        )
    except Exception as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Erro ao carregar Arrow da pivot '{payload.channel_code}': {exc}",
        ) from exc


@router.post("/pivot-data")
def post_media_pivot_data(
    payload: MediaSummaryRequest,
    user: UserContext = Depends(get_current_user),
):
    """Returns filtered raw rows for the Perspective Pivot Explorer."""
    try:
        return get_media_pivot_rows(
            requested_tables=payload.tables,
            analytics_config=payload.analytics_config,
            user=user,
            start_date=payload.start_date,
            end_date=payload.end_date,
            search=payload.search,
            category=payload.category,
            dynamic_filters=payload.dynamic_filters,
        )
    except Exception as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Erro ao carregar dados filtrados da pivot '{payload.channel_code}': {exc}",
        ) from exc


@router.post("/pivot")
def post_media_flat_pivot(
    payload: MediaSummaryRequest,
    user: UserContext = Depends(get_current_user),
):
    try:
        return build_flat_pivot(
            requested_tables=payload.tables,
            analytics_config=payload.analytics_config,
            user=user,
            start_date=payload.start_date,
            end_date=payload.end_date,
            search=payload.search,
            category=payload.category,
            dynamic_filters=payload.dynamic_filters,
        )
    except Exception as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Erro ao calcular pivot do meio '{payload.channel_code}': {exc}",
        ) from exc


@router.post("/pivot/export")
def export_media_flat_pivot(
    payload: MediaSummaryRequest,
    format: str = Query("csv", description="Formato de exportação: csv ou xlsx"),
    user: UserContext = Depends(get_current_user),
):
    try:
        pivot = build_flat_pivot(
            requested_tables=payload.tables,
            analytics_config=payload.analytics_config,
            user=user,
            start_date=payload.start_date,
            end_date=payload.end_date,
            search=payload.search,
            category=payload.category,
            dynamic_filters=payload.dynamic_filters,
            max_rows=5000,
        )
        fmt = format.strip().lower()
        safe_code = payload.channel_code.replace(" ", "_") or "media"
        if fmt in ("xlsx", "excel"):
            content = export_pivot_xlsx(pivot)
            return Response(
                content=content,
                media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                headers={
                    "Content-Disposition": f'attachment; filename="pivot_{safe_code}.xlsx"'
                },
            )
        content = export_pivot_csv(pivot)
        return Response(
            content=content,
            media_type="text/csv; charset=utf-8",
            headers={
                "Content-Disposition": f'attachment; filename="pivot_{safe_code}.csv"'
            },
        )
    except Exception as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Erro ao exportar pivot do meio '{payload.channel_code}': {exc}",
        ) from exc


@router.post("/export-excel")
def export_media_dashboard_excel(
    payload: MediaSummaryRequest,
    user: UserContext = Depends(get_current_user),
):
    """Exports a multi-tab Excel workbook mirroring all dashboard tabs plus `Dados`."""
    try:
        content = build_media_excel_workbook(
            channel_code=payload.channel_code,
            requested_tables=payload.tables,
            user=user,
            start_date=payload.start_date,
            end_date=payload.end_date,
            search=payload.search,
            category=payload.category,
            analytics_config=payload.analytics_config,
            dynamic_filters=payload.dynamic_filters,
        )
        safe_code = payload.channel_code.replace(" ", "_") or "media"
        return Response(
            content=content,
            media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            headers={
                "Content-Disposition": f'attachment; filename="dashboard_{safe_code}.xlsx"'
            },
        )
    except Exception as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Erro ao exportar Excel do meio '{payload.channel_code}': {exc}",
        ) from exc


@router.post("/export-csv")
def export_media_data_csv(
    payload: MediaSummaryRequest,
    max_rows: int = Query(1_000_000, ge=1, le=5_000_000),
    user: UserContext = Depends(get_current_user),
):
    """Streams filtered dataset rows as UTF-8 BOM CSV for large exports (1M+ rows)."""
    try:
        table, generator = stream_media_data_csv(
            requested_tables=payload.tables,
            analytics_config=payload.analytics_config,
            user=user,
            start_date=payload.start_date,
            end_date=payload.end_date,
            search=payload.search,
            category=payload.category,
            dynamic_filters=payload.dynamic_filters,
            max_rows=max_rows,
        )
        safe_code = (table or payload.channel_code).replace(" ", "_") or "dados"
        return StreamingResponse(
            generator,
            media_type="text/csv; charset=utf-8",
            headers={
                "Content-Disposition": f'attachment; filename="dados_{safe_code}.csv"'
            },
        )
    except Exception as exc:
        raise HTTPException(
            status_code=400,
            detail=f"Erro ao exportar CSV do meio '{payload.channel_code}': {exc}",
        ) from exc
