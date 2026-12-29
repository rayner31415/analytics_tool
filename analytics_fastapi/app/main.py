from collections import defaultdict, deque
from contextlib import asynccontextmanager
import time

from fastapi import FastAPI, HTTPException, Request, WebSocket
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from config import settings
from core.messaging import friendly_api_error
from data_lake.factory import repository
from perspective_ws import PerspectiveManager
from views.data.router import router as data_router
from views.data_sync.router import router as data_sync_router
from views.data_sync.scheduler import sync_scheduler
from views.forecast.router import router as forecast_router
from views.inflation.router import router as inflation_router
from views.insights.router import router as insights_router
from views.mcp.router import router as mcp_router
from views.media.router import router as media_router
from views.notebooks.router import router as notebooks_router
from views.notebooks.scheduler import notebook_scheduler
from views.notebooks.schedules_router import router as notebook_schedules_router
from views.reports.router import router as reports_router
from views.sql_assistant.router import router as sql_assistant_router
from views.statistics.router import router as statistics_router
from views.system.router import record_request_log, router as system_router, system_state
from views.visual_assistant.router import router as visual_assistant_router

@asynccontextmanager
async def _lifespan(_app: FastAPI):
    sync_scheduler.start()
    notebook_scheduler.start()
    try:
        yield
    finally:
        await notebook_scheduler.stop()
        await sync_scheduler.stop()


app = FastAPI(
    title="Analytics FastAPI (DuckDB + Perspective)",
    version="1.0.0",
    lifespan=_lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.allowed_origins,
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.exception_handler(HTTPException)
async def sanitized_http_exception_handler(_request: Request, exc: HTTPException):
    payload = friendly_api_error(str(exc.detail or ""), status_code=exc.status_code)
    return JSONResponse(status_code=exc.status_code, content=payload)


@app.exception_handler(Exception)
async def sanitized_unhandled_exception_handler(_request: Request, exc: Exception):
    print(f"[ERROR] Unhandled FastAPI exception: {type(exc).__name__}: {exc}")
    payload = friendly_api_error(
        "Erro interno no servidor.",
        status_code=500,
        context="Ocorreu um erro interno ao processar sua solicitação. Tente novamente.",
    )
    return JSONResponse(status_code=500, content=payload)

_RATE_LIMIT_WINDOW = 60.0
_RATE_LIMIT_MAX_REQUESTS = 120
_ip_requests: dict[str, deque[float]] = defaultdict(deque)


@app.middleware("http")
async def security_and_rate_limit_middleware(request: Request, call_next):
    client_ip = request.client.host if request.client else "unknown"
    if client_ip in system_state.blocked_ips:
        return JSONResponse(
            status_code=403,
            content={"detail": "IP bloqueado pelo administrador."},
        )
    now = time.monotonic()
    bucket = _ip_requests[client_ip]
    while bucket and now - bucket[0] > _RATE_LIMIT_WINDOW:
        bucket.popleft()
    if len(bucket) >= _RATE_LIMIT_MAX_REQUESTS:
        return JSONResponse(
            status_code=429,
            content={"detail": "Muitas requisições. Tente novamente em instantes."},
        )
    bucket.append(now)

    start = time.monotonic()
    response = await call_next(request)
    duration_ms = (time.monotonic() - start) * 1000.0
    if not request.url.path.startswith("/api/system/metrics"):
        record_request_log(
            ip=client_ip,
            method=request.method,
            path=request.url.path,
            status_code=response.status_code,
            duration_ms=duration_ms,
        )
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["X-Frame-Options"] = "SAMEORIGIN"
    return response

perspective_manager = PerspectiveManager(repository)

app.include_router(data_router)
app.include_router(data_sync_router)
app.include_router(forecast_router)
app.include_router(inflation_router)
app.include_router(insights_router)
app.include_router(mcp_router)
app.include_router(media_router)
app.include_router(notebook_schedules_router)
app.include_router(notebooks_router)
app.include_router(reports_router)
app.include_router(sql_assistant_router)
app.include_router(statistics_router)
app.include_router(system_router)
app.include_router(visual_assistant_router)


@app.get("/health")
def health():
    return {"status": "ok"}


@app.websocket("/ws/perspective")
async def perspective_websocket(websocket: WebSocket):
    await perspective_manager.handle_websocket(websocket)
