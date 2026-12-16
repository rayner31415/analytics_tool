import ipaddress
import json
import socket
from typing import Any
from urllib.parse import urlparse

import httpx

MAX_RESPONSE_BYTES = 10 * 1024 * 1024  # 10 MB hard cap
DEFAULT_TIMEOUT_SECONDS = 15.0
MAX_ALLOWED_ROWS = 10000

_FORBIDDEN_HOSTS = {"localhost", "localhost.localdomain", "metadata.google.internal"}
_FORBIDDEN_HEADERS = {
    "host",
    "cookie",
    "set-cookie",
    "content-length",
    "transfer-encoding",
    "connection",
    "upgrade",
    "x-forwarded-for",
    "x-real-ip",
    "forwarded",
    "proxy-authorization",
}


def validate_external_url(url: str, endpoint_type: str = "get") -> str:
    """Validates URL scheme and blocks SSRF targets (private/loopback/link-local IPs)."""
    cleaned = (url or "").strip()
    if not cleaned:
        raise ValueError("A URL do endpoint é obrigatória.")

    parsed = urlparse(cleaned)
    allowed_schemes = {"ws", "wss"} if endpoint_type == "websocket" else {"http", "https"}
    if parsed.scheme.lower() not in allowed_schemes:
        expected = "ws:// ou wss://" if endpoint_type == "websocket" else "http:// ou https://"
        raise ValueError(f"Esquema inválido para {endpoint_type}. Use {expected}.")

    hostname = (parsed.hostname or "").strip().lower()
    if not hostname:
        raise ValueError("URL inválida: hostname ausente.")

    if (
        hostname in _FORBIDDEN_HOSTS
        or hostname.endswith(".local")
        or hostname.endswith(".internal")
    ):
        raise ValueError("Acesso a endereços internos/locais bloqueado por segurança (SSRF).")

    # Resolve DNS and verify all resulting IPs are globally routable public addresses
    port = parsed.port or (443 if parsed.scheme.lower() in {"https", "wss"} else 80)
    try:
        addr_infos = socket.getaddrinfo(hostname, port, type=socket.SOCK_STREAM)
    except socket.gaierror as exc:
        raise ValueError(f"Não foi possível resolver o host '{hostname}': {exc}") from exc

    if not addr_infos:
        raise ValueError(f"Nenhum endereço IP encontrado para '{hostname}'.")

    for info in addr_infos:
        ip_str = info[4][0]
        ip_obj = ipaddress.ip_address(ip_str)
        if (
            ip_obj.is_private
            or ip_obj.is_loopback
            or ip_obj.is_link_local
            or ip_obj.is_multicast
            or ip_obj.is_reserved
            or ip_obj.is_unspecified
        ):
            raise ValueError(
                f"Endereço bloqueado por política anti-SSRF (IP não público: {ip_str})."
            )

    return cleaned


def sanitize_headers(raw_headers: dict[str, Any] | None) -> dict[str, str]:
    """Strips forbidden headers and blocks CRLF header injection."""
    clean: dict[str, str] = {}
    if not isinstance(raw_headers, dict):
        return clean
    for k, v in raw_headers.items():
        key = str(k).strip()
        val = str(v).strip()
        if not key or "\r" in key or "\n" in key or "\r" in val or "\n" in val:
            continue
        if key.lower() in _FORBIDDEN_HEADERS:
            continue
        clean[key] = val
    return clean


def _flatten_dict(obj: dict[str, Any], prefix: str = "") -> dict[str, Any]:
    flat: dict[str, Any] = {}
    for k, v in obj.items():
        key = f"{prefix}.{k}" if prefix else str(k)
        if isinstance(v, dict):
            flat.update(_flatten_dict(v, key))
        elif isinstance(v, list):
            flat[key] = json.dumps(v, ensure_ascii=False)
        else:
            flat[key] = v
    return flat


