"""Parser and safe parameter binder for Jupyter-style SQL cell magics
(`%%sql` and `%load_ext sql`).

Allows users in both Python and R Notebook Studio cells to write raw SQL
directly (switching the CodeMirror editor context to SQL on the frontend),
reference session variables via ``:var_name`` (or ``{{var_name}}``) bound
safely as DuckDB prepared parameters (`?`), use dynamic date macros
(``{{today}}``, ``{{yesterday}}``, ``{{days_ago:30}}``, ``{{month_start}}``,
``{{year_start}}``, ``{{now}}``), and store the resulting DataFrame in the
session namespace.
"""

from __future__ import annotations

import keyword
import math
import re
from dataclasses import dataclass
from typing import Any, Literal

from views.data_sync.query_params import resolve_macros

_LOAD_EXT_SQL_RE = re.compile(r"^\s*%load_ext\s+sql\s*$", re.IGNORECASE)
_SQL_MAGIC_HEADER_RE = re.compile(
    r"^\s*%%sql(?:\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?:<<)?|\s+<<\s+([A-Za-z_][A-Za-z0-9_]*))?\s*$",
    re.IGNORECASE,
)
_SAFE_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")

# Tokenizes SQL so we only rewrite :param / {{param}} outside string literals,
# quoted identifiers, SQL comments, and PostgreSQL/DuckDB `::type` casts.
_SQL_TOKEN_RE = re.compile(
    r"""
    '(?:''|[^'])*'            | # single-quoted string literal
    "(?:""|[^"])*"            | # double-quoted identifier
    --[^\n]*                  | # line comment
    /\*[\s\S]*?\*/            | # block comment
    ::                        | # cast operator (do not match second colon)
    (?<![A-Za-z0-9_:]):([A-Za-z_][A-Za-z0-9_]*) | # :param_name
    \{\{\s*([A-Za-z_][A-Za-z0-9_]*)\s*\}\}        # {{param_name}}
    """,
    re.VERBOSE,
)

DEFAULT_SQL_VAR = "_sql_df"


@dataclass(frozen=True)
class SqlMagicCommand:
    """Parsed SQL magic instruction from a notebook cell."""

    kind: Literal["load_ext", "sql"]
    var_name: str | None = None
    sql: str = ""
    remainder: str = ""


def _validate_target_var(name: str | None, kernel: str) -> str:
    if not name:
        return DEFAULT_SQL_VAR
    cleaned = name.strip()
    if not _SAFE_IDENT_RE.match(cleaned) or cleaned.startswith("__"):
        raise ValueError(
            f"Nome de variável inválido para %%sql: '{cleaned}'."
        )
    if kernel == "python" and keyword.iskeyword(cleaned):
        raise ValueError(
            f"'{cleaned}' é uma palavra reservada do Python e não pode ser usada em %%sql."
        )
    return cleaned


def is_sql_magic_cell(code: str) -> bool:
    """Returns True if the first non-empty line is `%%sql` or `%load_ext sql`."""
    if not code:
        return False
    for line in code.splitlines():
        stripped = line.strip()
        if not stripped:
            continue
        return bool(
            _SQL_MAGIC_HEADER_RE.match(stripped)
            or _LOAD_EXT_SQL_RE.match(stripped)
        )
    return False


def parse_sql_magic(code: str, kernel: str = "python") -> SqlMagicCommand | None:
    """Parses `%%sql [var_name]` or `%load_ext sql` from the start of a cell.

    Returns None when the cell is regular Python or R code.
    """
    if not code:
        return None

    lines = code.splitlines()
    first_idx: int | None = None
    for idx, line in enumerate(lines):
        if line.strip():
            first_idx = idx
            break

    if first_idx is None:
        return None

    first_line = lines[first_idx].strip()

    if _LOAD_EXT_SQL_RE.match(first_line):
        remainder = "\n".join(lines[first_idx + 1 :]).strip()
        return SqlMagicCommand(kind="load_ext", remainder=remainder)

    match = _SQL_MAGIC_HEADER_RE.match(first_line)
    if match:
        raw_var = match.group(1) or match.group(2)
        target_var = _validate_target_var(raw_var, kernel)
        sql_body = "\n".join(lines[first_idx + 1 :]).strip()
        return SqlMagicCommand(kind="sql", var_name=target_var, sql=sql_body)

    return None


def _to_duckdb_param(val: Any) -> Any:
    """Converts numpy/pandas scalars and NaN/inf to DuckDB-safe Python values."""
    if val is None:
        return None
    if isinstance(val, float) and (math.isnan(val) or math.isinf(val)):
        return None
    if hasattr(val, "item") and callable(val.item):
        try:
            return _to_duckdb_param(val.item())
        except Exception:
            pass
    if hasattr(val, "tolist") and callable(val.tolist) and not isinstance(
        val, (str, bytes, dict, list, tuple, set)
    ):
        try:
            converted = val.tolist()
            if isinstance(converted, list):
                return [_to_duckdb_param(x) for x in converted]
            return _to_duckdb_param(converted)
        except Exception:
            pass
    return val


def extract_sql_param_names(sql: str) -> list[str]:
    """Returns unique ``:param`` / ``{{param}}`` names referenced in SQL
    (after resolving built-in date macros and ignoring strings/comments/casts).
    """
    if not sql:
        return []
    macro_resolved = resolve_macros(sql)
    names: list[str] = []
    seen: set[str] = set()
    for match in _SQL_TOKEN_RE.finditer(macro_resolved):
        name = match.group(1) or match.group(2)
        if name and name not in seen:
            seen.add(name)
            names.append(name)
    return names


def bind_sql_params(sql: str, namespace: dict[str, Any]) -> tuple[str, list[Any]]:
    """Resolves date macros and binds ``:var_name`` / ``{{var_name}}`` from
    ``namespace`` into DuckDB positional ``?`` parameters.

    Lists, tuples, and sets expand to ``?, ?, ?`` so ``WHERE col IN (:lista)``
    works naturally with Python/R arrays and DuckDB prepared execution.
    """
    macro_resolved = resolve_macros(sql)
    bound_params: list[Any] = []

    def _replace(match: re.Match[str]) -> str:
        name = match.group(1) or match.group(2)
        if not name:
            # Literal string, identifier, comment, or `::` cast — leave untouched.
            return match.group(0)
        if name not in namespace:
            raise ValueError(
                f"Parâmetro ':{name}' não encontrado na sessão. "
                f"Defina a variável '{name}' em uma célula anterior."
            )
        raw_val = namespace[name]
        if isinstance(raw_val, (list, tuple, set)):
            items = [_to_duckdb_param(x) for x in raw_val]
            if not items:
                bound_params.append(None)
                return "?"
            bound_params.extend(items)
            return ", ".join(["?"] * len(items))
        if hasattr(raw_val, "tolist") and callable(raw_val.tolist) and not isinstance(
            raw_val, (str, bytes, dict)
        ):
            converted = raw_val.tolist()
            if isinstance(converted, list):
                items = [_to_duckdb_param(x) for x in converted]
                if not items:
                    bound_params.append(None)
                    return "?"
                bound_params.extend(items)
                return ", ".join(["?"] * len(items))
        bound_params.append(_to_duckdb_param(raw_val))
        return "?"

    bound_sql = _SQL_TOKEN_RE.sub(_replace, macro_resolved)
    return bound_sql, bound_params
