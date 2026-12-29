from django.contrib.auth.models import update_last_login
from rest_framework import serializers
from rest_framework_simplejwt.serializers import TokenObtainPairSerializer

from .api_proxy import sanitize_headers, validate_external_url
from .carousel_config import normalize_canvas_item_payload
from .models import (
    Agency,
    ApiEndpointSource,
    AuditLog,
    ChatConversation,
    ChatMessage,
    Client,
    Country,
    DashboardCanvas,
    DashboardCanvasItem,
    DashboardShare,
    DataSyncJob,
    DataSyncRunLog,
    InflationAnalysis,
    NotebookDocument,
    NotebookWorkspaceFile,
    Report,
    ReportShare,
    ReportTab,
    RepositoryNode,
    SavedAnalysis,
    StatisticalAnalysis,
    StatisticalMethodology,
    StatisticalMethodologyField,
    User,
)


def resolve_user_allowed_tables(user: User) -> list[str] | None:
    """Resolves effective DuckDB tables using hierarchy: Agency -> Client -> User.

    Returns `None` for admins (unrestricted access). For non-admin users,
    narrows down from Agency -> Clients of that Agency -> User.
    """
    if user.is_superuser or user.role in {
        User.Role.ADMIN,
        User.Role.MANAGER_GLOBAL,
    }:
        return None

    def _norm(raw) -> set[str]:
        if not isinstance(raw, list):
            return set()
        return {str(t).strip().lower() for t in raw if str(t).strip()}

    agency_set = _norm(user.agency.allowed_tables) if user.agency_id and user.agency else set()
    client_set: set[str] = set()
    if user.agency_id and user.agency:
        linked_clients = list(user.agency.clients.all()) + list(
            user.agency.primary_clients.all()
        )
        for c in linked_clients:
            client_set.update(_norm(c.allowed_tables))
    user_set = _norm(user.allowed_tables)

    effective: set[str] | None = None
    if agency_set:
        effective = set(agency_set)
    if client_set:
        effective = (effective & client_set) if effective is not None else set(client_set)
    if user_set:
        effective = (effective & user_set) if effective is not None else set(user_set)

    return sorted(effective) if effective is not None else []


class CountrySerializer(serializers.ModelSerializer):
    class Meta:
        model = Country
        fields = ["id", "name", "code", "is_active", "created_at", "updated_at"]
        read_only_fields = ["id", "created_at", "updated_at"]


class AgencySerializer(serializers.ModelSerializer):
    country_name = serializers.CharField(source="country.name", read_only=True)
    clients = serializers.PrimaryKeyRelatedField(
        queryset=Client.objects.all(),
        many=True,
        required=False,
    )
    clients_detail = serializers.SerializerMethodField()
    clients_count = serializers.SerializerMethodField()
    users_count = serializers.SerializerMethodField()

    class Meta:
        model = Agency
        fields = [
            "id",
            "name",
            "code",
            "country",
            "country_name",
            "clients",
            "clients_detail",
            "clients_count",
            "users_count",
            "allowed_tables",
            "is_active",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "created_at", "updated_at"]

    def get_clients_detail(self, obj):
        return [
            {"id": c.id, "name": c.name, "code": c.code}
            for c in obj.clients.all()
        ]

    def get_clients_count(self, obj) -> int:
        return obj.clients.count()

    def get_users_count(self, obj) -> int:
        return obj.users.count()

    def create(self, validated_data):
        clients = validated_data.pop("clients", None)
        agency = super().create(validated_data)
        if clients is not None:
            agency.clients.set(clients)
        return agency

    def update(self, instance, validated_data):
        clients = validated_data.pop("clients", None)
        agency = super().update(instance, validated_data)
        if clients is not None:
            agency.clients.set(clients)
        return agency


