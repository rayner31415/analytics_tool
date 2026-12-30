from django.contrib.auth.models import AbstractUser
from django.db import models
from django.db.models.signals import post_delete
from django.dispatch import receiver
from treebeard.mp_tree import MP_Node


class Country(models.Model):
    """Represents a country configuration for agencies and users."""

    name = models.CharField(max_length=120, unique=True)
    code = models.CharField(max_length=10, unique=True)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["name"]
        verbose_name_plural = "countries"

    def __str__(self) -> str:
        return f"{self.name} ({self.code})"


class Agency(models.Model):
    """Represents an agency/client organization linked to a country."""

    name = models.CharField(max_length=150)
    code = models.CharField(max_length=50, unique=True)
    country = models.ForeignKey(
        Country,
        on_delete=models.PROTECT,
        related_name="agencies",
    )
    allowed_tables = models.JSONField(default=list, blank=True)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["name"]
        verbose_name_plural = "agencies"

    def __str__(self) -> str:
        return f"{self.name} - {self.country.code}"


class Client(models.Model):
    """Represents a client organization linked to one or more agencies (N:N)."""

    name = models.CharField(max_length=150)
    code = models.CharField(max_length=50, unique=True)
    agency = models.ForeignKey(
        Agency,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="primary_clients",
    )
    agencies = models.ManyToManyField(
        Agency,
        related_name="clients",
        blank=True,
    )
    allowed_tables = models.JSONField(default=list, blank=True)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["name"]
        verbose_name_plural = "clients"

    def __str__(self) -> str:
        return f"{self.name} ({self.code})"


class User(AbstractUser):
    """Custom user model with RBAC roles, country, and agency association."""

    class Role(models.TextChoices):
        ADMIN = "admin", "Admin"
        MANAGER_GLOBAL = "manager_global", "Manager Global"
        MANAGER_CLIENT = "manager_client", "Manager Client"
        ANALYST = "analyst", "Analista"
        BI = "bi", "BI"
        DATA_SCIENTIST = "data_scientist", "Data Scientist"

    email = models.EmailField(unique=True)
    role = models.CharField(
        max_length=32,
        choices=Role.choices,
        default=Role.ANALYST,
    )
    country = models.ForeignKey(
        Country,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="users",
    )
    agency = models.ForeignKey(
        Agency,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="users",
    )
    assigned_clients = models.ManyToManyField(
        Client,
        blank=True,
        related_name="assigned_users",
    )
    allowed_tables = models.JSONField(default=list, blank=True)
    default_background_asset = models.CharField(
        max_length=255,
        blank=True,
        default="assets/images/bg21.jpg",
    )
    default_background_custom = models.TextField(blank=True, default="")

    USERNAME_FIELD = "email"
    REQUIRED_FIELDS = ["username"]

    def __str__(self) -> str:
        return f"{self.username} ({self.get_role_display()})"


class ChatConversation(models.Model):
    """Stores a chat conversation topic belonging to a user."""

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="chat_conversations",
    )
    topic = models.CharField(max_length=200)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]

    def __str__(self) -> str:
        return f"{self.topic} ({self.user.email})"


class ChatMessage(models.Model):
    """Stores an individual message inside a [ChatConversation]."""

    class SenderRole(models.TextChoices):
        USER = "user", "Usuário"
        ASSISTANT = "assistant", "Assistente"

    conversation = models.ForeignKey(
        ChatConversation,
        on_delete=models.CASCADE,
        related_name="messages",
    )
    role = models.CharField(max_length=16, choices=SenderRole.choices)
    content = models.TextField()
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["created_at"]

    def __str__(self) -> str:
        return f"[{self.role}] {self.content[:40]}"


