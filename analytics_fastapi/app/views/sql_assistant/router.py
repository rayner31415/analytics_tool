from fastapi import APIRouter, Depends
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from auth import UserContext, get_current_user
from data_lake.factory import repository
from services.llm_service import (
    format_compact_schema,
    get_chat_llm,
    local_schema_assistant,
)

router = APIRouter(prefix="/api/sql-assistant", tags=["sql-assistant"])


class SqlAssistantRequest(BaseModel):
    prompt: str


@router.post("/stream")
def sql_assistant_stream(
    body: SqlAssistantRequest,
    user: UserContext = Depends(get_current_user),
):
    schema = repository.list_tables(user)
    compact_schema = format_compact_schema(schema)
    system_prompt = (
        "Você é um gerador de SQL DuckDB.\n"
        "REGRA DE SEGURANÇA: Utilize APENAS as tabelas listadas no esquema autorizado abaixo. "
        "NUNCA gere consultas referenciando tabelas fora do esquema disponível.\n"
        f"Esquema disponível:\n{compact_schema}\n"
        "Responda APENAS com um bloco ```sql ... ``` contendo uma consulta SELECT válida."
    )

    def event_generator():
        try:
            llm = get_chat_llm()
            stream = llm.create_chat_completion(
                messages=[
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": body.prompt},
                ],
                temperature=0.1,
                max_tokens=1024,
                stream=True,
            )
            for chunk in stream:
                content = chunk["choices"][0].get("delta", {}).get("content")
                if content:
                    yield content
        except Exception:
            yield local_schema_assistant(body.prompt, schema)

    return StreamingResponse(
        event_generator(),
        media_type="text/plain; charset=utf-8",
    )

