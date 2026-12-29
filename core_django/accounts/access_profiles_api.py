"""Modular DRF API for Access Profiles (multi-profile RBAC per user).

Each user may be assigned zero, one, or multiple `AccessProfile` records.
Effective access is computed as the **union** of all active assigned profiles:
- Admins / superusers always keep unrestricted access.
- If a non-admin user has **no** active profiles assigned, `allowed_modules` is
  `None` (backward-compatible fallback to the existing role-based AccessPolicy).
"""

from __future__ import annotations

from typing import Any

from rest_framework import permissions, serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.response import Response

from .models import AccessProfile, AuditLog, User

MODULE_CATALOG: list[dict[str, str]] = [
    {"key": "/dashboard", "label": "Dashboard", "group": "Visão Geral"},
    {"key": "/dashboards-list", "label": "Meus Dashboards", "group": "Dashboards & Relatórios"},
    {"key": "/report-builder", "label": "Montar Relatório", "group": "Dashboards & Relatórios"},
    {"key": "/client-reports", "label": "Análises por Cliente", "group": "Dashboards & Relatórios"},
    {"key": "/dashboard-canvas", "label": "Canvas", "group": "Dashboards & Relatórios"},
    {"key": "/visual-analytics", "label": "Visual IA", "group": "IA & Análise"},
    {"key": "/ai-chat", "label": "Chat IA", "group": "IA & Análise"},
    {"key": "/notebooks", "label": "Notebooks", "group": "IA & Análise"},
    {"key": "/forecast", "label": "Forecast LSTM", "group": "IA & Análise"},
    {"key": "/statistical-lab", "label": "Estatística", "group": "IA & Análise"},
    {"key": "/inflation-builder", "label": "Inflação MV", "group": "IA & Análise"},
    {"key": "/analytics-explorer", "label": "Data Lake", "group": "Dados & Integrações"},
    {"key": "/repository", "label": "Repositório", "group": "Dados & Integrações"},
    {"key": "/api-sources", "label": "Fontes API", "group": "Dados & Integrações"},
    {"key": "/data-sync", "label": "Cargas ETL", "group": "Dados & Integrações"},
    {"key": "/accounts", "label": "Contas", "group": "Administração"},
    {"key": "/users", "label": "Usuários", "group": "Administração"},
    {"key": "/admin", "label": "Administração", "group": "Administração"},
    {"key": "/access-profiles", "label": "Perfis de Acesso", "group": "Administração"},
    {"key": "/audit", "label": "Auditoria", "group": "Administração"},
    {"key": "/server-monitor", "label": "Servidor", "group": "Administração"},
    {"key": "/settings", "label": "Configurações", "group": "Sistema"},
]

PERMISSION_CATALOG: list[dict[str, str]] = [
    {"key": "can_edit_dashboards", "label": "Criar e editar dashboards"},
    {"key": "can_edit_reports", "label": "Criar e editar relatórios"},
    {"key": "can_run_notebooks", "label": "Executar notebooks (Python / R)"},
    {"key": "can_schedule_notebooks", "label": "Agendar execução de notebooks"},
    {"key": "can_manage_etl", "label": "Gerenciar cargas ETL"},
    {"key": "can_manage_api_sources", "label": "Gerenciar fontes de API"},
    {"key": "can_view_audit", "label": "Visualizar auditoria"},
    {"key": "can_manage_users", "label": "Gerenciar usuários"},
    {"key": "can_manage_profiles", "label": "Gerenciar perfis de acesso"},
]

_VALID_MODULE_KEYS = {m["key"] for m in MODULE_CATALOG} | {"*"}
_VALID_PERM_KEYS = {p["key"] for p in PERMISSION_CATALOG}


def _is_admin_user(user: User) -> bool:
    return bool(
        user
        and user.is_authenticated
        and (user.is_superuser or getattr(user, "role", "") == "admin")
    )