class SavedAnalysis(models.Model):
    """Stores a user's saved Data Lake SQL query or Visual IA Perspective config."""

    class Kind(models.TextChoices):
        SQL_QUERY = "sql_query", "Consulta SQL"
        VISUAL_AI = "visual_ai", "Visual IA"

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="saved_analyses",
    )
    kind = models.CharField(max_length=24, choices=Kind.choices)
    title = models.CharField(max_length=160)
    sql_query = models.TextField(blank=True, default="")
    table_name = models.CharField(max_length=160, blank=True, default="")
    perspective_config = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]
        verbose_name_plural = "saved analyses"

    def __str__(self) -> str:
        return f"{self.title} ({self.get_kind_display()})"


class Report(models.Model):
    """Stores a multi-tab report belonging to a user."""

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="reports",
    )
    title = models.CharField(max_length=160)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]

    def __str__(self) -> str:
        return f"{self.title} ({self.user.email})"


class ReportTab(models.Model):
    """Stores an individual tab configuration inside a [Report]."""

    report = models.ForeignKey(
        Report,
        on_delete=models.CASCADE,
        related_name="tabs",
    )
    title = models.CharField(max_length=160)
    table_name = models.CharField(max_length=160)
    perspective_config = models.JSONField(default=dict, blank=True)
    order = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ["order", "id"]

    def __str__(self) -> str:
        return f"{self.title} ({self.table_name})"


class ReportShare(models.Model):
    """Grants a [User] access to a [Report] (managed by Admin or owner)."""

    report = models.ForeignKey(
        Report,
        on_delete=models.CASCADE,
        related_name="shares",
    )
    shared_with = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="shared_reports",
    )
    can_edit = models.BooleanField(default=False)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        unique_together = ("report", "shared_with")
        ordering = ["-created_at"]

    def __str__(self) -> str:
        return f"{self.report.title} -> {self.shared_with.email}"


class DashboardCanvas(models.Model):
    """Stores a user-created SliverDashboard layout and metadata."""

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="dashboards",
    )
    title = models.CharField(max_length=160)
    description = models.TextField(blank=True, default="")
    icon_name = models.CharField(max_length=64, blank=True, default="dashboard")
    category = models.CharField(max_length=64, default="geral")
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]

    def __str__(self) -> str:
        return f"{self.title} ({self.user.email})"


class DashboardCanvasItem(models.Model):
    """Stores an individual card's layout coordinates and data source in a [DashboardCanvas]."""

    dashboard = models.ForeignKey(
        DashboardCanvas,
        on_delete=models.CASCADE,
        related_name="items",
    )
    item_id = models.CharField(max_length=64)
    title = models.CharField(max_length=160)
    table_name = models.CharField(max_length=160)
    perspective_config = models.JSONField(default=dict, blank=True)
    x = models.IntegerField(default=0)
    y = models.IntegerField(default=0)
    w = models.IntegerField(default=4)
    h = models.IntegerField(default=3)

    class Meta:
        ordering = ["y", "x", "id"]

    def __str__(self) -> str:
        return f"{self.title} ({self.w}x{self.h})"


class DashboardShare(models.Model):
    """Shares a [DashboardCanvas] with another [User] respecting agency/role rules."""

    dashboard = models.ForeignKey(
        DashboardCanvas,
        on_delete=models.CASCADE,
        related_name="shares",
    )
    shared_with = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="shared_dashboards",
    )
    can_edit = models.BooleanField(default=False)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        unique_together = ("dashboard", "shared_with")
        ordering = ["-created_at"]

    def __str__(self) -> str:
        return f"{self.dashboard.title} -> {self.shared_with.email}"


class DashboardFavorite(models.Model):
    """Per-user bookmark/favorite for a [DashboardCanvas]."""

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="favorite_dashboards",
    )
    dashboard = models.ForeignKey(
        DashboardCanvas,
        on_delete=models.CASCADE,
        related_name="favorites",
    )
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        unique_together = ("user", "dashboard")
        ordering = ["-created_at"]

    def __str__(self) -> str:
        return f"★ {self.user.email} -> {self.dashboard.title}"


