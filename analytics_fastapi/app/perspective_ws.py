import json
import time
from fastapi import WebSocket, WebSocketDisconnect

from data_lake.repository import DuckDBRepository
from auth import UserContext, decode_user_from_token


class PerspectiveManager:
    """Manages WebSocket streaming sessions scoped per user."""

    def __init__(self, repo: DuckDBRepository):
        self.repo = repo

    async def handle_websocket(self, websocket: WebSocket) -> None:
        token = websocket.query_params.get("token")
        if not token:
            await websocket.close(code=1008, reason="Token JWT obrigatório.")
            return

        try:
            user: UserContext = await decode_user_from_token(token)
        except Exception:
            await websocket.close(code=1008, reason="Token JWT inválido.")
            return

        await websocket.accept()
        table_name = f"events_user_{user.user_id}"

        try:
            tables = self.repo.list_tables(user)
            table_names = [t["table"] for t in tables if t.get("table")]
            default_table = table_names[0] if table_names else None

            await websocket.send_json(
                {
                    "type": "ready",
                    "table": table_name,
                    "default_table": default_table,
                    "tables": table_names,
                    "row_count": 0,
                }
            )

            while True:
                raw = await websocket.receive_text()
                try:
                    msg = json.loads(raw)
                    action = msg.get("action")

                    if action == "query":
                        sql = (msg.get("sql") or "").strip()
                        if not sql and default_table:
                            sql = f"SELECT * FROM {default_table} LIMIT 200"
                        if not sql:
                            await websocket.send_json(
                                {
                                    "type": "error",
                                    "detail": "Nenhuma tabela disponível ou SQL vazio.",
                                }
                            )
                            continue

                        t_tx0 = time.monotonic()
                        await websocket.send_json({"type": "data_start"})
                        total_rows = 0
                        batch: list[dict] = []
                        for line in self.repo.stream_query(sql, user, chunk_size=2000):
                            batch.append(json.loads(line))
                            if len(batch) >= 2000:
                                total_rows += len(batch)
                                await websocket.send_json(
                                    {"type": "data_chunk", "rows": batch}
                                )
                                batch = []
                        if batch:
                            total_rows += len(batch)
                            await websocket.send_json(
                                {"type": "data_chunk", "rows": batch}
                            )
                        await websocket.send_json(
                            {"type": "data_end", "total_rows": total_rows}
                        )
                        print(
                            f"[PerspectiveWS] Transmitted {total_rows} rows in {time.monotonic() - t_tx0:.3f}s",
                            flush=True,
                        )
                    elif action == "ping":
                        await websocket.send_json({"type": "pong"})
                except WebSocketDisconnect:
                    raise
                except Exception as exc:
                    await websocket.send_json({"type": "error", "detail": str(exc)})
        except WebSocketDisconnect:
            pass
        except Exception as exc:
            try:
                await websocket.send_json({"type": "error", "detail": str(exc)})
            except Exception:
                pass


