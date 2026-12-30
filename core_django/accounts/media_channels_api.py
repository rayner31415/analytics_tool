"""Modular DRF API for Media Channels (`MediaChannel`).

Each media channel defines which DuckDB tables are aggregated to build its
summary dashboard on the main Dashboards view.
"""

from __future__ import annotations

import re

from rest_framework import permissions, serializers, viewsets

from .models import AuditLog, MediaChannel, User


def _is_admin_user(user: User) -> bool:
    return bool(
        user
        and user.is_authenticated
        and (user.is_superuser or getattr(user, "role", "") == "admin")
    )


def _normalize_tables(value) -> list[str]:
    if value is None:
        return []
    if not isinstance(value, list):
        raise serializers.ValidationError("source_tables deve ser uma lista de nomes de tabelas.")
    cleaned: list[str] = []
    seen: set[str] = set()
    for raw in value:
        name = str(raw).strip()
        if not name:
            continue
        if not re.match(r"^[A-Za-z_][A-Za-z0-9_]*$", name):
            raise serializers.ValidationError(f"Nome de tabela inválido: {name}")
        lower = name.lower()
        if lower not in seen:
            seen.add(lower)
            cleaned.append(name)
    return cleaned


class MediaChannelSerializer(serializers.ModelSerializer):
    source_tables = serializers.ListField(
        child=serializers.CharField(),
        required=False,
        default=list,
    )
    analytics_config = serializers.JSONField(required=False, default=dict)

    class Meta:
        model = MediaChannel
        fields = [
            "id",
            "name",
            "code",
            "description",
            "color_hex",
            "icon_name",
            "source_tables",
            "analytics_config",
            "is_active",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "created_at", "updated_at"]

    def validate_code(self, value: str) -> str:
        code = value.strip().lower()
        if not re.match(r"^[a-z0-9_-]+$", code):
            raise serializers.ValidationError(
                "O código deve conter apenas letras minúsculas, números, '-' ou '_'."
            )
        return code

    def validate_color_hex(self, value: str) -> str:
        c = (value or "").strip()
        if not re.match(r"^#[0-9A-Fa-f]{6}$", c):
            return "#6366F1"
        return c.upper()

    def validate_source_tables(self, value):
        return _normalize_tables(value)

    def validate_analytics_config(self, value):
        if value is None:
            return {}
        if not isinstance(value, dict):
            raise serializers.ValidationError("analytics_config deve ser um objeto JSON.")
        return value


class IsAdminOrReadOnly(permissions.BasePermission):
    def has_permission(self, request, view) -> bool:
        if not request.user or not request.user.is_authenticated:
            return False
        if request.method in permissions.SAFE_METHODS:
            return True
        return _is_admin_user(request.user)


class MediaChannelViewSet(viewsets.ModelViewSet):
    """CRUD for Media Channels. Authenticated users can list/read; admins manage."""

    serializer_class = MediaChannelSerializer
    permission_classes = [IsAdminOrReadOnly]

    def get_queryset(self):
        qs = MediaChannel.objects.all().order_by("name")
        active = self.request.query_params.get("active")
        if active is not None:
            if active.lower() in ("true", "1", "yes"):
                qs = qs.filter(is_active=True)
            elif active.lower() in ("false", "0", "no"):
                qs = qs.filter(is_active=False)
        search = (self.request.query_params.get("search") or "").strip()
        if search:
            qs = qs.filter(name__icontains=search) | qs.filter(code__icontains=search)
        return qs

    def _audit(self, event_type: str, instance: MediaChannel) -> None:
        user = self.request.user if self.request.user.is_authenticated else None
        AuditLog.objects.create(
            user=user,
            user_email=getattr(user, "email", "") or "",
            event_type=event_type,
            method=self.request.method or "",
            path=self.request.path or "",
            status_code=200,
            details=(
                f"Meio de mídia '{instance.name}' ({instance.code}) | "
                f"tabelas={instance.source_tables}"
            )[:1800],
        )

    def perform_create(self, serializer):
        instance = serializer.save()
        self._audit("media_channel_create", instance)

    def perform_update(self, serializer):
        instance = serializer.save()
        self._audit("media_channel_update", instance)

    def perform_destroy(self, instance):
        self._audit("media_channel_delete", instance)
        instance.delete()