class AuditLog(models.Model):
    """Records all user actions across the platform."""

    user = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="audit_logs",
    )
    user_email = models.CharField(max_length=255, blank=True, default="")
    method = models.CharField(max_length=16)
    path = models.CharField(max_length=512)
    event_type = models.CharField(max_length=48, default="api_request")
    details = models.TextField(blank=True, default="")
    status_code = models.PositiveIntegerField(default=200)
    ip_address = models.CharField(max_length=64, blank=True, default="")
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-created_at"]

    def __str__(self) -> str:
        return f"[{self.method}] {self.path} ({self.status_code})"


class InflationAnalysis(models.Model):
    """Stores configuration and metadata for YtD/YoY/MoM inflation MVs."""

    MISSING_DATA_CHOICES = [
        ("ignore", "Ignorar lacunas (NULL)"),
        ("ffill", "Forward-Fill (último valor)"),
        ("zero", "Preencher com 0"),
    ]

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="inflation_analyses",
    )
    name = models.CharField(max_length=160)
    mv_name = models.CharField(max_length=160)
    table_name = models.CharField(max_length=160)
    match_columns = models.JSONField(default=list)
    descriptive_columns = models.JSONField(default=list)
    year_column = models.CharField(max_length=128)
    month_column = models.CharField(max_length=128)
    metric_column = models.CharField(max_length=128)
    metric_columns = models.JSONField(default=list, blank=True)
    aggregation = models.CharField(max_length=16, default="AVG")
    missing_data_strategy = models.CharField(
        max_length=16,
        choices=MISSING_DATA_CHOICES,
        default="ignore",
    )
    ytd_anchor_year = models.PositiveIntegerField(null=True, blank=True)
    ytd_anchor_month = models.PositiveIntegerField(null=True, blank=True)
    sql_definition = models.TextField(blank=True, default="")
    row_count = models.PositiveIntegerField(default=0)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]

    def __str__(self) -> str:
        return f"{self.name} ({self.mv_name})"


class StatisticalAnalysis(models.Model):
    """Stores configuration and metadata for saved statistical analyses (SARIMA/SARIMAX, PCA, Correlation, KDE/PDF)."""

    ANALYSIS_TYPE_CHOICES = [
        ("sarimax", "SARIMA / SARIMAX"),
        ("pca", "PCA"),
        ("correlation", "Correlação"),
        ("kde_pdf", "KDE & PDF"),
        ("kde_2d", "KDE 2D (Contorno)"),
    ]

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="statistical_analyses",
    )
    name = models.CharField(max_length=160)
    analysis_type = models.CharField(max_length=32, choices=ANALYSIS_TYPE_CHOICES)
    table_name = models.CharField(max_length=160)
    target_column = models.CharField(max_length=128, blank=True, default="")
    feature_columns = models.JSONField(default=list)
    descriptive_columns = models.JSONField(default=list)
    params = models.JSONField(default=dict)
    output_table = models.CharField(max_length=160, blank=True, default="")
    summary_metrics = models.JSONField(default=dict)
    row_count = models.PositiveIntegerField(default=0)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]

    def __str__(self) -> str:
        return f"{self.name} ({self.analysis_type})"




class StatisticalMethodology(models.Model):
    """MetricGate-style reusable statistical methodology with Markdown docs and executable template."""

    ENGINE_CHOICES = [
        ("builtin", "Nativo"),
        ("python", "Python (NumPy/Pandas)"),
        ("r", "R (Rscript)"),
        ("sql", "SQL (DuckDB)"),
    ]

    CATEGORY_CHOICES = [
        ("time_series", "Séries Temporais"),
        ("multivariate", "Análise Multivariada"),
        ("distributions", "Distribuições"),
        ("regression", "Regressão & Econometria"),
        ("hypothesis_testing", "Testes de Hipótese"),
        ("custom", "Customizada"),
    ]

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="statistical_methodologies",
    )
    name = models.CharField(max_length=160)
    category = models.CharField(
        max_length=64,
        choices=CATEGORY_CHOICES,
        default="custom",
    )
    summary = models.CharField(max_length=320, blank=True, default="")
    engine = models.CharField(
        max_length=24,
        choices=ENGINE_CHOICES,
        default="python",
    )
    builtin_type = models.CharField(max_length=32, blank=True, default="")
    documentation_md = models.TextField(blank=True, default="")
    code_template = models.TextField(blank=True, default="")
    default_params = models.JSONField(default=dict)
    is_public = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]

    def __str__(self) -> str:
        return f"{self.name} ({self.category})"