class ClientSerializer(serializers.ModelSerializer):
    agency = serializers.PrimaryKeyRelatedField(
        queryset=Agency.objects.all(),
        required=False,
        allow_null=True,
    )
    agencies = serializers.PrimaryKeyRelatedField(
        queryset=Agency.objects.all(),
        many=True,
        required=False,
    )
    agency_name = serializers.SerializerMethodField()
    agency_names = serializers.SerializerMethodField()
    agencies_detail = serializers.SerializerMethodField()
    country_name = serializers.SerializerMethodField()

    class Meta:
        model = Client
        fields = [
            "id",
            "name",
            "code",
            "agency",
            "agencies",
            "agency_name",
            "agency_names",
            "agencies_detail",
            "country_name",
            "allowed_tables",
            "is_active",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "created_at", "updated_at"]

    def _linked_agencies(self, obj):
        items = list(obj.agencies.all())
        if not items and obj.agency is not None:
            items = [obj.agency]
        return items

    def get_agency_name(self, obj) -> str:
        names = [a.name for a in self._linked_agencies(obj)]
        return ", ".join(names)

    def get_agency_names(self, obj):
        return [a.name for a in self._linked_agencies(obj)]

    def get_agencies_detail(self, obj):
        return [
            {
                "id": a.id,
                "name": a.name,
                "code": a.code,
                "country_name": a.country.name if a.country_id else "",
            }
            for a in self._linked_agencies(obj)
        ]

    def get_country_name(self, obj) -> str:
        countries = sorted(
            {a.country.name for a in self._linked_agencies(obj) if a.country_id}
        )
        return ", ".join(countries)

    def create(self, validated_data):
        agencies = validated_data.pop("agencies", None)
        agency = validated_data.get("agency")
        if agencies is not None and agency is None and len(agencies) > 0:
            validated_data["agency"] = agencies[0]
        client = super().create(validated_data)
        if agencies is not None:
            client.agencies.set(agencies)
        elif agency is not None:
            client.agencies.set([agency])
        return client

    def update(self, instance, validated_data):
        agencies = validated_data.pop("agencies", None)
        agency = validated_data.get("agency")
        if agencies is not None:
            validated_data["agency"] = agencies[0] if len(agencies) > 0 else None
        client = super().update(instance, validated_data)
        if agencies is not None:
            client.agencies.set(agencies)
        elif agency is not None:
            client.agencies.add(agency)
        return client


class UserSerializer(serializers.ModelSerializer):
    password = serializers.CharField(write_only=True, required=False, min_length=6)
    country_name = serializers.CharField(source="country.name", read_only=True)
    agency_name = serializers.CharField(source="agency.name", read_only=True)
    assigned_clients = serializers.PrimaryKeyRelatedField(
        many=True,
        queryset=Client.objects.all(),
        required=False,
    )
    assigned_client_names = serializers.SerializerMethodField()
    client_access_source = serializers.SerializerMethodField()
    shared_report_ids = serializers.SerializerMethodField()
    shared_dashboard_ids = serializers.SerializerMethodField()
    effective_allowed_tables = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = [
            "id",
            "username",
            "email",
            "first_name",
            "last_name",
            "password",
            "role",
            "country",
            "country_name",
            "agency",
            "agency_name",
            "assigned_clients",
            "assigned_client_names",
            "client_access_source",
            "allowed_tables",
            "effective_allowed_tables",
            "shared_report_ids",
            "shared_dashboard_ids",
            "is_active",
            "date_joined",
            "last_login",
        ]
        read_only_fields = ["id", "date_joined", "last_login"]

    def get_effective_allowed_tables(self, obj):
        return resolve_user_allowed_tables(obj)

    def get_assigned_client_names(self, obj):
        return list(obj.assigned_clients.values_list("name", flat=True))

    def get_client_access_source(self, obj):
        from .client_access import resolve_accessible_clients

        _, source = resolve_accessible_clients(obj)
        return source

    def get_shared_report_ids(self, obj):
        return list(
            ReportShare.objects.filter(shared_with=obj).values_list(
                "report_id", flat=True
            )
        )

    def get_shared_dashboard_ids(self, obj):
        return list(
            DashboardShare.objects.filter(shared_with=obj).values_list(
                "dashboard_id", flat=True
            )
        )

    def create(self, validated_data):
        password = validated_data.pop("password", None)
        user = User(**validated_data)
        if password:
            user.set_password(password)
        else:
            user.set_unusable_password()
        user.save()
        return user

    def update(self, instance, validated_data):
        password = validated_data.pop("password", None)
        for attr, value in validated_data.items():
            setattr(instance, attr, value)
        if password:
            instance.set_password(password)
        instance.save()
        return instance


