import os
from typing import Any

from config import settings

_llm_instance = None


def get_chat_llm():
    global _llm_instance
    if _llm_instance is not None:
        return _llm_instance
    from llama_cpp import Llama

    model_path = settings.model_path or os.environ.get("MODEL_PATH", "")
    n_ctx = int(os.environ.get("LLM_N_CTX", settings.llm_n_ctx))
    print(f"Loading LLM: {model_path} (n_ctx={n_ctx})")
    if model_path and os.path.exists(model_path):
        _llm_instance = Llama(
            model_path=model_path,
            n_ctx=n_ctx,
            n_threads=4,
            verbose=False,
            echo=False,
        )
    else:
        _llm_instance = Llama.from_pretrained(
            repo_id=os.environ.get("HF_REPO", "bartowski/gemma-2-2b-it-GGUF"),
            filename=os.environ.get("HF_FILE", "*Q4_K_M.gguf"),
            n_ctx=n_ctx,
            n_threads=4,
            verbose=False,
            echo=False,
        )
    return _llm_instance


def _estimate_tokens(llm: Any, text: str) -> int:
    if not text:
        return 0
    try:
        return len(llm.tokenize(text.encode("utf-8"), add_bos=False))
    except Exception:
        return max(1, len(text) // 3)


def fit_messages_to_context(
    llm: Any,
    messages: list[dict[str, str]],
    desired_max_tokens: int = 512,
    min_response_tokens: int = 256,
    safety_margin: int = 96,
) -> tuple[list[dict[str, str]], int]:
    """Guarantees prompt_tokens + max_tokens fits inside llm.n_ctx()."""
    try:
        n_ctx = int(llm.n_ctx())
    except Exception:
        n_ctx = int(os.environ.get("LLM_N_CTX", settings.llm_n_ctx))

    max_prompt_budget = max(256, n_ctx - min_response_tokens - safety_margin)

    def total_tokens(msgs: list[dict[str, str]]) -> int:
        # +8 tokens overhead per chat message for role/template markers
        return sum(_estimate_tokens(llm, m.get("content", "")) + 8 for m in msgs)

    trimmed = [dict(m) for m in messages if m.get("content")]
    if not trimmed:
        return [], min(desired_max_tokens, max(128, n_ctx - safety_margin))

    # 1. Drop oldest middle/history messages first (keep system[0] and latest user[-1])
    while len(trimmed) > 2 and total_tokens(trimmed) > max_prompt_budget:
        trimmed.pop(1)

    # 2. If still over budget, truncate system prompt first, then user prompt
    if total_tokens(trimmed) > max_prompt_budget:
        for idx in (0, len(trimmed) - 1):
            if idx >= len(trimmed):
                continue
            excess = total_tokens(trimmed) - max_prompt_budget
            if excess <= 0:
                break
            content = trimmed[idx]["content"]
            # Conservative ~3 chars per token when cutting
            cut_chars = max(0, len(content) - (excess * 3) - 60)
            if cut_chars < len(content):
                trimmed[idx]["content"] = content[: max(120, cut_chars)] + "\n...(truncado)"

    prompt_tokens = total_tokens(trimmed)
    available_for_response = max(128, n_ctx - prompt_tokens - safety_margin)
    effective_max_tokens = min(desired_max_tokens, available_for_response)
    return trimmed, effective_max_tokens


def format_compact_schema(
    schema: list[dict],
    selected_table: str | None = None,
    active_query: str | None = None,
    question: str = "",
    max_tables: int = 6,
    max_cols: int = 18,
    max_chars: int = 1600,
) -> str:
    """Formats DuckDB schema compactly, scoping to the active table/query when known."""
    if not schema:
        return "(nenhuma tabela disponível)"

    # 1. Exact match on selected_table from the active view
    if selected_table:
        sel_lower = selected_table.strip().lower()
        exact = [t for t in schema if t.get("table", "").lower() == sel_lower]
        if exact:
            t = exact[0]
            cols = t.get("columns", [])
            shown = ", ".join(f"{c['name']} ({c['type']})" for c in cols[:max_cols])
            extra = f" ... (+{len(cols) - max_cols})" if len(cols) > max_cols else ""
            line = f"- {t['table']} ({len(cols)} cols): {shown}{extra}"
            return line[:max_chars]

    # 2. Tables referenced in active_query or question
    search_blob = f"{active_query or ''} {question}".lower()
    matched = [
        t for t in schema if t.get("table") and t["table"].lower() in search_blob
    ]
    target_tables = matched[:max_tables] if matched else schema[:max_tables]

    lines: list[str] = []
    used_chars = 0
    for t in target_tables:
        cols = t.get("columns", [])
        shown = ", ".join(c["name"] for c in cols[:max_cols])
        extra = f" (+{len(cols) - max_cols})" if len(cols) > max_cols else ""
        line = f"- {t['table']}: {shown}{extra}"
        if used_chars + len(line) > max_chars and lines:
            break
        lines.append(line)
        used_chars += len(line) + 1

    remaining = len(schema) - len(lines)
    if remaining > 0 and not matched:
        lines.append(f"(+{remaining} outras tabelas disponíveis)")

    return "\n".join(lines)


def local_schema_assistant(question: str, schema: list[dict]) -> str:
    q = question.lower()
    table_names = [t["table"] for t in schema]
    if not table_names:
        return "Nenhuma tabela disponível no momento para o seu usuário."

    if "tabela" in q or "coluna" in q or "esquema" in q or "quais" in q:
        lines = ["**Tabelas disponíveis no repositório:**\n"]
        for t in schema:
            cols = ", ".join(f"`{c['name']}` ({c['type']})" for c in t["columns"][:8])
            extra = " ..." if len(t["columns"]) > 8 else ""
            lines.append(f"- **{t['table']}**: {cols}{extra}")
        return "\n".join(lines)

    target = next((t for t in table_names if t.lower() in q), table_names[0])
    return (
        f"Você pode consultar a tabela **`{target}`** com o seguinte SQL:\n\n"
        f"```sql\nSELECT *\nFROM {target}\nLIMIT 100;\n```"
    )