class StatisticalMethodologyField(models.Model):
    """Defines a customizable input widget or column selector for a StatisticalMethodology."""

    FIELD_TYPE_CHOICES = [
        ("column", "Coluna Única"),
        ("multiColumn", "Múltiplas Colunas"),
        ("number", "Número"),
        ("text", "Texto"),
        ("boolean", "Booleano"),
        ("select", "Lista de Opções"),
    ]

    methodology = models.ForeignKey(
        StatisticalMethodology,
        on_delete=models.CASCADE,
        related_name="input_fields",
    )
    key = models.CharField(max_length=80)
    label = models.CharField(max_length=160)
    field_type = models.CharField(
        max_length=24,
        choices=FIELD_TYPE_CHOICES,
        default="text",
    )
    required = models.BooleanField(default=False)
    default_value = models.JSONField(null=True, blank=True)
    options = models.JSONField(default=list, blank=True)
    hint = models.CharField(max_length=255, blank=True, default="")
    width = models.FloatField(null=True, blank=True)
    order = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ["order", "id"]

    def __str__(self) -> str:
        return f"{self.methodology.name} :: {self.key} ({self.field_type})"


class RepositoryNode(MP_Node):
    """Hierarchical file/folder node (django-treebeard MP_Node) for organizing
    SQL queries, visualizations, reports, dashboards, workspaces, and analyses.
    """

    NODE_TYPE_CHOICES = [
        ("folder", "Pasta"),
        ("sql_query", "Consulta SQL"),
        ("visual_ai", "Visualização"),
        ("report", "Relatório"),
        ("dashboard", "Dashboard"),
        ("workspace", "Workspace"),
        ("inflation", "Análise de Inflação"),
        ("statistical", "Análise Estatística"),
        ("methodology", "Metodologia Estatística"),
        ("notebook", "Notebook (.ipynb)"),
    ]

    owner = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="repository_nodes",
    )
    name = models.CharField(max_length=180)
    node_type = models.CharField(
        max_length=24,
        choices=NODE_TYPE_CHOICES,
        default="folder",
    )
    description = models.TextField(blank=True, default="")
    icon = models.CharField(max_length=48, blank=True, default="")
    color = models.CharField(max_length=24, blank=True, default="")
    resource_id = models.PositiveIntegerField(null=True, blank=True)
    metadata = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    def __str__(self) -> str:
        return f"[{self.node_type}] {self.name} ({self.owner.email})"


_RESOURCE_NODE_TYPE_MAP = {
    Report: ("report",),
    DashboardCanvas: ("dashboard",),
    Client: ("workspace",),
    InflationAnalysis: ("inflation",),
    StatisticalAnalysis: ("statistical",),
    StatisticalMethodology: ("methodology",),
    SavedAnalysis: ("sql_query", "visual_ai"),
}


def _cleanup_repository_nodes(sender, instance, **kwargs):
    node_types = _RESOURCE_NODE_TYPE_MAP.get(sender)
    if not node_types or not instance.pk:
        return
    for node in RepositoryNode.objects.filter(
        node_type__in=node_types, resource_id=instance.pk
    ):
        node.delete()


for _model_cls in _RESOURCE_NODE_TYPE_MAP:
    post_delete.connect(_cleanup_repository_nodes, sender=_model_cls)