class DashboardCanvasItemSerializer(serializers.ModelSerializer):
    class Meta:
        model = DashboardCanvasItem
        fields = [
            "id",
            "item_id",
            "title",
            "table_name",
            "perspective_config",
            "x",
            "y",
            "w",
            "h",
        ]
        read_only_fields = ["id"]


class DashboardShareSerializer(serializers.ModelSerializer):
    shared_with_email = serializers.EmailField(
        source="shared_with.email", read_only=True
    )

    class Meta:
        model = DashboardShare
        fields = ["id", "shared_with", "shared_with_email", "can_edit", "created_at"]
        read_only_fields = ["id", "created_at"]


class DashboardCanvasSerializer(serializers.ModelSerializer):
    items = DashboardCanvasItemSerializer(many=True)
    shares = DashboardShareSerializer(many=True, read_only=True)
    is_owner = serializers.SerializerMethodField()
    is_favorite = serializers.SerializerMethodField()

    class Meta:
        model = DashboardCanvas
        fields = [
            "id",
            "user",
            "title",
            "description",
            "icon_name",
            "category",
            "items",
            "shares",
            "is_owner",
            "is_favorite",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "user", "created_at", "updated_at"]

    def get_is_owner(self, obj) -> bool:
        request = self.context.get("request")
        return bool(request and request.user and obj.user_id == request.user.id)

    def get_is_favorite(self, obj) -> bool:
        request = self.context.get("request")
        if not request or not request.user or not request.user.is_authenticated:
            return False
        annotated = getattr(obj, "_is_favorite", None)
        if annotated is not None:
            return bool(annotated)
        return obj.favorites.filter(user_id=request.user.id).exists()


class AuditLogSerializer(serializers.ModelSerializer):
    class Meta:
        model = AuditLog
        fields = [
            "id",
            "user",
            "user_email",
            "method",
            "path",
            "event_type",
            "details",
            "status_code",
            "ip_address",
            "created_at",
        ]
        read_only_fields = fields


class InflationAnalysisSerializer(serializers.ModelSerializer):
    class Meta:
        model = InflationAnalysis
        fields = [
            "id",
            "user",
            "name",
            "mv_name",
            "table_name",
            "match_columns",
            "descriptive_columns",
            "year_column",
            "month_column",
            "metric_column",
            "metric_columns",
            "aggregation",
            "missing_data_strategy",
            "ytd_anchor_year",
            "ytd_anchor_month",
            "sql_definition",
            "row_count",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "user", "created_at", "updated_at"]


class CustomTokenObtainPairSerializer(TokenObtainPairSerializer):
    """Includes user role, country, and agency claims in the JWT and response."""

    @classmethod
    def get_token(cls, user):
        token = super().get_token(user)
        token["username"] = user.username
        token["email"] = user.email
        token["role"] = user.role
        token["country_id"] = user.country_id
        token["agency_id"] = user.agency_id
        return token

    def validate(self, attrs):
        data = super().validate(attrs)
        update_last_login(None, self.user)
        data["user"] = UserSerializer(self.user).data
        return data


class ChatMessageSerializer(serializers.ModelSerializer):
    class Meta:
        model = ChatMessage
        fields = ["id", "role", "content", "created_at"]
        read_only_fields = ["id", "created_at"]


