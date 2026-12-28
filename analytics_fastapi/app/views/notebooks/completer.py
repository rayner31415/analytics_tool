"""Contextual VS Code-style autocomplete engine for Python and R notebook cells.

Inspects:
- Live Python kernel namespace (variables, modules, functions, DataFrame columns/methods)
- Authorized DuckDB tables inside `query_duckdb('...')`
- R objects, DataFrame `$` columns, common tidyverse/stats/ggplot2 functions, and keywords
"""

from __future__ import annotations

import builtins
import keyword
import re
from typing import Any

_R_KEYWORDS = [
    "function", "if", "else", "for", "while", "repeat", "in", "next", "break",
    "return", "TRUE", "FALSE", "NULL", "NA", "NaN", "Inf", "library", "require",
]

_R_COMMON_FUNCS = [
    ("read.csv", "function", "Carrega CSV para data.frame"),
    ("write.csv", "function", "Salva data.frame em CSV"),
    ("view_table", "function", "Exibe data.frame no Perspective Viewer"),
    ("display", "function", "Exibe data.frame no Perspective Viewer"),
    ("list_tables", "function", "Lista tabelas autorizadas do DuckDB"),
    ("query_duckdb", "function", "Executa consulta SELECT/WITH segura no DuckDB"),
    ("head", "function", "Primeiras linhas"),
    ("tail", "function", "Últimas linhas"),
    ("summary", "function", "Resumo estatístico"),
    ("str", "function", "Estrutura do objeto"),
    ("nrow", "function", "Número de linhas"),
    ("ncol", "function", "Número de colunas"),
    ("names", "function", "Nomes das colunas"),
    ("colnames", "function", "Nomes das colunas"),
    ("aggregate", "function", "Agregação por grupo"),
    ("merge", "function", "Join entre data.frames"),
    ("order", "function", "Índices ordenados"),
    ("subset", "function", "Filtra linhas/colunas"),
    ("na.omit", "function", "Remove linhas com NA"),
    ("mean", "function", "Média"),
    ("median", "function", "Mediana"),
    ("sum", "function", "Soma"),
    ("sd", "function", "Desvio padrão"),
    ("var", "function", "Variância"),
    ("quantile", "function", "Quantis"),
    ("lm", "function", "Regressão linear"),
    ("glm", "function", "Modelo linear generalizado"),
    ("aov", "function", "Análise de variância (ANOVA)"),
    ("t.test", "function", "Teste t de Student"),
    ("cor", "function", "Correlação"),
    ("cor.test", "function", "Teste de correlação"),
    ("fitted", "function", "Valores ajustados"),
    ("residuals", "function", "Resíduos do modelo"),
    ("predict", "function", "Previsão do modelo"),
    ("plot", "function", "Gráfico base R"),
    ("barplot", "function", "Gráfico de barras"),
    ("hist", "function", "Histograma"),
    ("boxplot", "function", "Boxplot"),
    ("density", "function", "Estimativa KDE"),
    ("lines", "function", "Adiciona linhas ao gráfico"),
    ("abline", "function", "Adiciona reta de referência"),
    ("par", "function", "Parâmetros gráficos (mfrow, mar)"),
    ("legend", "function", "Legenda do gráfico"),
    ("ggplot", "function", "ggplot2::ggplot"),
    ("aes", "function", "Mapeamento estético ggplot2"),
    ("geom_col", "function", "Barras ggplot2"),
    ("geom_bar", "function", "Contagem em barras ggplot2"),
    ("geom_point", "function", "Dispersão ggplot2"),
    ("geom_line", "function", "Linha ggplot2"),
    ("geom_histogram", "function", "Histograma ggplot2"),
    ("coord_flip", "function", "Inverte eixos ggplot2"),
    ("theme_minimal", "function", "Tema limpo ggplot2"),
    ("dplyr::filter", "function", "Filtra linhas"),
    ("dplyr::select", "function", "Seleciona colunas"),
    ("dplyr::mutate", "function", "Cria/transforma colunas"),
    ("dplyr::group_by", "function", "Agrupa dados"),
    ("dplyr::summarise", "function", "Resume por grupo"),
    ("dplyr::arrange", "function", "Ordena linhas"),
    ("tidyr::pivot_longer", "function", "Formato largo -> longo"),
    ("tidyr::pivot_wider", "function", "Formato longo -> largo"),
]