class ApiEndpointSource(models.Model):
    """Stores a user-configured external API endpoint (HTTP GET or WebSocket)
    for visualization inside PerspectiveViewer with SSRF and secret protection.
    """

    ENDPOINT_TYPE_CHOICES = [
        ("get", "HTTP GET"),
        ("websocket", "WebSocket"),
    ]
    AUTH_TYPE_CHOICES = [
        ("none", "Sem autenticação"),
        ("bearer", "Bearer Token"),
        ("api_key", "API Key (Header)"),
        ("basic", "Basic Auth"),
    ]

    owner = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="api_endpoints",
    )
    name = models.CharField(max_length=160)
    description = models.TextField(blank=True, default="")
    url = models.CharField(max_length=512)
    endpoint_type = models.CharField(
        max_length=16,
        choices=ENDPOINT_TYPE_CHOICES,
        default="get",
    )
    auth_type = models.CharField(
        max_length=16,
        choices=AUTH_TYPE_CHOICES,
        default="none",
    )
    auth_header_name = models.CharField(
        max_length=80,
        blank=True,
        default="Authorization",
    )
    auth_secret = models.TextField(blank=True, default="")
    custom_headers = models.JSONField(default=dict, blank=True)
    query_params = models.JSONField(default=dict, blank=True)
    data_path = models.CharField(max_length=160, blank=True, default="")
    ws_subscribe_message = models.TextField(blank=True, default="")
    max_rows = models.PositiveIntegerField(default=2000)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]

    def __str__(self) -> str:
        return f"[{self.endpoint_type.upper()}] {self.name} ({self.owner.email})"


class DataSyncJob(models.Model):
    """Scheduled external database ingestion job into DuckDB with cascade refresh."""

    SOURCE_TYPE_CHOICES = [
        ("bigquery", "Google BigQuery"),
        ("oracle", "Oracle Database"),
        ("sqlserver", "SQL Server"),
        ("postgres", "PostgreSQL"),
        ("mysql", "MySQL"),
        ("demo_csv", "CSV / Base Local"),
    ]
    STATUS_CHOICES = [
        ("idle", "Aguardando"),
        ("running", "Executando"),
        ("success", "Sucesso"),
        ("error", "Erro"),
    ]

    created_by = models.ForeignKey(
        User,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="data_sync_jobs",
    )
    name = models.CharField(max_length=160)
    source_type = models.CharField(
        max_length=24,
        choices=SOURCE_TYPE_CHOICES,
        default="bigquery",
    )
    connection_config = models.JSONField(default=dict, blank=True)
    auth_secret = models.TextField(blank=True, default="")
    source_query = models.TextField(blank=True, default="")
    target_table = models.CharField(max_length=128)
    frequency_minutes = models.PositiveIntegerField(default=60)
    is_active = models.BooleanField(default=True)
    cascade_views = models.BooleanField(default=True)
    cascade_analyses = models.BooleanField(default=True)
    last_run_at = models.DateTimeField(null=True, blank=True)
    next_run_at = models.DateTimeField(null=True, blank=True)
    last_status = models.CharField(
        max_length=16,
        choices=STATUS_CHOICES,
        default="idle",
    )
    last_duration_ms = models.FloatField(default=0.0)
    last_rows_loaded = models.PositiveIntegerField(default=0)
    last_cascade_summary = models.JSONField(default=dict, blank=True)
    last_error = models.TextField(blank=True, default="")
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]

    def __str__(self) -> str:
        return f"[{self.source_type}] {self.name} -> {self.target_table}"