class ChatConversationSerializer(serializers.ModelSerializer):
    messages = ChatMessageSerializer(many=True, read_only=True)

    class Meta:
        model = ChatConversation
        fields = ["id", "user", "topic", "messages", "created_at", "updated_at"]
        read_only_fields = ["id", "user", "created_at", "updated_at"]


class ReportTabSerializer(serializers.ModelSerializer):
    class Meta:
        model = ReportTab
        fields = ["id", "title", "table_name", "perspective_config", "order"]
        read_only_fields = ["id"]


class ReportSerializer(serializers.ModelSerializer):
    tabs = ReportTabSerializer(many=True)

    class Meta:
        model = Report
        fields = ["id", "user", "title", "tabs", "created_at", "updated_at"]
        read_only_fields = ["id", "user", "created_at", "updated_at"]

    def create(self, validated_data):
        tabs_data = validated_data.pop("tabs", [])
        report = Report.objects.create(**validated_data)
        for idx, tab_data in enumerate(tabs_data):
            tab_data.setdefault("order", idx)
            ReportTab.objects.create(report=report, **tab_data)
        return report

    def update(self, instance, validated_data):
        tabs_data = validated_data.pop("tabs", None)
        instance.title = validated_data.get("title", instance.title)
        instance.save()
        if tabs_data is not None:
            instance.tabs.all().delete()
            for idx, tab_data in enumerate(tabs_data):
                tab_data.setdefault("order", idx)
                ReportTab.objects.create(report=instance, **tab_data)
        return instance


class DashboardCanvasItemSerializer(serializers.ModelSerializer):
    class Meta:
        model = DashboardCanvasItem
        fields = [
            "id",
            "item_id",
            "title",
            "table_name",
            "perspective_config",
            "x",
            "y",
            "w",
            "h",
        ]
        read_only_fields = ["id"]


class DashboardShareSerializer(serializers.ModelSerializer):
    shared_with_email = serializers.EmailField(
        source="shared_with.email", read_only=True
    )

    class Meta:
        model = DashboardShare
        fields = ["id", "shared_with", "shared_with_email", "can_edit", "created_at"]
        read_only_fields = ["id", "created_at"]


class DashboardCanvasSerializer(serializers.ModelSerializer):
    items = DashboardCanvasItemSerializer(many=True)
    shares = DashboardShareSerializer(many=True, read_only=True)
    is_owner = serializers.SerializerMethodField()
    is_favorite = serializers.SerializerMethodField()

    class Meta:
        model = DashboardCanvas
        fields = [
            "id",
            "user",
            "title",
            "description",
            "icon_name",
            "category",
            "items",
            "shares",
            "is_owner",
            "is_favorite",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "user", "created_at", "updated_at"]

    def get_is_owner(self, obj) -> bool:
        request = self.context.get("request")
        return bool(request and request.user and obj.user_id == request.user.id)

    def get_is_favorite(self, obj) -> bool:
        request = self.context.get("request")
        if not request or not request.user or not request.user.is_authenticated:
            return False
        annotated = getattr(obj, "_is_favorite", None)
        if annotated is not None:
            return bool(annotated)
        return obj.favorites.filter(user_id=request.user.id).exists()

    def create(self, validated_data):
        items_data = validated_data.pop("items", [])
        dashboard = DashboardCanvas.objects.create(**validated_data)
        for item in items_data:
            DashboardCanvasItem.objects.create(
                dashboard=dashboard, **normalize_canvas_item_payload(item)
            )
        return dashboard

    def update(self, instance, validated_data):
        items_data = validated_data.pop("items", None)
        for attr in ("title", "description", "icon_name", "category"):
            if attr in validated_data:
                setattr(instance, attr, validated_data[attr])
        instance.save()
        if items_data is not None:
            instance.items.all().delete()
            for item in items_data:
                DashboardCanvasItem.objects.create(
                    dashboard=instance, **normalize_canvas_item_payload(item)
                )
        return instance


