from dataclasses import dataclass, field
from typing import Any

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
    allowed_modules: set[str] | None = None
    permissions: dict[str, bool] = field(default_factory=dict)
    profile_names: list[str] = field(default_factory=list)

    @property
    def is_global(self) -> bool:
        return self.role in {"admin", "manager_global"}

    def has_module(self, module_path: str) -> bool:
        if self.role == "admin" or self.allowed_modules is None:
            return True
        return module_path in self.allowed_modules or "*" in self.allowed_modules

    def has_permission(self, permission_key: str) -> bool:
        if self.role == "admin":
            return True
        return bool(self.permissions.get(permission_key, False))


async def _fetch_allowed_tables(token: str) -> set[str] | None:
    """Queries `core_django` /api/users/effective_tables/ to verify the user is
    still active and resolve allowed DuckDB tables.
    """
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            resp = await client.get(
                f"{settings.core_django_url}/users/effective_tables/",
                headers={"Authorization": f"Bearer {token}"},
            )
            if resp.status_code in (401, 403):
                raise HTTPException(
                    status_code=status.HTTP_403_FORBIDDEN,
                    detail="Usuário desativado ou sem permissão para realizar ações.",
                )
            if resp.status_code != 200:
                print(
                    f"[AUTH] _fetch_allowed_tables failed: "
                    f"status={resp.status_code} body={resp.text[:200]}"
                )
                return set()
            payload = resp.json()
            if payload.get("is_admin") is True or payload.get("allowed_tables") is None:
                return None
            raw = payload.get("allowed_tables") or []
            return {str(t).strip().lower() for t in raw if str(t).strip()}
    except HTTPException:
        raise
    except Exception as exc:
        print(f"[AUTH] _fetch_allowed_tables error: {exc}")
        return set()


async def _fetch_profile_access(token: str) -> dict[str, Any]:
    """Queries `core_django` /api/access-profiles/my_access/ to resolve the union
    of all active AccessProfiles assigned to the user.
    """
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            resp = await client.get(
                f"{settings.core_django_url}/access-profiles/my_access/",
                headers={"Authorization": f"Bearer {token}"},
            )
            if resp.status_code != 200:
                return {}
            data = resp.json()
            return data if isinstance(data, dict) else {}
    except Exception:
        return {}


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
    # Always verify active status against core_django (blocks disabled users immediately)
    allowed_tables: set[str] | None = await _fetch_allowed_tables(token)
    profile_access = await _fetch_profile_access(token)

    allowed_modules: set[str] | None = None
    profile_perms: dict[str, bool] = {}
    profile_names: list[str] = []

    if profile_access:
        profile_names = [str(n) for n in (profile_access.get("profile_names") or [])]
        raw_mods = profile_access.get("allowed_modules")
        if isinstance(raw_mods, list):
            allowed_modules = {str(m).strip() for m in raw_mods if str(m).strip()}
        raw_perms = profile_access.get("permissions")
        if isinstance(raw_perms, dict):
            profile_perms = {str(k): bool(v) for k, v in raw_perms.items()}

        # Union profile DuckDB tables with existing user effective tables (additive only)
        if profile_access.get("has_profiles"):
            raw_ptables = profile_access.get("allowed_tables")
            if raw_ptables is None:
                allowed_tables = None
            elif isinstance(raw_ptables, list) and allowed_tables is not None:
                allowed_tables = allowed_tables | {
                    str(t).strip().lower() for t in raw_ptables if str(t).strip()
                }

    if role == "admin":
        allowed_tables = None
        allowed_modules = None
    elif role == "manager_global":
        allowed_tables = None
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
        allowed_modules=allowed_modules,
        permissions=profile_perms,
        profile_names=profile_names,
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


def require_module(module_path: str):
    """Reusable FastAPI dependency enforcing module access from AccessProfiles."""

    async def _dep(user: UserContext = Depends(get_current_user)) -> UserContext:
        if not user.has_module(module_path):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Seu perfil não possui acesso ao módulo '{module_path}'.",
            )
        return user

    return _dep


def require_permission(permission_key: str):
    """Reusable FastAPI dependency enforcing an action permission from AccessProfiles."""

    async def _dep(user: UserContext = Depends(get_current_user)) -> UserContext:
        if not user.has_permission(permission_key):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Permissão '{permission_key}' necessária para esta ação.",
            )
        return user

    return _dep