class DataSyncRunLog(models.Model):
    """Execution history log for a [DataSyncJob] including cascade details."""

    job = models.ForeignKey(
        DataSyncJob,
        on_delete=models.CASCADE,
        related_name="run_logs",
    )
    started_at = models.DateTimeField(auto_now_add=True)
    finished_at = models.DateTimeField(null=True, blank=True)
    status = models.CharField(max_length=16, default="success")
    rows_loaded = models.PositiveIntegerField(default=0)
    duration_ms = models.FloatField(default=0.0)
    cascaded_mvs = models.JSONField(default=list, blank=True)
    cascaded_views = models.JSONField(default=list, blank=True)
    cascaded_analyses = models.JSONField(default=list, blank=True)
    error_message = models.TextField(blank=True, default="")

    class Meta:
        ordering = ["-started_at"]

    def __str__(self) -> str:
        return f"{self.job.name} ({self.status}) @ {self.started_at}"


class NotebookDocument(models.Model):
    """Stores a JupyterLab-compatible (.ipynb / nbformat v4.5) notebook."""

    KERNEL_CHOICES = [
        ("python", "Python 3"),
        ("r", "R"),
    ]

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="notebooks",
    )
    title = models.CharField(max_length=180, default="Novo Notebook")
    description = models.TextField(blank=True, default="")
    kernel = models.CharField(
        max_length=16,
        choices=KERNEL_CHOICES,
        default="python",
    )
    nbformat_json = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]

    def __str__(self) -> str:
        return f"[{self.kernel}] {self.title} ({self.user.email})"


def _cleanup_notebook_repository_nodes(sender, instance, **kwargs):
    if not instance.pk:
        return
    for node in RepositoryNode.objects.filter(
        node_type="notebook", resource_id=instance.pk
    ):
        node.delete()


post_delete.connect(_cleanup_notebook_repository_nodes, sender=NotebookDocument)


def _notebook_workspace_upload_path(instance, filename: str) -> str:
    import os
    import re

    base = os.path.basename(filename or "arquivo")
    safe = re.sub(r"[^a-zA-Z0-9._-]", "_", base)[:120] or "arquivo"
    return f"notebook_workspaces/user_{instance.user_id}/nb_{instance.notebook_id}/{safe}"


class NotebookWorkspaceFile(models.Model):
    """Per-user, per-notebook uploaded local data file usable inside Python & R cells."""

    notebook = models.ForeignKey(
        NotebookDocument,
        on_delete=models.CASCADE,
        related_name="workspace_files",
    )
    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="notebook_workspace_files",
    )
    filename = models.CharField(max_length=160)
    content_type = models.CharField(max_length=120, blank=True, default="")
    size_bytes = models.PositiveIntegerField(default=0)
    file = models.FileField(upload_to=_notebook_workspace_upload_path)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-created_at"]
        unique_together = ("notebook", "user", "filename")

    def __str__(self) -> str:
        return f"{self.filename} (user={self.user_id}, nb={self.notebook_id})"


def _cleanup_workspace_file_on_delete(sender, instance, **kwargs):
    if instance.file:
        try:
            instance.file.delete(save=False)
        except Exception:
            pass


post_delete.connect(_cleanup_workspace_file_on_delete, sender=NotebookWorkspaceFile)


class NotebookSchedule(models.Model):
    """Scheduled periodic execution definition for a NotebookDocument."""

    SCHEDULE_TYPE_CHOICES = [
        ("interval", "Intervalo (minutos)"),
        ("daily", "Diário (HH:MM UTC)"),
    ]

    STATUS_CHOICES = [
        ("idle", "Idle"),
        ("success", "Success"),
        ("error", "Error"),
        ("blocked", "Blocked"),
        ("skipped", "Skipped"),
    ]

    notebook = models.ForeignKey(
        NotebookDocument,
        on_delete=models.CASCADE,
        related_name="schedules",
    )
    owner = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name="notebook_schedules",
    )
    name = models.CharField(max_length=120)
    schedule_type = models.CharField(
        max_length=16, choices=SCHEDULE_TYPE_CHOICES, default="interval"
    )
    frequency_minutes = models.PositiveIntegerField(default=60)
    time_of_day = models.CharField(max_length=8, blank=True, null=True)
    timeout_seconds = models.PositiveIntegerField(default=60)
    is_active = models.BooleanField(default=True)
    next_run_at = models.DateTimeField(blank=True, null=True, db_index=True)
    last_run_at = models.DateTimeField(blank=True, null=True)
    last_status = models.CharField(
        max_length=16, choices=STATUS_CHOICES, default="idle"
    )
    last_duration_ms = models.FloatField(blank=True, null=True)
    last_error = models.TextField(blank=True, default="")
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]

    def __str__(self) -> str:
        return f"{self.name} (nb={self.notebook_id}, {self.schedule_type})"