class AuditLogSerializer(serializers.ModelSerializer):
    class Meta:
        model = AuditLog
        fields = [
            "id",
            "user",
            "user_email",
            "method",
            "path",
            "event_type",
            "details",
            "status_code",
            "ip_address",
            "created_at",
        ]
        read_only_fields = fields


class InflationAnalysisSerializer(serializers.ModelSerializer):
    class Meta:
        model = InflationAnalysis
        fields = [
            "id",
            "user",
            "name",
            "mv_name",
            "table_name",
            "match_columns",
            "descriptive_columns",
            "year_column",
            "month_column",
            "metric_column",
            "metric_columns",
            "aggregation",
            "missing_data_strategy",
            "ytd_anchor_year",
            "ytd_anchor_month",
            "sql_definition",
            "row_count",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "user", "created_at", "updated_at"]


class SavedAnalysisSerializer(serializers.ModelSerializer):
    class Meta:
        model = SavedAnalysis
        fields = [
            "id",
            "user",
            "kind",
            "title",
            "sql_query",
            "table_name",
            "perspective_config",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "user", "created_at", "updated_at"]


class ReportTabSerializer(serializers.ModelSerializer):
    class Meta:
        model = ReportTab
        fields = ["id", "title", "table_name", "perspective_config", "order"]
        read_only_fields = ["id"]


class ReportSerializer(serializers.ModelSerializer):
    tabs = ReportTabSerializer(many=True)

    class Meta:
        model = Report
        fields = ["id", "user", "title", "tabs", "created_at", "updated_at"]
        read_only_fields = ["id", "user", "created_at", "updated_at"]

    def create(self, validated_data):
        tabs_data = validated_data.pop("tabs", [])
        report = Report.objects.create(**validated_data)
        for idx, tab_data in enumerate(tabs_data):
            tab_data.setdefault("order", idx)
            ReportTab.objects.create(report=report, **tab_data)
        return report

    def update(self, instance, validated_data):
        tabs_data = validated_data.pop("tabs", None)
        instance.title = validated_data.get("title", instance.title)
        instance.save()
        if tabs_data is not None:
            instance.tabs.all().delete()
            for idx, tab_data in enumerate(tabs_data):
                tab_data.setdefault("order", idx)
                ReportTab.objects.create(report=instance, **tab_data)
        return instance


class DashboardCanvasItemSerializer(serializers.ModelSerializer):
    class Meta:
        model = DashboardCanvasItem
        fields = [
            "id",
            "item_id",
            "title",
            "table_name",
            "perspective_config",
            "x",
            "y",
            "w",
            "h",
        ]
        read_only_fields = ["id"]


class DashboardShareSerializer(serializers.ModelSerializer):
    shared_with_email = serializers.EmailField(
        source="shared_with.email", read_only=True
    )

    class Meta:
        model = DashboardShare
        fields = ["id", "shared_with", "shared_with_email", "can_edit", "created_at"]
        read_only_fields = ["id", "created_at"]


class DashboardCanvasSerializer(serializers.ModelSerializer):
    items = DashboardCanvasItemSerializer(many=True)
    shares = DashboardShareSerializer(many=True, read_only=True)
    is_owner = serializers.SerializerMethodField()
    is_favorite = serializers.SerializerMethodField()

    class Meta:
        model = DashboardCanvas
        fields = [
            "id",
            "user",
            "title",
            "description",
            "icon_name",
            "category",
            "items",
            "shares",
            "is_owner",
            "is_favorite",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "user", "created_at", "updated_at"]

    def get_is_owner(self, obj) -> bool:
        request = self.context.get("request")
        return bool(request and request.user and obj.user_id == request.user.id)

    def get_is_favorite(self, obj) -> bool:
        request = self.context.get("request")
        if not request or not request.user or not request.user.is_authenticated:
            return False
        annotated = getattr(obj, "_is_favorite", None)
        if annotated is not None:
            return bool(annotated)
        return obj.favorites.filter(user_id=request.user.id).exists()

    def create(self, validated_data):
        items_data = validated_data.pop("items", [])
        dashboard = DashboardCanvas.objects.create(**validated_data)
        for item in items_data:
            DashboardCanvasItem.objects.create(
                dashboard=dashboard, **normalize_canvas_item_payload(item)
            )
        return dashboard

    def update(self, instance, validated_data):
        items_data = validated_data.pop("items", None)
        for attr in ("title", "description", "icon_name", "category"):
            if attr in validated_data:
                setattr(instance, attr, validated_data[attr])
        instance.save()
        if items_data is not None:
            instance.items.all().delete()
            for item in items_data:
                DashboardCanvasItem.objects.create(
                    dashboard=instance, **normalize_canvas_item_payload(item)
                )
        return instance


