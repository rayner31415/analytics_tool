"""Modular DRF API for Client ↔ MediaChannel links (`ClientMediaLink`).

Each link binds a registered `MediaChannel` to a `Client` and defines the
DuckDB `source_tables` used for that client's analyses on that channel.
"""

from __future__ import annotations

from rest_framework import serializers, viewsets

from .media_channels_api import IsAdminOrReadOnly, _normalize_tables
from .models import AuditLog, ClientMediaLink


class ClientMediaLinkSerializer(serializers.ModelSerializer):
    client_name = serializers.CharField(source="client.name", read_only=True)
    client_code = serializers.CharField(source="client.code", read_only=True)
    media_channel_name = serializers.CharField(
        source="media_channel.name", read_only=True
    )
    media_channel_code = serializers.CharField(
        source="media_channel.code", read_only=True
    )
    media_channel_color = serializers.CharField(
        source="media_channel.color_hex", read_only=True
    )
    media_channel_icon = serializers.CharField(
        source="media_channel.icon_name", read_only=True
    )
    channel_default_tables = serializers.JSONField(
        source="media_channel.source_tables", read_only=True
    )
    media_channel_analytics_config = serializers.JSONField(
        source="media_channel.analytics_config", read_only=True
    )
    effective_analytics_config = serializers.SerializerMethodField()
    analytics_config = serializers.JSONField(required=False, default=dict)
    source_tables = serializers.ListField(
        child=serializers.CharField(),
        required=False,
        default=list,
    )

    class Meta:
        model = ClientMediaLink
        fields = [
            "id",
            "client",
            "client_name",
            "client_code",
            "media_channel",
            "media_channel_name",
            "media_channel_code",
            "media_channel_color",
            "media_channel_icon",
            "channel_default_tables",
            "media_channel_analytics_config",
            "effective_analytics_config",
            "analytics_config",
            "source_tables",
            "is_active",
            "created_at",
            "updated_at",
        ]
        read_only_fields = [
            "id",
            "client_name",
            "client_code",
            "media_channel_name",
            "media_channel_code",
            "media_channel_color",
            "media_channel_icon",
            "channel_default_tables",
            "media_channel_analytics_config",
            "effective_analytics_config",
            "created_at",
            "updated_at",
        ]

    def get_effective_analytics_config(self, obj: ClientMediaLink) -> dict:
        if isinstance(obj.analytics_config, dict) and obj.analytics_config:
            return obj.analytics_config
        ch_cfg = getattr(obj.media_channel, "analytics_config", None)
        return ch_cfg if isinstance(ch_cfg, dict) else {}

    def validate_analytics_config(self, value):
        if value is None:
            return {}
        if not isinstance(value, dict):
            raise serializers.ValidationError(
                "analytics_config deve ser um objeto JSON."
            )
        return value

    def validate_source_tables(self, value):
        return _normalize_tables(value)


class ClientMediaLinkViewSet(viewsets.ModelViewSet):
    """CRUD for Client ↔ MediaChannel links. Authenticated users read; admins write."""

    serializer_class = ClientMediaLinkSerializer
    permission_classes = [IsAdminOrReadOnly]

    def get_queryset(self):
        from .client_access import resolve_accessible_clients

        accessible_clients, _ = resolve_accessible_clients(self.request.user)
        qs = (
            ClientMediaLink.objects.select_related("client", "media_channel")
            .filter(client__in=accessible_clients)
            .order_by("client__name", "media_channel__name")
        )
        client_id = self.request.query_params.get("client")
        if client_id:
            qs = qs.filter(client_id=client_id)
        channel_id = self.request.query_params.get("media_channel")
        if channel_id:
            qs = qs.filter(media_channel_id=channel_id)
        active = self.request.query_params.get("active")
        if active is not None:
            if active.lower() in ("true", "1", "yes"):
                qs = qs.filter(is_active=True, media_channel__is_active=True)
            elif active.lower() in ("false", "0", "no"):
                qs = qs.filter(is_active=False)
        return qs

    def _audit(self, event_type: str, instance: ClientMediaLink) -> None:
        user = self.request.user if self.request.user.is_authenticated else None
        AuditLog.objects.create(
            user=user,
            user_email=getattr(user, "email", "") or "",
            event_type=event_type,
            method=self.request.method or "",
            path=self.request.path or "",
            status_code=200,
            details=(
                f"Vínculo cliente='{instance.client.name}' ↔ "
                f"meio='{instance.media_channel.name}' | "
                f"tabelas={instance.source_tables}"
            )[:1800],
        )

    def perform_create(self, serializer):
        instance = serializer.save()
        self._audit("client_media_link_create", instance)

    def perform_update(self, serializer):
        instance = serializer.save()
        self._audit("client_media_link_update", instance)

    def perform_destroy(self, instance):
        self._audit("client_media_link_delete", instance)
        instance.delete()