class NotebookScheduleRun(models.Model):
    """Execution history entry for a scheduled or manual NotebookSchedule run."""

    TRIGGER_CHOICES = [
        ("scheduled", "Scheduled"),
        ("manual", "Manual"),
    ]

    schedule = models.ForeignKey(
        NotebookSchedule,
        on_delete=models.CASCADE,
        related_name="runs",
    )
    trigger = models.CharField(
        max_length=16, choices=TRIGGER_CHOICES, default="scheduled"
    )
    status = models.CharField(max_length=16, default="success")
    cells_total = models.PositiveIntegerField(default=0)
    cells_ok = models.PositiveIntegerField(default=0)
    cells_error = models.PositiveIntegerField(default=0)
    duration_ms = models.FloatField(default=0.0)
    error_summary = models.TextField(blank=True, default="")
    started_at = models.DateTimeField()
    finished_at = models.DateTimeField()

    class Meta:
        ordering = ["-started_at"]

    def __str__(self) -> str:
        return f"{self.schedule_id} ({self.status}) @ {self.started_at}"


class AccessProfile(models.Model):
    """Modular RBAC access profile assignable to multiple users (M2M).

    A user's effective access is the union of all active assigned profiles:
    - `allowed_modules`: frontend/backend module route keys (e.g. `["/dashboard", "/notebooks"]` or `["*"]`).
    - `allowed_tables`: DuckDB table names (or `["*"]` for all tables).
    - `permissions`: map of action permission booleans (e.g. `{"can_edit_dashboards": True}`).
    """

    name = models.CharField(max_length=120, unique=True)
    description = models.TextField(blank=True, default="")
    is_active = models.BooleanField(default=True)
    allowed_modules = models.JSONField(default=list, blank=True)
    allowed_tables = models.JSONField(default=list, blank=True)
    permissions = models.JSONField(default=dict, blank=True)
    users = models.ManyToManyField(
        User,
        blank=True,
        related_name="access_profiles",
    )
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["name"]

    def __str__(self) -> str:
        return self.name


class MediaChannel(models.Model):
    """Registered media channel linked to DuckDB tables for summary dashboards."""

    name = models.CharField(max_length=120, unique=True)
    code = models.SlugField(max_length=64, unique=True)
    description = models.TextField(blank=True, default="")
    color_hex = models.CharField(max_length=16, default="#6366F1")
    icon_name = models.CharField(max_length=64, default="campaign")
    source_tables = models.JSONField(default=list, blank=True)
    analytics_config = models.JSONField(default=dict, blank=True)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["name"]

    def __str__(self) -> str:
        return f"{self.name} ({self.code})"


class ClientMediaLink(models.Model):
    """Links a Client to a MediaChannel with client-specific DuckDB source tables."""

    client = models.ForeignKey(
        Client,
        on_delete=models.CASCADE,
        related_name="media_links",
    )
    media_channel = models.ForeignKey(
        MediaChannel,
        on_delete=models.CASCADE,
        related_name="client_links",
    )
    source_tables = models.JSONField(default=list, blank=True)
    analytics_config = models.JSONField(default=dict, blank=True)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["client__name", "media_channel__name"]
        unique_together = [("client", "media_channel")]

    def __str__(self) -> str:
        return f"{self.client.name} ↔ {self.media_channel.name}"