class AuditLogSerializer(serializers.ModelSerializer):
    class Meta:
        model = AuditLog
        fields = [
            "id",
            "user",
            "user_email",
            "method",
            "path",
            "event_type",
            "details",
            "status_code",
            "ip_address",
            "created_at",
        ]
        read_only_fields = fields


class InflationAnalysisSerializer(serializers.ModelSerializer):
    class Meta:
        model = InflationAnalysis
        fields = [
            "id",
            "user",
            "name",
            "mv_name",
            "table_name",
            "match_columns",
            "descriptive_columns",
            "year_column",
            "month_column",
            "metric_column",
            "metric_columns",
            "aggregation",
            "missing_data_strategy",
            "ytd_anchor_year",
            "ytd_anchor_month",
            "sql_definition",
            "row_count",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "user", "created_at", "updated_at"]



class StatisticalAnalysisSerializer(serializers.ModelSerializer):
    class Meta:
        model = StatisticalAnalysis
        fields = [
            "id",
            "user",
            "name",
            "analysis_type",
            "table_name",
            "target_column",
            "feature_columns",
            "descriptive_columns",
            "params",
            "output_table",
            "summary_metrics",
            "row_count",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "user", "created_at", "updated_at"]


class StatisticalMethodologyFieldSerializer(serializers.ModelSerializer):
    type = serializers.ChoiceField(
        source="field_type",
        choices=StatisticalMethodologyField.FIELD_TYPE_CHOICES,
        default="text",
    )

    class Meta:
        model = StatisticalMethodologyField
        fields = [
            "id",
            "key",
            "label",
            "type",
            "required",
            "default_value",
            "options",
            "hint",
            "width",
            "order",
        ]
        read_only_fields = ["id"]


class StatisticalMethodologySerializer(serializers.ModelSerializer):
    author_email = serializers.EmailField(source="user.email", read_only=True)
    is_owner = serializers.SerializerMethodField()
    input_fields = StatisticalMethodologyFieldSerializer(many=True, required=False)

    class Meta:
        model = StatisticalMethodology
        fields = [
            "id",
            "user",
            "author_email",
            "is_owner",
            "name",
            "category",
            "summary",
            "engine",
            "builtin_type",
            "documentation_md",
            "code_template",
            "default_params",
            "input_fields",
            "is_public",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "user", "author_email", "is_owner", "created_at", "updated_at"]

    def get_is_owner(self, obj) -> bool:
        request = self.context.get("request")
        return bool(request and request.user and obj.user_id == request.user.id)

    def create(self, validated_data):
        fields_data = validated_data.pop("input_fields", [])
        methodology = StatisticalMethodology.objects.create(**validated_data)
        for idx, field_data in enumerate(fields_data):
            field_data.setdefault("order", idx)
            StatisticalMethodologyField.objects.create(
                methodology=methodology, **field_data
            )
        return methodology

    def update(self, instance, validated_data):
        fields_data = validated_data.pop("input_fields", None)
        for attr, value in validated_data.items():
            setattr(instance, attr, value)
        instance.save()
        if fields_data is not None:
            instance.input_fields.all().delete()
            for idx, field_data in enumerate(fields_data):
                field_data.setdefault("order", idx)
                StatisticalMethodologyField.objects.create(
                    methodology=instance, **field_data
                )
        return instance