def _item(label: str, item_type: str = "variable", detail: str = "", boost: int = 0) -> dict[str, Any]:
    return {
        "label": label,
        "type": item_type,
        "detail": detail,
        "boost": boost,
    }


def _classify_py_obj(obj: Any) -> tuple[str, str]:
    type_name = type(obj).__name__
    if callable(obj):
        if isinstance(obj, type):
            return "class", f"class {type_name}"
        return "function", "function"
    if type_name == "module":
        return "namespace", "module"
    if type_name == "DataFrame":
        try:
            return "variable", f"DataFrame {obj.shape[0]}×{obj.shape[1]}"
        except Exception:
            return "variable", "DataFrame"
    if type_name == "Series":
        return "variable", f"Series ({len(obj)})"
    return "variable", type_name


def complete_python(
    code: str,
    cursor_pos: int,
    namespace: dict[str, Any],
    table_names: list[str] | None = None,
) -> dict[str, Any]:
    """Computes contextual completions for Python at `cursor_pos`."""
    pos = max(0, min(cursor_pos, len(code)))
    before = code[:pos]
    items: list[dict[str, Any]] = []

    # 1. Inside query_duckdb("...") -> suggest authorized DuckDB tables
    m_sql = re.search(r'query_duckdb\s*\(\s*[\'"][^\'"]*?([A-Za-z0-9_]*)$', before)
    if m_sql and table_names:
        prefix = m_sql.group(1).lower()
        start = pos - len(m_sql.group(1))
        for tbl in table_names:
            if not prefix or prefix in tbl.lower():
                items.append(_item(tbl, "text", "DuckDB table", boost=90))
        return {"from": start, "items": items[:60]}

    # 2. DataFrame column subscript: df['col... or df["col...
    m_col = re.search(r"([A-Za-z_][A-Za-z0-9_]*)\[\s*['\"]([^'\"]*)$", before)
    if m_col:
        var_name, prefix = m_col.group(1), m_col.group(2).lower()
        obj = namespace.get(var_name)
        if obj is not None and hasattr(obj, "columns"):
            start = pos - len(m_col.group(2))
            for col in obj.columns:
                col_s = str(col)
                if not prefix or prefix in col_s.lower():
                    dtype_s = ""
                    try:
                        dtype_s = str(obj[col].dtype)
                    except Exception:
                        pass
                    items.append(_item(col_s, "property", f"column ({dtype_s})", boost=95))
            return {"from": start, "items": items[:80]}

    # 3. Attribute access: obj.attr_prefix
    m_dot = re.search(r"([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*)\.([A-Za-z0-9_]*)$", before)
    if m_dot:
        expr, prefix = m_dot.group(1), m_dot.group(2).lower()
        start = pos - len(m_dot.group(2))
        parts = expr.split(".")
        obj = namespace.get(parts[0])
        for p in parts[1:]:
            if obj is None:
                break
            obj = getattr(obj, p, None)

        if obj is not None:
            # Suggest DataFrame columns first for attribute access too (df.total_price)
            if hasattr(obj, "columns"):
                try:
                    for col in obj.columns:
                        col_s = str(col)
                        if not prefix or prefix in col_s.lower():
                            items.append(_item(col_s, "property", "column", boost=90))
                except Exception:
                    pass
            try:
                for attr in sorted(dir(obj)):
                    if attr.startswith("_") and not prefix.startswith("_"):
                        continue
                    if prefix and not attr.lower().startswith(prefix):
                        continue
                    try:
                        val = getattr(obj, attr)
                        itype, detail = _classify_py_obj(val)
                    except Exception:
                        itype, detail = "property", ""
                    items.append(_item(attr, itype, detail, boost=50))
            except Exception:
                pass
            return {"from": start, "items": items[:80]}

    # 4. General identifier completion (live session + locals parsed from code + builtins + keywords)
    m_id = re.search(r"([A-Za-z_][A-Za-z0-9_]*)$", before)
    prefix = m_id.group(1).lower() if m_id else ""
    start = pos - len(prefix)

    seen: set[str] = set()

    for name, val in sorted(namespace.items()):
        if name.startswith("__") and not prefix.startswith("__"):
            continue
        if prefix and not name.lower().startswith(prefix):
            continue
        itype, detail = _classify_py_obj(val)
        items.append(_item(name, itype, detail, boost=90))
        seen.add(name)

    # Also include variables assigned inside the current cell before typing
    for assigned in re.findall(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=", code, re.MULTILINE):
        if assigned in seen:
            continue
        if prefix and not assigned.lower().startswith(prefix):
            continue
        items.append(_item(assigned, "variable", "local", boost=80))
        seen.add(assigned)

    for bname in sorted(dir(builtins)):
        if bname.startswith("_") or bname in seen:
            continue
        if prefix and not bname.lower().startswith(prefix):
            continue
        items.append(_item(bname, "function", "builtin", boost=30))
        seen.add(bname)

    for kw in keyword.kwlist:
        if kw in seen:
            continue
        if prefix and not kw.lower().startswith(prefix):
            continue
        items.append(_item(kw, "keyword", "keyword", boost=20))
        seen.add(kw)

    return {"from": start, "items": items[:80]}


def complete_r(
    code: str,
    cursor_pos: int,
    df_columns: dict[str, list[str]] | None = None,
    symbols: list[str] | None = None,
) -> dict[str, Any]:
    """Computes contextual completions for R at `cursor_pos`."""
    pos = max(0, min(cursor_pos, len(code)))
    before = code[:pos]
    items: list[dict[str, Any]] = []

    # 1. R data.frame column access: df$col
    m_dollar = re.search(r"([A-Za-z_.][A-Za-z0-9_.]*)\$([A-Za-z0-9_.]*)$", before)
    if m_dollar and df_columns:
        df_name, prefix = m_dollar.group(1), m_dollar.group(2).lower()
        start = pos - len(m_dollar.group(2))
        for col in df_columns.get(df_name, []):
            if not prefix or prefix in col.lower():
                items.append(_item(col, "property", f"{df_name} column", boost=95))
        return {"from": start, "items": items[:80]}

    # 2. General identifier completion
    m_id = re.search(r"([A-Za-z_.][A-Za-z0-9_.]*)$", before)
    prefix = m_id.group(1).lower() if m_id else ""
    start = pos - len(prefix)
    seen: set[str] = set()

    for sym in (symbols or []):
        if prefix and not sym.lower().startswith(prefix):
            continue
        items.append(_item(sym, "variable", "R session", boost=90))
        seen.add(sym)

    for assigned in re.findall(r"([A-Za-z_.][A-Za-z0-9_.]*)\s*(?:<-|=)", code):
        if assigned in seen or assigned in _R_KEYWORDS:
            continue
        if prefix and not assigned.lower().startswith(prefix):
            continue
        items.append(_item(assigned, "variable", "local", boost=80))
        seen.add(assigned)

    for fname, ftype, fdetail in _R_COMMON_FUNCS:
        if fname in seen:
            continue
        if prefix and not fname.lower().startswith(prefix):
            continue
        items.append(_item(fname, ftype, fdetail, boost=50))
        seen.add(fname)

    for kw in _R_KEYWORDS:
        if kw in seen:
            continue
        if prefix and not kw.lower().startswith(prefix):
            continue
        items.append(_item(kw, "keyword", "keyword", boost=20))
        seen.add(kw)

    return {"from": start, "items": items[:80]}

