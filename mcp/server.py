import json
import os
from pathlib import Path
import re
from typing import Any

import duckdb
from mcp.server.fastmcp import FastMCP

DEFAULT_DB_PATH = str(
    Path(__file__).resolve().parent.parent
    / "analytics_fastapi"
    / "app"
    / "data_lake"
    / "analytics.duckdb"
)
DUCKDB_PATH = os.environ.get("DUCKDB_PATH", DEFAULT_DB_PATH)
MODEL_PATH = os.environ.get("MODEL_PATH", "/home/rribeiro/.var/app/ai.lmstudio.lm-studio/.lmstudio/models/lmstudio-community/gemma-4-E4B-it-GGUF/gemma-4-E4B-it-Q4_K_M.gguf")
HF_REPO = os.environ.get("HF_REPO", "bartowski/gemma-2-2b-it-GGUF")
HF_FILE = os.environ.get("HF_FILE", "*Q4_K_M.gguf")

_llm_instance = None

_FORBIDDEN_SQL = re.compile(
    r"\b(DROP|DELETE|INSERT|UPDATE|ALTER|CREATE|TRUNCATE|ATTACH|DETACH|COPY|PRAGMA)\b",
    re.IGNORECASE,
)

mcp = FastMCP("analytics-gemma-mcp")


def _get_connection() -> duckdb.DuckDBPyConnection:
    return duckdb.connect(DUCKDB_PATH, read_only=True)


def _get_schema_summary() -> list[dict[str, Any]]:
    with _get_connection() as conn:
        tables = []
        for (table_name,) in conn.execute("SHOW TABLES").fetchall():
            cols = conn.execute(f"DESCRIBE {table_name}").fetchall()
            tables.append(
                {
                    "table": table_name,
                    "columns": [{"name": c[0], "type": c[1]} for c in cols],
                }
            )
        return tables


@mcp.tool()
def list_database_tables() -> str:
    """Lista todas as tabelas e colunas disponíveis no repositório DuckDB."""
    return json.dumps(_get_schema_summary(), ensure_ascii=False, indent=2)


@mcp.tool()
def run_readonly_sql(sql: str) -> str:
    """Executa uma consulta SELECT somente leitura no repositório DuckDB."""
    cleaned = sql.strip().rstrip(";")
    if not cleaned:
        return json.dumps({"error": "A consulta SQL não pode estar vazia."})
    if _FORBIDDEN_SQL.search(cleaned):
        return json.dumps({"error": "Apenas consultas SELECT são permitidas."})

    with _get_connection() as conn:
        cursor = conn.execute(cleaned)
        columns = [d[0] for d in cursor.description] if cursor.description else []
        rows = [
            {
                col: (val.isoformat() if hasattr(val, "isoformat") else val)
                for col, val in zip(columns, row)
            }
            for row in cursor.fetchmany(200)
        ]
    return json.dumps({"columns": columns, "rows": rows}, ensure_ascii=False, indent=2)


def _get_llm():
    global _llm_instance
    if _llm_instance is not None:
        return _llm_instance
    from llama_cpp import Llama

    if MODEL_PATH and Path(MODEL_PATH).exists():
        _llm_instance = Llama(
            model_path=MODEL_PATH,
            n_ctx=4096,
            n_threads=4,
            verbose=False,
        )
    else:
        _llm_instance = Llama.from_pretrained(
            repo_id=HF_REPO,
            filename=HF_FILE,
            n_ctx=4096,
            n_threads=4,
            verbose=False,
        )
    return _llm_instance


def _format_compact_schema(schema: list[dict[str, Any]], max_cols: int = 25) -> str:
    lines = []
    for t in schema:
        cols = t.get("columns", [])
        shown = ", ".join(f"{c['name']} ({c['type']})" for c in cols[:max_cols])
        extra = f" ... (+{len(cols) - max_cols} colunas)" if len(cols) > max_cols else ""
        lines.append(f"- {t['table']} ({len(cols)} colunas): {shown}{extra}")
    return "\n".join(lines)


@mcp.tool()
def ask_gemma_about_data(question: str) -> str:
    """Roda o modelo Gemma GGUF localmente via llama-cpp-python (sem LM Studio/Ollama)."""
    schema = _get_schema_summary()
    compact_schema = _format_compact_schema(schema)
    system_prompt = (
        "Você é um analista de dados especialista em DuckDB.\n"
        f"Esquema disponível:\n{compact_schema}\n"
        "Responda em português de forma clara e objetiva. Se útil, inclua uma consulta SQL DuckDB válida."
    )

    try:
        llm = _get_llm()
        resp = llm.create_chat_completion(
            messages=[
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": question},
            ],
            temperature=0.2,
            max_tokens=512,
        )
        return resp["choices"][0]["message"]["content"]
    except Exception:
        table_names = [t["table"] for t in schema]
        if not table_names:
            return "Nenhuma tabela disponível no DuckDB."
        lines = ["**Tabelas disponíveis no DuckDB:**"]
        for t in schema:
            cols = ", ".join(f"`{c['name']}` ({c['type']})" for c in t["columns"][:8])
            lines.append(f"- **{t['table']}**: {cols}")
        return "\n".join(lines)


if __name__ == "__main__":
    import sys

    print(
        "MCP Server iniciado em modo stdio (aguardando conexões de um cliente MCP)...",
        file=sys.stderr,
        flush=True,
    )
    mcp.run()