class RepositoryNodeSerializer(serializers.ModelSerializer):
    owner_email = serializers.EmailField(source="owner.email", read_only=True)
    owner_username = serializers.CharField(source="owner.username", read_only=True)
    parent_id = serializers.SerializerMethodField()
    ancestors = serializers.SerializerMethodField()

    class Meta:
        model = RepositoryNode
        fields = [
            "id",
            "owner",
            "owner_email",
            "owner_username",
            "name",
            "node_type",
            "description",
            "icon",
            "color",
            "resource_id",
            "metadata",
            "parent_id",
            "depth",
            "numchild",
            "ancestors",
            "created_at",
            "updated_at",
        ]
        read_only_fields = [
            "id",
            "owner",
            "owner_email",
            "owner_username",
            "parent_id",
            "depth",
            "numchild",
            "ancestors",
            "created_at",
            "updated_at",
        ]

    def get_parent_id(self, obj):
        parent = obj.get_parent()
        return parent.id if parent else None

    def get_ancestors(self, obj):
        return [
            {"id": a.id, "name": a.name}
            for a in obj.get_ancestors()
        ]


class ApiEndpointSourceSerializer(serializers.ModelSerializer):
    owner_email = serializers.EmailField(source="owner.email", read_only=True)
    auth_secret = serializers.CharField(
        write_only=True,
        required=False,
        allow_blank=True,
    )
    has_secret = serializers.SerializerMethodField()

    class Meta:
        model = ApiEndpointSource
        fields = [
            "id",
            "owner",
            "owner_email",
            "name",
            "description",
            "url",
            "endpoint_type",
            "auth_type",
            "auth_header_name",
            "auth_secret",
            "has_secret",
            "custom_headers",
            "query_params",
            "data_path",
            "ws_subscribe_message",
            "max_rows",
            "created_at",
            "updated_at",
        ]
        read_only_fields = [
            "id",
            "owner",
            "owner_email",
            "has_secret",
            "created_at",
            "updated_at",
        ]

    def get_has_secret(self, obj) -> bool:
        return bool(obj.auth_secret)

    def validate(self, attrs):
        endpoint_type = attrs.get(
            "endpoint_type",
            self.instance.endpoint_type if self.instance else "get",
        )
        url = attrs.get("url", self.instance.url if self.instance else "")
        try:
            attrs["url"] = validate_external_url(url, endpoint_type)
        except ValueError as exc:
            raise serializers.ValidationError({"url": str(exc)}) from exc

        if "custom_headers" in attrs:
            attrs["custom_headers"] = sanitize_headers(attrs.get("custom_headers"))
        max_rows = attrs.get("max_rows")
        if max_rows is not None and (max_rows < 1 or max_rows > 10000):
            raise serializers.ValidationError(
                {"max_rows": "O limite de linhas deve estar entre 1 e 10000."}
            )
        return attrs

    def update(self, instance, validated_data):
        # Preserve existing secret if client submits blank during edit
        secret = validated_data.get("auth_secret")
        if secret is not None and secret == "":
            validated_data.pop("auth_secret", None)
        return super().update(instance, validated_data)


class DataSyncRunLogSerializer(serializers.ModelSerializer):
    class Meta:
        model = DataSyncRunLog
        fields = [
            "id",
            "job",
            "started_at",
            "finished_at",
            "status",
            "rows_loaded",
            "duration_ms",
            "cascaded_mvs",
            "cascaded_views",
            "cascaded_analyses",
            "error_message",
        ]
        read_only_fields = fields