def extract_and_flatten_rows(
    payload: Any,
    data_path: str = "",
    max_rows: int = 2000,
) -> tuple[list[dict[str, Any]], bool]:
    """Extracts a list of tabular records from arbitrary JSON and flattens nested objects."""
    cap = max(1, min(int(max_rows or 2000), MAX_ALLOWED_ROWS))
    target = payload

    if data_path and data_path.strip():
        for part in data_path.strip().split("."):
            if isinstance(target, dict) and part in target:
                target = target[part]
            else:
                target = []
                break
    elif isinstance(target, dict):
        # Auto-detect common envelope keys if no explicit path was provided
        for common_key in ("results", "data", "items", "records", "rows", "entries"):
            if isinstance(target.get(common_key), list):
                target = target[common_key]
                break

    if isinstance(target, dict):
        rows_raw = [target]
    elif isinstance(target, list):
        rows_raw = target
    else:
        rows_raw = [{"value": target}] if target is not None else []

    truncated = len(rows_raw) > cap
    sliced = rows_raw[:cap]

    rows: list[dict[str, Any]] = []
    for item in sliced:
        if isinstance(item, dict):
            rows.append(_flatten_dict(item))
        else:
            rows.append({"value": item})

    return rows, truncated


def fetch_get_endpoint(
    *,
    url: str,
    auth_type: str = "none",
    auth_header_name: str = "Authorization",
    auth_secret: str = "",
    custom_headers: dict[str, Any] | None = None,
    query_params: dict[str, Any] | None = None,
    data_path: str = "",
    max_rows: int = 2000,
) -> dict[str, Any]:
    """Performs a secure, SSRF-validated, size-limited HTTP GET request."""
    safe_url = validate_external_url(url, "get")
    headers = sanitize_headers(custom_headers)
    headers.setdefault("Accept", "application/json")
    headers.setdefault("User-Agent", "AnalyticsTool-APIProxy/1.0")

    secret = (auth_secret or "").strip()
    if secret and auth_type != "none":
        if auth_type == "bearer":
            headers["Authorization"] = (
                secret if secret.lower().startswith("bearer ") else f"Bearer {secret}"
            )
        elif auth_type == "basic":
            headers["Authorization"] = (
                secret if secret.lower().startswith("basic ") else f"Basic {secret}"
            )
        elif auth_type == "api_key":
            hname = (auth_header_name or "X-API-Key").strip()
            if hname.lower() not in _FORBIDDEN_HEADERS and "\r" not in hname and "\n" not in hname:
                headers[hname] = secret

    params = {
        str(k): str(v)
        for k, v in (query_params or {}).items()
        if str(k).strip()
    }

    chunks: list[bytes] = []
    total_bytes = 0
    with httpx.Client(
        timeout=DEFAULT_TIMEOUT_SECONDS,
        follow_redirects=False,
    ) as client:
        with client.stream("GET", safe_url, headers=headers, params=params) as resp:
            if resp.status_code in {301, 302, 303, 307, 308}:
                raise ValueError(
                    "Redirecionamentos automáticos são bloqueados por segurança (anti-SSRF). Informe a URL final."
                )
            for chunk in resp.iter_bytes():
                total_bytes += len(chunk)
                if total_bytes > MAX_RESPONSE_BYTES:
                    raise ValueError(
                        "Resposta excedeu o limite máximo de segurança (10 MB)."
                    )
                chunks.append(chunk)
            status_code = resp.status_code

    raw_body = b"".join(chunks)
    if status_code >= 400:
        preview = raw_body.decode("utf-8", errors="replace")[:300]
        raise ValueError(f"API externa retornou HTTP {status_code}: {preview}")

    try:
        payload = json.loads(raw_body.decode("utf-8"))
    except Exception as exc:
        raise ValueError(f"A resposta da API não é um JSON válido: {exc}") from exc

    rows, truncated = extract_and_flatten_rows(
        payload,
        data_path=data_path,
        max_rows=max_rows,
    )
    return {
        "status_code": status_code,
        "row_count": len(rows),
        "truncated": truncated,
        "rows": rows,
    }