def resolve_effective_access(user: User) -> dict[str, Any]:
    """Computes the union of all active AccessProfiles assigned to `user`."""
    if _is_admin_user(user):
        return {
            "is_admin": True,
            "has_profiles": True,
            "profile_ids": list(
                user.access_profiles.filter(is_active=True).values_list("id", flat=True)
            ),
            "profile_names": list(
                user.access_profiles.filter(is_active=True).values_list("name", flat=True)
            ),
            "allowed_modules": None,
            "allowed_tables": None,
            "permissions": {k: True for k in _VALID_PERM_KEYS},
        }

    profiles = list(user.access_profiles.filter(is_active=True))
    if not profiles:
        return {
            "is_admin": False,
            "has_profiles": False,
            "profile_ids": [],
            "profile_names": [],
            "allowed_modules": None,
            "allowed_tables": None,
            "permissions": {},
        }

    modules: set[str] = set()
    tables: set[str] = set()
    all_modules = False
    all_tables = False
    merged_perms: dict[str, bool] = {}

    for p in profiles:
        raw_mods = p.allowed_modules if isinstance(p.allowed_modules, list) else []
        for m in raw_mods:
            ms = str(m).strip()
            if ms == "*":
                all_modules = True
            elif ms:
                modules.add(ms)

        raw_tbls = p.allowed_tables if isinstance(p.allowed_tables, list) else []
        for t in raw_tbls:
            ts = str(t).strip().lower()
            if ts == "*":
                all_tables = True
            elif ts:
                tables.add(ts)

        raw_perms = p.permissions if isinstance(p.permissions, dict) else {}
        for k, v in raw_perms.items():
            if k in _VALID_PERM_KEYS and bool(v):
                merged_perms[k] = True

    return {
        "is_admin": False,
        "has_profiles": True,
        "profile_ids": [p.id for p in profiles],
        "profile_names": [p.name for p in profiles],
        "allowed_modules": None if all_modules else sorted(modules),
        "allowed_tables": None if all_tables else sorted(tables),
        "permissions": merged_perms,
    }


def _log_profile_audit(user: User, details: str, path: str, method: str = "POST") -> None:
    AuditLog.objects.create(
        user=user,
        user_email=getattr(user, "email", "") or "",
        method=method,
        path=path[:512],
        event_type="access_profile",
        details=details[:2000],
        status_code=200,
        ip_address="",
    )


class IsAdminOrProfileManager(permissions.BasePermission):
    """Allows admins/superusers or users with `can_manage_profiles` permission."""

    def has_permission(self, request, view) -> bool:
        user = request.user
        if not user or not user.is_authenticated:
            return False
        if _is_admin_user(user):
            return True
        if view.action in {"my_access", "catalog"}:
            return True
        eff = resolve_effective_access(user)
        return bool(eff["permissions"].get("can_manage_profiles"))


class AccessProfileSerializer(serializers.ModelSerializer):
    user_ids = serializers.PrimaryKeyRelatedField(
        source="users",
        queryset=User.objects.all(),
        many=True,
        required=False,
    )
    users_count = serializers.SerializerMethodField()

    class Meta:
        model = AccessProfile
        fields = [
            "id",
            "name",
            "description",
            "is_active",
            "allowed_modules",
            "allowed_tables",
            "permissions",
            "user_ids",
            "users_count",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "users_count", "created_at", "updated_at"]

    def get_users_count(self, obj: AccessProfile) -> int:
        return obj.users.count()

    def validate_allowed_modules(self, value: Any) -> list[str]:
        if not isinstance(value, list):
            raise serializers.ValidationError("allowed_modules deve ser uma lista.")
        cleaned: list[str] = []
        for item in value:
            s = str(item).strip()
            if s and (s in _VALID_MODULE_KEYS or s.startswith("/")):
                if s not in cleaned:
                    cleaned.append(s)
        return cleaned

    def validate_allowed_tables(self, value: Any) -> list[str]:
        if not isinstance(value, list):
            raise serializers.ValidationError("allowed_tables deve ser uma lista.")
        cleaned: list[str] = []
        for item in value:
            s = str(item).strip().lower()
            if s and s not in cleaned:
                cleaned.append(s)
        return cleaned

    def validate_permissions(self, value: Any) -> dict[str, bool]:
        if not isinstance(value, dict):
            raise serializers.ValidationError("permissions deve ser um objeto JSON.")
        return {str(k): bool(v) for k, v in value.items() if str(k) in _VALID_PERM_KEYS}