class DataSyncJobSerializer(serializers.ModelSerializer):
    auth_secret = serializers.CharField(
        write_only=True,
        required=False,
        allow_blank=True,
    )
    has_secret = serializers.SerializerMethodField()
    recent_logs = serializers.SerializerMethodField()

    class Meta:
        model = DataSyncJob
        fields = [
            "id",
            "created_by",
            "name",
            "source_type",
            "connection_config",
            "auth_secret",
            "has_secret",
            "source_query",
            "target_table",
            "frequency_minutes",
            "is_active",
            "cascade_views",
            "cascade_analyses",
            "last_run_at",
            "next_run_at",
            "last_status",
            "last_duration_ms",
            "last_rows_loaded",
            "last_cascade_summary",
            "last_error",
            "recent_logs",
            "created_at",
            "updated_at",
        ]
        read_only_fields = [
            "id",
            "created_by",
            "has_secret",
            "recent_logs",
            "created_at",
            "updated_at",
        ]

    def get_has_secret(self, obj) -> bool:
        return bool(obj.auth_secret)

    def get_recent_logs(self, obj):
        return DataSyncRunLogSerializer(obj.run_logs.all()[:10], many=True).data

    def validate(self, attrs):
        source_type = attrs.get(
            "source_type",
            self.instance.source_type if self.instance else "bigquery",
        )
        secret = (attrs.get("auth_secret") or "").strip()
        cfg = dict(
            attrs.get(
                "connection_config",
                self.instance.connection_config if self.instance else {},
            )
            or {}
        )
        # Never persist plaintext passwords inside connection_config; use write-only auth_secret.
        cfg.pop("password", None)
        if "username" in cfg and isinstance(cfg["username"], str):
            cfg["username"] = cfg["username"].strip()
        if "port" in cfg and isinstance(cfg["port"], str):
            cfg["port"] = cfg["port"].strip()
        if "connection_config" in attrs:
            attrs["connection_config"] = cfg

        if source_type == "bigquery" and secret:
            import json as _json

            try:
                sa_info = _json.loads(secret)
            except Exception as exc:
                raise serializers.ValidationError(
                    {"auth_secret": f"JSON da conta de serviço BigQuery inválido: {exc}"}
                ) from exc
            if not isinstance(sa_info, dict) or sa_info.get("type") != "service_account":
                raise serializers.ValidationError(
                    {
                        "auth_secret": "O JSON deve ser uma conta de serviço válida ('type': 'service_account')."
                    }
                )
            if not sa_info.get("client_email") or not sa_info.get("private_key"):
                raise serializers.ValidationError(
                    {
                        "auth_secret": "O JSON da conta de serviço precisa conter 'client_email' e 'private_key'."
                    }
                )
            cfg["service_account_email"] = sa_info["client_email"]
            if sa_info.get("project_id") and not cfg.get("host"):
                cfg["host"] = sa_info["project_id"]
            attrs["connection_config"] = cfg
        return attrs

    def update(self, instance, validated_data):
        secret = validated_data.get("auth_secret")
        if secret is not None and secret == "":
            validated_data.pop("auth_secret", None)
        return super().update(instance, validated_data)


class NotebookDocumentSerializer(serializers.ModelSerializer):
    owner_email = serializers.EmailField(source="user.email", read_only=True)
    cells_count = serializers.SerializerMethodField()

    class Meta:
        model = NotebookDocument
        fields = [
            "id",
            "user",
            "owner_email",
            "title",
            "description",
            "kernel",
            "nbformat_json",
            "cells_count",
            "created_at",
            "updated_at",
        ]
        read_only_fields = [
            "id",
            "user",
            "owner_email",
            "cells_count",
            "created_at",
            "updated_at",
        ]

    def get_cells_count(self, obj) -> int:
        nb = obj.nbformat_json if isinstance(obj.nbformat_json, dict) else {}
        cells = nb.get("cells")
        return len(cells) if isinstance(cells, list) else 0


class NotebookWorkspaceFileSerializer(serializers.ModelSerializer):
    class Meta:
        model = NotebookWorkspaceFile
        fields = [
            "id",
            "notebook",
            "user",
            "filename",
            "content_type",
            "size_bytes",
            "created_at",
        ]
        read_only_fields = fields
