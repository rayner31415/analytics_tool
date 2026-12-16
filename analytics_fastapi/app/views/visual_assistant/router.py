from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from auth import UserContext, get_current_user
from config import settings
from data_lake.factory import repository
from services.llm_service import fit_messages_to_context, get_chat_llm

router = APIRouter(prefix="/api/visual-assistant", tags=["visual-assistant"])


class VisualAssistantRequest(BaseModel):
    prompt: str
    columns: list[str] = []
    selected_table: str | None = None
    active_query: str | None = None


@router.post("/stream")
def visual_assistant_stream(
    body: VisualAssistantRequest,
    user: UserContext = Depends(get_current_user),
):
    if body.selected_table and not repository.is_table_allowed(
        body.selected_table.strip(), user
    ):
        raise HTTPException(
            status_code=403,
            detail=f"Acesso negado à tabela '{body.selected_table}'.",
        )
    cols = list(body.columns)
    if not cols and body.selected_table:
        schema = repository.list_tables(user)
        match = next(
            (t for t in schema if t.get("table", "").lower() == body.selected_table.strip().lower()),
            None,
        )
        if match:
            cols = [c["name"] for c in match.get("columns", [])[:30]]

    table_ctx = f"Tabela ativa: {body.selected_table}. " if body.selected_table else ""
    system_prompt = (
        f"{settings.llm_style_instruction}\n"
        f"Você controla um Perspective Viewer. {table_ctx}Colunas disponíveis: {', '.join(cols[:30])}.\n"
        'Plugins válidos: "Datagrid", "X Bar", "Y Bar", "Y Line", "Y Area", "Y Scatter", "Treemap", "Sunburst", "Heatmap", '
        '"Área (Linha do Tempo)", "Linha com Banda de Confiança", "Barras Verticais", '
        '"Barras com Rótulos", "Barras Empilhadas 100%", "Barras Empilhadas + Variação", '
        '"Cascata (Waterfall)", "Barras Horizontais Empilhadas", "Rosca (Doughnut)", "Radar", '
        '"Treemap Hierárquico", "Sunburst (Explosão Solar)", "Mapa de Calor", '
        '"Mapa de Calor (Matriz)", "Forecast (Real / Ajustado / Previsão)", "KDE & PDF (Densidade)", "KDE 2D (Contorno)".\n'
        "Para múltiplos painéis (workspace), retorne dicionario com `layout` e `panels` "
        '(onde cada painel inclui `"table": "untitled-1"`, `"plugin"`, `"group_by"`, `"columns"`, etc.).\n'
        "Responda APENAS COM UM bloco ```json ... ``` com a configuração Perspective."
    )

    def event_generator():
        try:
            llm = get_chat_llm()
            msgs, max_toks = fit_messages_to_context(
                llm,
                [
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": body.prompt},
                ],
                desired_max_tokens=768,
                min_response_tokens=256,
            )
            stream = llm.create_chat_completion(
                messages=msgs,
                temperature=0.1,
                max_tokens=max_toks,
                response_format={"type": "json_object"},
                chat_template_kwargs={"enable_thinking": False},
                stream=True,
            )
            for chunk in stream:
                content = chunk["choices"][0].get("delta", {}).get("content")
                if content:
                    yield content
        except Exception as exc:
            yield f"Erro ao gerar configuração visual: {exc}"

    return StreamingResponse(
        event_generator(),
        media_type="text/plain; charset=utf-8",
    )