class AccessProfileViewSet(viewsets.ModelViewSet):
    serializer_class = AccessProfileSerializer
    permission_classes = [IsAdminOrProfileManager]
    queryset = AccessProfile.objects.prefetch_related("users").all()

    def perform_create(self, serializer):
        instance = serializer.save()
        _log_profile_audit(
            self.request.user,
            f"[PROFILE:CREATE | id={instance.id}] '{instance.name}' "
            f"(modules={len(instance.allowed_modules)}, tables={len(instance.allowed_tables)}, "
            f"users={instance.users.count()})",
            "/api/access-profiles/",
            "POST",
        )

    def perform_update(self, serializer):
        instance = serializer.save()
        _log_profile_audit(
            self.request.user,
            f"[PROFILE:UPDATE | id={instance.id}] '{instance.name}' "
            f"(active={instance.is_active}, modules={len(instance.allowed_modules)}, "
            f"tables={len(instance.allowed_tables)}, users={instance.users.count()})",
            f"/api/access-profiles/{instance.id}/",
            "PUT",
        )

    def perform_destroy(self, instance):
        pid, name = instance.id, instance.name
        super().perform_destroy(instance)
        _log_profile_audit(
            self.request.user,
            f"[PROFILE:DELETE | id={pid}] '{name}' removido.",
            f"/api/access-profiles/{pid}/",
            "DELETE",
        )

    @action(detail=False, methods=["get"])
    def catalog(self, request):
        """Returns the catalog of configurable modules and permissions."""
        return Response(
            {
                "modules": MODULE_CATALOG,
                "permissions": PERMISSION_CATALOG,
            }
        )

    @action(detail=False, methods=["get"])
    def my_access(self, request):
        """Returns the authenticated user's merged effective access."""
        return Response(resolve_effective_access(request.user))

    @action(detail=True, methods=["post"])
    def assign_users(self, request, pk=None):
        """Replaces the list of users assigned to this profile."""
        profile = self.get_object()
        raw_ids = request.data.get("user_ids", [])
        if not isinstance(raw_ids, list):
            return Response(
                {"detail": "user_ids deve ser uma lista."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        users = User.objects.filter(id__in=raw_ids)
        profile.users.set(users)
        _log_profile_audit(
            request.user,
            f"[PROFILE:ASSIGN_USERS | id={profile.id}] '{profile.name}' -> {users.count()} usuários.",
            f"/api/access-profiles/{profile.id}/assign_users/",
            "POST",
        )
        return Response(self.get_serializer(profile).data)

    @action(detail=False, methods=["post"])
    def set_user_profiles(self, request):
        """Assigns multiple profiles to a single user."""
        user_id = request.data.get("user_id")
        profile_ids = request.data.get("profile_ids", [])
        if not user_id or not isinstance(profile_ids, list):
            return Response(
                {"detail": "Informe user_id e profile_ids (lista)."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        try:
            target_user = User.objects.get(pk=user_id)
        except User.DoesNotExist:
            return Response(
                {"detail": "Usuário não encontrado."},
                status=status.HTTP_404_NOT_FOUND,
            )
        profiles = AccessProfile.objects.filter(id__in=profile_ids)
        target_user.access_profiles.set(profiles)
        _log_profile_audit(
            request.user,
            f"[USER:SET_PROFILES | user={target_user.id}] -> {profiles.count()} perfis atribuídos.",
            "/api/access-profiles/set_user_profiles/",
            "POST",
        )
        return Response(
            {
                "user_id": target_user.id,
                "profile_ids": list(profiles.values_list("id", flat=True)),
                "effective_access": resolve_effective_access(target_user),
            }
        )

    @action(detail=False, methods=["get"])
    def users_without_profile(self, request):
        """Returns non-admin users who have zero active AccessProfiles assigned."""
        qs = (
            User.objects.exclude(role="admin")
            .exclude(is_superuser=True)
            .exclude(access_profiles__is_active=True)
            .distinct()
            .order_by("email")
        )
        users = [
            {
                "id": u.id,
                "username": u.username,
                "email": u.email,
                "role": getattr(u, "role", "viewer"),
                "is_active": u.is_active,
            }
            for u in qs
        ]
        return Response({"count": len(users), "users": users})

