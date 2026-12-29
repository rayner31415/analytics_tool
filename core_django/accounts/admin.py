from django.contrib import admin
from django.contrib.auth.admin import UserAdmin as BaseUserAdmin
from treebeard.admin import TreeAdmin
from treebeard.forms import movenodeform_factory

from .models import (
    Agency,
    ApiEndpointSource,
    AuditLog,
    ChatConversation,
    ChatMessage,
    Client,
    ClientMediaLink,
    Country,
    DashboardCanvas,
    DashboardCanvasItem,
    DashboardShare,
    DataSyncJob,
    DataSyncRunLog,
    InflationAnalysis,
    MediaChannel,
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


@admin.register(Country)
class CountryAdmin(admin.ModelAdmin):
    list_display = ("name", "code", "is_active", "created_at")
    search_fields = ("name", "code")
    list_filter = ("is_active",)


@admin.register(Agency)
class AgencyAdmin(admin.ModelAdmin):
    list_display = ("name", "code", "country", "is_active", "created_at")
    search_fields = ("name", "code")
    list_filter = ("country", "is_active")


@admin.register(Client)
class ClientAdmin(admin.ModelAdmin):
    list_display = ("name", "code", "is_active", "created_at")
    search_fields = ("name", "code")
    list_filter = ("agencies", "is_active")
    filter_horizontal = ("agencies",)


@admin.register(ChatConversation)
class ChatConversationAdmin(admin.ModelAdmin):
    list_display = ("topic", "user", "created_at", "updated_at")
    search_fields = ("topic", "user__email")


@admin.register(ChatMessage)
class ChatMessageAdmin(admin.ModelAdmin):
    list_display = ("conversation", "role", "created_at")
    list_filter = ("role",)


@admin.register(SavedAnalysis)
class SavedAnalysisAdmin(admin.ModelAdmin):
    list_display = ("title", "kind", "user", "updated_at")
    list_filter = ("kind",)
    search_fields = ("title", "user__email")


@admin.register(ClientMediaLink)
class ClientMediaLinkAdmin(admin.ModelAdmin):
    list_display = ("client", "media_channel", "is_active", "updated_at")
    list_filter = ("is_active", "media_channel")
    search_fields = ("client__name", "media_channel__name")


@admin.register(MediaChannel)
class MediaChannelAdmin(admin.ModelAdmin):
    list_display = ("name", "code", "color_hex", "is_active", "updated_at")
    search_fields = ("name", "code")
    list_filter = ("is_active",)


@admin.register(Report)
class ReportAdmin(admin.ModelAdmin):
    list_display = ("title", "user", "updated_at")
    search_fields = ("title", "user__email")


@admin.register(ReportTab)
class ReportTabAdmin(admin.ModelAdmin):
    list_display = ("title", "report", "table_name", "order")


@admin.register(ReportShare)
class ReportShareAdmin(admin.ModelAdmin):
    list_display = ("report", "shared_with", "can_edit", "created_at")
    list_filter = ("can_edit",)


@admin.register(DashboardCanvas)
class DashboardCanvasAdmin(admin.ModelAdmin):
    list_display = ("title", "category", "user", "updated_at")
    list_filter = ("category",)
    search_fields = ("title", "user__email")


@admin.register(DashboardCanvasItem)
class DashboardCanvasItemAdmin(admin.ModelAdmin):
    list_display = ("title", "dashboard", "table_name", "x", "y", "w", "h")


@admin.register(DashboardShare)
class DashboardShareAdmin(admin.ModelAdmin):
    list_display = ("dashboard", "shared_with", "can_edit", "created_at")
    list_filter = ("can_edit",)


@admin.register(AuditLog)
class AuditLogAdmin(admin.ModelAdmin):
    list_display = ("method", "path", "user_email", "status_code", "created_at")
    list_filter = ("method", "status_code")
    search_fields = ("user_email", "path")


@admin.register(InflationAnalysis)
class InflationAnalysisAdmin(admin.ModelAdmin):
    list_display = ("name", "mv_name", "table_name", "user", "updated_at")
    search_fields = ("name", "mv_name", "table_name")


@admin.register(StatisticalAnalysis)
class StatisticalAnalysisAdmin(admin.ModelAdmin):
    list_display = ("name", "analysis_type", "table_name", "output_table", "user", "updated_at")
    list_filter = ("analysis_type",)
    search_fields = ("name", "table_name", "output_table")


class StatisticalMethodologyFieldInline(admin.TabularInline):
    model = StatisticalMethodologyField
    extra = 0


@admin.register(StatisticalMethodology)
class StatisticalMethodologyAdmin(admin.ModelAdmin):
    list_display = ("name", "category", "engine", "is_public", "user", "updated_at")
    list_filter = ("category", "engine", "is_public")
    search_fields = ("name", "summary")
    inlines = [StatisticalMethodologyFieldInline]


@admin.register(RepositoryNode)
class RepositoryNodeAdmin(TreeAdmin):
    form = movenodeform_factory(RepositoryNode)
    list_display = ("name", "node_type", "owner", "resource_id", "updated_at")
    list_filter = ("node_type", "owner")
    search_fields = ("name", "description", "owner__email")


@admin.register(ApiEndpointSource)
class ApiEndpointSourceAdmin(admin.ModelAdmin):
    list_display = ("name", "endpoint_type", "url", "auth_type", "owner", "updated_at")
    list_filter = ("endpoint_type", "auth_type")
    search_fields = ("name", "url", "owner__email")


@admin.register(DataSyncJob)
class DataSyncJobAdmin(admin.ModelAdmin):
    list_display = (
        "name",
        "source_type",
        "target_table",
        "frequency_minutes",
        "is_active",
        "last_status",
        "last_run_at",
    )
    list_filter = ("source_type", "is_active", "last_status")
    search_fields = ("name", "target_table")


@admin.register(DataSyncRunLog)
class DataSyncRunLogAdmin(admin.ModelAdmin):
    list_display = ("job", "status", "rows_loaded", "duration_ms", "started_at")
    list_filter = ("status",)


@admin.register(User)
class UserAdmin(BaseUserAdmin):
    list_display = ("username", "email", "role", "country", "agency", "is_active")
    list_filter = ("role", "country", "agency", "is_active")
    fieldsets = BaseUserAdmin.fieldsets + (
        ("Acesso e Organização", {"fields": ("role", "country", "agency")}),
    )
    add_fieldsets = BaseUserAdmin.add_fieldsets + (
        ("Acesso e Organização", {"fields": ("email", "role", "country", "agency")}),
    )

