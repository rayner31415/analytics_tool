from dataclasses import dataclass, field
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
import httpx
import jwt

from config import settings

bearer_scheme = HTTPBearer(auto_error=False)


@dataclass
class UserContext:
    user_id: int
    username: str
    email: str
    role: str
    country_id: int | None = None
    agency_id: int | None = None
    allowed_client_ids: list[int] = field(default_factory=list)
    allowed_tables: set[str] | None = None

    @property
    def is_global(self) -> bool:
        return self.role in {"admin", "manager_global"}


async def _fetch_allowed_tables(token: str) -> set[str] | None:
    """Queries `core_django` /api/users/effective_tables/ to resolve allowed DuckDB tables."""
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            resp = await client.get(
                f"{settings.core_django_url}/users/effective_tables/",
                headers={"Authorization": f"Bearer {token}"},
            )
            if resp.status_code != 200:
                return set()
            payload = resp.json()
            if payload.get("is_admin") is True or payload.get("allowed_tables") is None:
                return None
            raw = payload.get("allowed_tables") or []
            return {str(t).strip().lower() for t in raw if str(t).strip()}
    except Exception:
        return set()


async def _fetch_allowed_clients(token: str) -> list[int]:
    """Queries `core_django` /api/clients/ to resolve client IDs visible to this user."""
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            resp = await client.get(
                f"{settings.core_django_url}/clients/",
                headers={"Authorization": f"Bearer {token}"},
            )
            if resp.status_code != 200:
                return []
            payload = resp.json()
            items = payload.get("results", payload) if isinstance(payload, dict) else payload
            return [int(item["id"]) for item in items if "id" in item]
    except Exception:
        return []


async def decode_user_from_token(token: str) -> UserContext:
    try:
        payload = jwt.decode(
            token,
            settings.django_secret_key,
            algorithms=[settings.jwt_algorithm],
        )
    except jwt.PyJWTError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=f"Token JWT inválido: {exc}",
        ) from exc

    role = payload.get("role", "analyst")
    allowed_clients: list[int] = []
    allowed_tables: set[str] | None = None
    if role != "admin":
        allowed_tables = await _fetch_allowed_tables(token)
    if role not in {"admin", "manager_global"}:
        allowed_clients = await _fetch_allowed_clients(token)

    return UserContext(
        user_id=int(payload.get("user_id", 0)),
        username=payload.get("username", ""),
        email=payload.get("email", ""),
        role=role,
        country_id=payload.get("country_id"),
        agency_id=payload.get("agency_id"),
        allowed_client_ids=allowed_clients,
        allowed_tables=allowed_tables,
    )


async def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
) -> UserContext:
    if credentials is None or not credentials.credentials:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Credenciais JWT não fornecidas.",
        )
    return await decode_user_from_token(credentials.credentials)

