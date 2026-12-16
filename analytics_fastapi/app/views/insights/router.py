import json
import re
from typing import Any

from fastapi import APIRouter, Depends, HTTPException
import httpx
from pydantic import BaseModel

from auth import UserContext, get_current_user
from config import settings
from data_lake.factory import repository

router = APIRouter(prefix="/api/insights", tags=["insights"])


class QuickInsightsRequest(BaseModel):
    table_name: str = "retail_price"


def _sanitize_table(name: str) -> str:
    cleaned = re.sub(r"[^a-zA-Z0-9_]", "", name.strip())
    if not cleaned:
        raise HTTPException(status_code=400, detail="Nome de tabela inválido.")
    return cleaned


@router.post("/quick")
async def generate_quick_insights(
    payload: QuickInsightsRequest,
    user: UserContext = Depends(get_current_user),
) -> dict[str, Any]:
    table = _sanitize_table(payload.table_name)
    try:
        sample = repository.execute_query(
            f"SELECT * FROM {table} LIMIT 25",
            user,
        )
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc

    columns = sample.get("columns", [])
    rows = sample.get("rows", [])

    # Build a deterministic fallback chart & formula in case LLM is offline
    fallback_chart = {
        "tooltip": {"trigger": "axis"},
        "xAxis": {"type": "category", "data": [f"#{i+1}" for i in range(min(10, len(rows)))]},
        "yAxis": {"type": "value"},
        "series": [
            {
                "type": "line",
                "smooth": True,
                "data": [
                    next(
                        (
                            float(r[c])
                            for c in columns
                            if isinstance(r.get(c), (int, float))
                        ),
                        0.0,
                    )
                    for r in rows[:10]
                ],
            }
        ],
    }
    fallback_md = (
        f"### Insights Rápidos — `{table}`\n\n"
        f"- **Colunas:** {', '.join(columns[:6])}\n"
        f"- **Amostra analisada:** {len(rows)} registros\n\n"
        "$$\\text{Variação (\\%)} = \\frac{P_t - P_{t-1}}{P_{t-1}} \\times 100$$"
    )

    prompt = (
        f"Analise a tabela `{table}` com colunas {columns} e amostra {rows[:8]}. "
        "Responda APENAS em JSON válido com duas chaves:\n"
        '1. "markdown": texto curto em português com 2-3 insights e 1 fórmula matemática em LaTeX ($$...$$).\n'
        '2. "chart_option": objeto JSON válido de configuração ECharts (xAxis, yAxis, series).'
    )

    try:
        async with httpx.AsyncClient(timeout=20.0) as client:
            resp = await client.post(
                f"{settings.llm_base_url}/v1/chat/completions",
                json={
                    "model": settings.llm_model,
                    "messages": [{"role": "user", "content": prompt}],
                    "temperature": 0.2,
                    "max_tokens": 600,
                },
            )
            if resp.status_code == 200:
                content = resp.json()["choices"][0]["message"]["content"]
                match = re.search(r"\{[\s\S]*\}", content)
                if match:
                    parsed = json.loads(match.group(0))
                    return {
                        "table_name": table,
                        "markdown": parsed.get("markdown", fallback_md),
                        "chart_option": parsed.get("chart_option", fallback_chart),
                    }
    except Exception:
        pass

    return {
        "table_name": table,
        "markdown": fallback_md,
        "chart_option": fallback_chart,
    }

