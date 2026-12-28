"""Static security validator for Python and R notebook cells.

Detects and blocks malicious or high-risk actions (OS command execution,
network/SSRF probes, sensitive file reads, filesystem destruction, and
Python sandbox-escape dunder tricks) before execution reaches the kernel.
"""

from __future__ import annotations

import ast
import re

_BLOCKED_PY_MODULES = {
    "subprocess",
    "socket",
    "ctypes",
    "pty",
    "fcntl",
    "signal",
    "ftplib",
    "smtplib",
    "telnetlib",
    "paramiko",
    "pickle",
    "marshal",
    "shelve",
    "urllib",
    "requests",
    "httpx",
    "aiohttp",
    "webbrowser",
    "multiprocessing",
    "resource",
    "shutil",
    "os",
    "importlib",
}

_BLOCKED_PY_CALLS = {
    "eval",
    "exec",
    "compile",
    "__import__",
    "breakpoint",
    "input",
}

_BLOCKED_PY_DUNDERS = (
    "__subclasses__",
    "__mro__",
    "__bases__",
    "__globals__",
    "__code__",
    "__getattribute__",
    "__reduce__",
    "__reduce_ex__",
)

_SENSITIVE_PATH_RE = re.compile(
    r"(/etc/|/proc/|/sys/|/root/|/var/run/|\.ssh/|\.env\b|db\.sqlite3|analytics\.duckdb|passwd\b|shadow\b|id_rsa)",
    re.IGNORECASE,
)

_BLOCKED_R_PATTERNS = [
    (re.compile(r"\b(system|system2|shell|shell\.exec)\s*\(", re.IGNORECASE), "Execução de comando do sistema operacional bloqueada em R."),
    (re.compile(r"\b(unlink|file\.remove|file\.rename|file\.copy)\s*\(", re.IGNORECASE), "Operação destrutiva de arquivos bloqueada em R."),
    (re.compile(r"\b(socketConnection|download\.file|curl_fetch|url)\s*\(", re.IGNORECASE), "Acesso de rede externo bloqueado em R."),
    (re.compile(r"\b(dyn\.load|install\.packages|Sys\.setenv|Sys\.unsetenv)\s*\(", re.IGNORECASE), "Alteração de ambiente/bibliotecas do servidor bloqueada em R."),
    (re.compile(r"\bpipe\s*\(", re.IGNORECASE), "Uso de pipe de processo bloqueado em R."),
]


def _strip_r_comments_and_strings(code: str) -> str:
    """Removes R comments (#...) and quoted string literals so printed hints
    (e.g. `cat('install.packages("ggplot2")')`) don't trigger false positives.
    """
    return re.sub(
        r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|#[^\n]*',
        " ",
        code,
    )


def validate_notebook_code(kernel: str, code: str) -> str | None:
    """Returns an error reason string if malicious/unsafe code is detected, else None."""
    if not code or not code.strip():
        return None

    if len(code) > 200_000:
        return "Código da célula excede o limite de segurança (200 KB)."

    if _SENSITIVE_PATH_RE.search(code):
        return "Acesso a caminho ou arquivo sensível do servidor bloqueado."

    # SQL magic cells (`%%sql` / `%load_ext sql`) are validated by duckdb_guard
    # at execution time (SELECT/WITH-only + RBAC + AuditLog), not Python/R AST.
    from views.notebooks.sql_magic import is_sql_magic_cell

    if is_sql_magic_cell(code):
        return None

    if kernel == "r":
        sanitized_r = _strip_r_comments_and_strings(code)
        for pattern, reason in _BLOCKED_R_PATTERNS:
            if pattern.search(sanitized_r):
                return reason
        return None

    # Strip known Jupyter magic headers (%matplotlib, %%time, %%timeit, %whos, etc.)
    # so AST security checks still validate the actual Python body.
    from views.notebooks.magics import strip_magics_for_security

    code = strip_magics_for_security(code)
    if not code.strip():
        return None

    # Python validation: string/dunder checks + AST inspection
    for dunder in _BLOCKED_PY_DUNDERS:
        if dunder in code:
            return f"Padrão potencialmente malicioso bloqueado ({dunder})."

    try:
        tree = ast.parse(code, mode="exec")
    except SyntaxError:
        # Let Python kernel report normal syntax errors naturally
        return None

    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for alias in node.names:
                root_mod = alias.name.split(".")[0]
                if root_mod in _BLOCKED_PY_MODULES:
                    return f"Importação bloqueada por política de segurança: '{root_mod}'."
        elif isinstance(node, ast.ImportFrom):
            mod = (node.module or "").split(".")[0]
            if mod in _BLOCKED_PY_MODULES:
                return f"Importação bloqueada por política de segurança: '{mod}'."
        elif isinstance(node, ast.Call):
            if isinstance(node.func, ast.Name):
                if node.func.id in _BLOCKED_PY_CALLS:
                    return f"Chamada bloqueada por política de segurança: '{node.func.id}()'."
            elif isinstance(node.func, ast.Attribute):
                attr = node.func.attr
                if attr in {"system", "popen", "rmtree", "remove", "unlink", "rmdir"}:
                    return f"Método bloqueado por política de segurança: '.{attr}()'."

    return None

