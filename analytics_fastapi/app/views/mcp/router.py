import json
import re

from fastapi import APIRouter, Depends
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from auth import UserContext, get_current_user
from config import settings
from data_lake.factory import repository
from services.llm_service import (
    fit_messages_to_context,
    format_compact_schema,
    get_chat_llm,
    local_schema_assistant,
)

router = APIRouter(prefix="/api", tags=["mcp"])


class ChatRequest(BaseModel):
    question: str
    history: list[dict[str, str]] = []
    selected_table: str | None = None
    active_query: str | None = None


def _build_active_context_line(body: ChatRequest) -> str:
    parts: list[str] = []
    if body.selected_table:
        parts.append(f"Tabela ativa na view: {body.selected_table}")
    if body.active_query:
        q_clean = " ".join(body.active_query.strip().split())
        if q_clean:
            parts.append(f"Query ativa na view: {q_clean[:350]}")
    return ("\n".join(parts) + "\n") if parts else ""


@router.post("/chat")
async def chat_with_gemma(
    body: ChatRequest,
    user: UserContext = Depends(get_current_user),
):
    schema = repository.list_tables(user)
    if not schema and user.role != "admin":
        return {
            "answer": "Você não possui permissão de acesso a nenhuma tabela de dados no momento. Solicite ao administrador a liberação das tabelas para sua agência/cliente/usuário."
        }
    compact_schema = format_compact_schema(
        schema,
        selected_table=body.selected_table,
        active_query=body.active_query,
        question=body.question,
    )
    active_ctx = _build_active_context_line(body)
    system_prompt = (
        f"{settings.llm_style_instruction}\n"
        "Você é um analista de dados especialista em DuckDB.\n"
        "REGRA DE SEGURANÇA: Responda EXCLUSIVAMENTE com base nas tabelas listadas no esquema autorizado abaixo. "
        "NUNCA mencione, deduza ou gere SQL para tabelas que não estejam listadas. "
        "Se o usuário perguntar sobre uma tabela não listada, informe que ele não tem permissão de acesso.\n"
        f"{active_ctx}"
        f"Esquema relevante:\n{compact_schema}\n"
        "Responda em português de forma clara e objetiva. Se útil, inclua uma consulta SQL DuckDB válida."
    )

    try:
        llm = get_chat_llm()
        msgs, max_toks = fit_messages_to_context(
            llm,
            [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": body.question},
            ],
            desired_max_tokens=768,
        )
        resp = llm.create_chat_completion(
            messages=msgs,
            temperature=0.2,
            max_tokens=max_toks,
        )
        return {"answer": resp["choices"][0]["message"]["content"]}
    except Exception as exc:
        return {
            "answer": (
                f"*(Fallback ativo — motivo: `{exc}`)*\n\n"
                + local_schema_assistant(body.question, schema)
            )
        }


@router.post("/chat/stream")
def chat_with_gemma_stream(
    body: ChatRequest,
    user: UserContext = Depends(get_current_user),
):
    schema = repository.list_tables(user)
    compact_schema = format_compact_schema(
        schema,
        selected_table=body.selected_table,
        active_query=body.active_query,
        question=body.question,
    )
    active_ctx = _build_active_context_line(body)

    def event_generator():
        try:
            llm = get_chat_llm()
            planner_prompt = (
                f"{settings.llm_style_instruction}\n"
                "Você é um analista de dados especialista em DuckDB.\n"
                "REGRA DE SEGURANÇA: Use EXCLUSIVAMENTE as tabelas listadas no esquema autorizado abaixo. "
                "NUNCA consulte ou forneça dados de tabelas fora deste esquema; se o usuário pedir outra tabela, informe falta de permissão.\n"
                f"{active_ctx}"
                f"Esquema relevante:\n{compact_schema}\n"
                "Se precisar consultar os dados para responder à pergunta, responda APENAS com um bloco ```sql ... ``` "
                "contendo uma consulta SELECT válida no DuckDB (use LIMIT 50). "
                "Caso contrário, responda diretamente em português."
            )
            history_msgs = [
                {
                    "role": m.get("role", "user"),
                    "content": (m.get("content") or "")[:350],
                }
                for m in body.history[-4:]
                if m.get("content")
            ]
            plan_msgs, plan_max_tokens = fit_messages_to_context(
                llm,
                [
                    {"role": "system", "content": planner_prompt},
                    *history_msgs,
                    {"role": "user", "content": body.question},
                ],
                desired_max_tokens=768,
                min_response_tokens=256,
            )
            plan_stream = llm.create_chat_completion(
                messages=plan_msgs,
                temperature=0.1,
                max_tokens=plan_max_tokens,
                stream=True,
            )
            plan_chunks: list[str] = []
            is_sql_plan = False
            flushed_prefix = False
            for chunk in plan_stream:
                content = chunk["choices"][0].get("delta", {}).get("content") or ""
                if not content:
                    continue
                plan_chunks.append(content)
                joined = "".join(plan_chunks)
                if not is_sql_plan and "```sql" in joined.lower():
                    is_sql_plan = True
                if not is_sql_plan and len(plan_chunks) > 4:
                    if not flushed_prefix:
                        flushed_prefix = True
                        yield joined
                    else:
                        yield content

            plan_text = "".join(plan_chunks)
            sql_match = re.search(r"```sql\s*(.*?)```", plan_text, re.DOTALL | re.IGNORECASE)

            if not sql_match:
                if not is_sql_plan and not flushed_prefix:
                    yield plan_text
                return

            sql_query = sql_match.group(1).strip()
            yield f"```sql\n{sql_query}\n```\n\n"

            try:
                result = repository.execute_query(sql_query, user)
                data_context = json.dumps(
                    {
                        "columns": result["columns"],
                        "rows": result["rows"][:10],
                        "total_returned": len(result["rows"]),
                    },
                    ensure_ascii=False,
                )[:1500]
            except Exception as sql_exc:
                yield f"*(Erro ao executar SQL no DuckDB: `{sql_exc}`)*\n\n"
                return

            answer_prompt = (
                f"{settings.llm_style_instruction}\n"
                "Você é um analista de dados. Responda à pergunta do usuário em português, "
                "baseando-se exclusivamente nos resultados retornados pelo DuckDB abaixo."
            )
            answer_msgs, answer_max_tokens = fit_messages_to_context(
                llm,
                [
                    {"role": "system", "content": answer_prompt},
                    *history_msgs[-2:],
                    {
                        "role": "user",
                        "content": f"Pergunta: {body.question}\n\nResultados DuckDB:\n{data_context}",
                    },
                ],
                desired_max_tokens=768,
                min_response_tokens=256,
            )
            stream = llm.create_chat_completion(
                messages=answer_msgs,
                temperature=0.2,
                max_tokens=answer_max_tokens,
                stream=True,
            )
            for chunk in stream:
                content = chunk["choices"][0].get("delta", {}).get("content")
                if content:
                    yield content
        except Exception as exc:
            yield (
                f"*(Fallback ativo — motivo: `{exc}`)*\n\n"
                + local_schema_assistant(body.question, schema)
            )

    return StreamingResponse(
        event_generator(),
        media_type="text/plain; charset=utf-8",
    )
