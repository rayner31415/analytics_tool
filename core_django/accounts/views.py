from django.db.models import Count, Q
from django.utils import timezone
from datetime import timedelta
from rest_framework import filters, permissions, viewsets
from rest_framework.decorators import action
from rest_framework.pagination import PageNumberPagination
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.views import TokenObtainPairView

from .api_proxy import fetch_get_endpoint, validate_external_url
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
    DashboardFavorite,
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
    User,
)
from .permissions import (
    DASHBOARD_EDITOR_ROLES,
    CanEditDashboards,
    CanManageUsers,
    IsAdminOrReadOnly,
)
from .serializers import (
    AgencySerializer,
    ApiEndpointSourceSerializer,
    AuditLogSerializer,
    ChatConversationSerializer,
    ChatMessageSerializer,
    ClientSerializer,
    CountrySerializer,
    CustomTokenObtainPairSerializer,
    DashboardCanvasSerializer,
    DataSyncJobSerializer,
    DataSyncRunLogSerializer,
    InflationAnalysisSerializer,
    NotebookDocumentSerializer,
    NotebookWorkspaceFileSerializer,
    ReportSerializer,
    RepositoryNodeSerializer,
    SavedAnalysisSerializer,
    StatisticalAnalysisSerializer,
    StatisticalMethodologySerializer,
    UserSerializer,
    resolve_user_allowed_tables,
)


class CustomTokenObtainPairView(TokenObtainPairView):
    serializer_class = CustomTokenObtainPairSerializer
    permission_classes = [permissions.AllowAny]


class CountryViewSet(viewsets.ModelViewSet):
    queryset = Country.objects.all()
    serializer_class = CountrySerializer
    permission_classes = [IsAdminOrReadOnly]
    filter_backends = [filters.SearchFilter]
    search_fields = ["name", "code"]


class AgencyViewSet(viewsets.ModelViewSet):
    serializer_class = AgencySerializer
    permission_classes = [IsAdminOrReadOnly]
    filter_backends = [filters.SearchFilter]
    search_fields = ["name", "code", "country__name"]

    def get_queryset(self):
        user = self.request.user
        base_qs = Agency.objects.select_related("country").prefetch_related(
            "clients", "users"
        )
        if user.is_superuser or user.role in {
            User.Role.ADMIN,
            User.Role.MANAGER_GLOBAL,
        }:
            return base_qs
        if user.agency_id:
            return base_qs.filter(id=user.agency_id)
        return base_qs.none()

    @action(detail=True, methods=["post"])
    def assign_clients(self, request, pk=None):
        """Admin assigns a list of client IDs to this agency (N:N)."""
        if not (request.user.is_superuser or request.user.role == User.Role.ADMIN):
            return Response({"detail": "Apenas Admin pode atribuir clientes."}, status=403)
        agency = self.get_object()
        client_ids = request.data.get("client_ids", [])
        clients = Client.objects.filter(id__in=client_ids)
        agency.clients.set(clients)
        return Response(self.get_serializer(agency).data)

    @action(detail=True, methods=["post"])
    def assign_users(self, request, pk=None):
        """Admin assigns users to this agency."""
        if not (request.user.is_superuser or request.user.role == User.Role.ADMIN):
            return Response({"detail": "Apenas Admin pode atribuir usuários."}, status=403)
        agency = self.get_object()
        user_ids = [int(uid) for uid in request.data.get("user_ids", [])]
        User.objects.filter(agency=agency).exclude(id__in=user_ids).update(agency=None)
        User.objects.filter(id__in=user_ids).update(agency=agency)
        return Response(self.get_serializer(agency).data)


class ClientViewSet(viewsets.ModelViewSet):
    serializer_class = ClientSerializer
    permission_classes = [IsAdminOrReadOnly]
    filter_backends = [filters.SearchFilter]
    search_fields = ["name", "code", "agencies__name", "agencies__country__name"]

    def get_queryset(self):
        from .client_access import resolve_accessible_clients

        qs, _ = resolve_accessible_clients(self.request.user)
        return qs


class UserViewSet(viewsets.ModelViewSet):
    serializer_class = UserSerializer
    permission_classes = [CanManageUsers]
    filter_backends = [filters.SearchFilter]
    search_fields = ["username", "email", "first_name", "last_name", "role"]

    def get_queryset(self):
        user = self.request.user
        base_qs = User.objects.select_related("country", "agency").all()
        if user.is_superuser or user.role in {
            User.Role.ADMIN,
            User.Role.MANAGER_GLOBAL,
        }:
            return base_qs
        if user.agency_id:
            return base_qs.filter(agency_id=user.agency_id)
        return base_qs.filter(id=user.id)

    @action(
        detail=False,
        methods=["get"],
        permission_classes=[permissions.IsAuthenticated],
    )
    def me(self, request):
        serializer = self.get_serializer(request.user)
        return Response(serializer.data)

    @action(
        detail=False,
        methods=["get"],
        permission_classes=[permissions.IsAuthenticated],
    )
    def effective_tables(self, request):
        """Returns the effective DuckDB tables this user is allowed to access."""
        tables = resolve_user_allowed_tables(request.user)
        return Response(
            {
                "is_admin": tables is None,
                "allowed_tables": tables,
            }
        )

    @action(
        detail=True,
        methods=["post"],
        url_path="set-clients",
        permission_classes=[CanManageUsers],
    )
    def set_clients(self, request, pk=None):
        """Assigns explicit clients to a user (empty list restores agency inheritance)."""
        target_user = self.get_object()
        raw_ids = request.data.get("client_ids", [])
        if not isinstance(raw_ids, list):
            return Response(
                {"detail": "client_ids deve ser uma lista de IDs."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        valid_clients = Client.objects.filter(id__in=raw_ids)
        target_user.assigned_clients.set(valid_clients)

        AuditLog.objects.create(
            user=request.user if request.user.is_authenticated else None,
            user_email=getattr(request.user, "email", "") or "",
            event_type="user_clients_updated",
            method=request.method or "POST",
            path=request.path or "",
            status_code=200,
            details=(
                f"Usuário '{target_user.email}' | "
                f"assigned_clients={list(valid_clients.values_list('name', flat=True))}"
            )[:1800],
        )

        from .client_access import resolve_accessible_clients

        _, access_source = resolve_accessible_clients(target_user)
        return Response(
            {
                "user_id": target_user.id,
                "assigned_clients": list(
                    target_user.assigned_clients.values_list("id", flat=True)
                ),
                "assigned_client_names": list(
                    target_user.assigned_clients.values_list("name", flat=True)
                ),
                "client_access_source": access_source,
            }
        )

    @action(detail=True, methods=["get", "post"])
    def access(self, request, pk=None):
        """Admin inspects or updates a user's agency, report shares, and dashboard shares."""
        if not (request.user.is_superuser or request.user.role == User.Role.ADMIN):
            return Response(
                {"detail": "Apenas Admin pode gerenciar acessos de usuários."},
                status=403,
            )
        target_user = self.get_object()
        if request.method == "GET":
            return Response(
                {
                    "user_id": target_user.id,
                    "agency_id": target_user.agency_id,
                    "report_ids": list(
                        ReportShare.objects.filter(shared_with=target_user).values_list(
                            "report_id", flat=True
                        )
                    ),
                    "dashboard_ids": list(
                        DashboardShare.objects.filter(
                            shared_with=target_user
                        ).values_list("dashboard_id", flat=True)
                    ),
                }
            )

        if "agency_id" in request.data:
            agency_id = request.data.get("agency_id")
            target_user.agency_id = int(agency_id) if agency_id else None
            target_user.save(update_fields=["agency"])

        if "allowed_tables" in request.data:
            raw_tables = request.data.get("allowed_tables") or []
            target_user.allowed_tables = [
                str(t).strip() for t in raw_tables if str(t).strip()
            ]
            target_user.save(update_fields=["allowed_tables"])

        can_edit = bool(request.data.get("can_edit", False))
        if can_edit and target_user.role not in DASHBOARD_EDITOR_ROLES:
            can_edit = False

        if "report_ids" in request.data:
            report_ids = {int(rid) for rid in (request.data.get("report_ids") or [])}
            ReportShare.objects.filter(shared_with=target_user).exclude(
                report_id__in=report_ids
            ).delete()
            for rid in report_ids:
                if Report.objects.filter(id=rid).exists():
                    ReportShare.objects.update_or_create(
                        report_id=rid,
                        shared_with=target_user,
                        defaults={"can_edit": can_edit},
                    )

        if "dashboard_ids" in request.data:
            dashboard_ids = {
                int(did) for did in (request.data.get("dashboard_ids") or [])
            }
            DashboardShare.objects.filter(shared_with=target_user).exclude(
                dashboard_id__in=dashboard_ids
            ).delete()
            for did in dashboard_ids:
                if DashboardCanvas.objects.filter(id=did).exists():
                    DashboardShare.objects.update_or_create(
                        dashboard_id=did,
                        shared_with=target_user,
                        defaults={"can_edit": can_edit},
                    )

        return Response(
            {
                "user_id": target_user.id,
                "agency_id": target_user.agency_id,
                "allowed_tables": target_user.allowed_tables,
                "effective_allowed_tables": resolve_user_allowed_tables(target_user),
                "report_ids": list(
                    ReportShare.objects.filter(shared_with=target_user).values_list(
                        "report_id", flat=True
                    )
                ),
                "dashboard_ids": list(
                    DashboardShare.objects.filter(shared_with=target_user).values_list(
                        "dashboard_id", flat=True
                    )
                ),
            }
        )

    @action(
        detail=False,
        methods=["get", "put", "patch"],
        url_path="me/background",
        permission_classes=[permissions.IsAuthenticated],
    )
    def my_background(self, request):
        """Gets or updates the authenticated user's default background image."""
        import re

        user = request.user
        if request.method == "GET":
            return Response(
                {
                    "asset_path": user.default_background_asset or "assets/images/bg21.jpg",
                    "custom_data_url": user.default_background_custom or "",
                }
            )

        asset_path = str(request.data.get("asset_path") or "").strip()
        custom_data_url = str(request.data.get("custom_data_url") or "").strip()
        filename = str(request.data.get("filename") or "").lower()

        if custom_data_url:
            if re.search(
                r"\b(rino|rinoceronte|rinocerontes|rhino|rhinos|rhinoceros|diceros|ceratotherium)\b",
                filename,
            ):
                return Response(
                    {"detail": "Imagem bloqueada: conteúdo com rinoceronte não é permitido."},
                    status=400,
                )
            if len(custom_data_url) > 6 * 1024 * 1024:
                return Response(
                    {"detail": "A imagem enviada excede o limite de 4 MB."},
                    status=400,
                )
            user.default_background_custom = custom_data_url
            user.default_background_asset = ""
        elif asset_path:
            user.default_background_asset = asset_path[:255]
            user.default_background_custom = ""
        else:
            return Response(
                {"detail": "Informe 'asset_path' ou 'custom_data_url'."},
                status=400,
            )

        user.save(
            update_fields=["default_background_asset", "default_background_custom"]
        )
        return Response(
            {
                "asset_path": user.default_background_asset,
                "custom_data_url": user.default_background_custom,
            }
        )

    @action(detail=True, methods=["post"], url_path="toggle_active")
    def toggle_active(self, request, pk=None):
        """Enables or disables a user account. Disabled users cannot access any API or query."""
        if not (request.user.is_superuser or request.user.role == User.Role.ADMIN):
            return Response(
                {"detail": "Apenas Admin pode ativar ou desativar usuários."},
                status=403,
            )
        target = self.get_object()
        if target.id == request.user.id:
            return Response(
                {"detail": "Você não pode desativar a sua própria conta."},
                status=400,
            )
        target.is_active = not target.is_active
        target.save(update_fields=["is_active"])
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method="POST",
            path=f"/api/users/{target.id}/toggle_active/",
            event_type="user_status_change",
            details=f"Usuário {target.email} {'ativado' if target.is_active else 'desativado'} por {request.user.email}.",
            status_code=200,
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response(
            {
                "id": target.id,
                "email": target.email,
                "is_active": target.is_active,
            }
        )


class ChatConversationViewSet(viewsets.ModelViewSet):
    serializer_class = ChatConversationSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        return ChatConversation.objects.prefetch_related("messages").filter(
            user=self.request.user
        )

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)

    @action(detail=True, methods=["post"])
    def add_message(self, request, pk=None):
        conversation = self.get_object()
        role = str(request.data.get("role", "user")).strip().lower()
        if role not in (ChatMessage.SenderRole.USER, ChatMessage.SenderRole.ASSISTANT):
            return Response(
                {"detail": "Papel inválido. Use 'user' ou 'assistant'."},
                status=400,
            )
        content = str(request.data.get("content", ""))
        if not content.strip():
            return Response(
                {"detail": "O conteúdo da mensagem não pode estar vazio."},
                status=400,
            )
        msg = ChatMessage.objects.create(
            conversation=conversation,
            role=role,
            content=content,
        )
        conversation.save(update_fields=["updated_at"])
        return Response(ChatMessageSerializer(msg).data, status=201)


class DashboardCanvasViewSet(viewsets.ModelViewSet):
    serializer_class = DashboardCanvasSerializer
    permission_classes = [CanEditDashboards]
    filter_backends = [filters.SearchFilter]
    search_fields = ["title", "description", "category"]

    def get_queryset(self):
        qs = (
            DashboardCanvas.objects.prefetch_related("items", "shares")
            .filter(Q(user=self.request.user) | Q(shares__shared_with=self.request.user))
            .distinct()
        )
        category = self.request.query_params.get("category")
        if category and category != "todos":
            qs = qs.filter(category=category)
        return qs

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)

    @action(detail=True, methods=["post"])
    def share(self, request, pk=None):
        dashboard = self.get_object()
        if dashboard.user_id != request.user.id and request.user.role != User.Role.ADMIN:
            return Response(
                {"detail": "Apenas o dono ou Admin pode compartilhar este dashboard."},
                status=403,
            )

        target_id = request.data.get("user_id")
        can_edit = bool(request.data.get("can_edit", False))
        try:
            target_user = User.objects.get(id=target_id)
        except User.DoesNotExist:
            return Response({"detail": "Usuário não encontrado."}, status=404)

        # Restrição de agência: usuários de uma agência só compartilham na mesma agência
        if (
            request.user.role not in {User.Role.ADMIN, User.Role.MANAGER_GLOBAL}
            and request.user.agency_id != target_user.agency_id
        ):
            return Response(
                {"detail": "Você só pode compartilhar com usuários da sua agência."},
                status=403,
            )

        if can_edit and target_user.role not in DASHBOARD_EDITOR_ROLES:
            can_edit = False

        share_obj, _ = DashboardShare.objects.update_or_create(
            dashboard=dashboard,
            shared_with=target_user,
            defaults={"can_edit": can_edit},
        )
        return Response(
            {
                "id": share_obj.id,
                "shared_with": target_user.id,
                "shared_with_email": target_user.email,
                "can_edit": share_obj.can_edit,
            },
            status=201,
        )

    @action(detail=True, methods=["delete"], url_path=r"unshare/(?P<user_id>[0-9]+)")
    def unshare(self, request, pk=None, user_id=None):
        dashboard = self.get_object()
        if dashboard.user_id != request.user.id and request.user.role != User.Role.ADMIN:
            return Response({"detail": "Sem permissão."}, status=403)
        DashboardShare.objects.filter(
            dashboard=dashboard, shared_with_id=user_id
        ).delete()
        return Response({"status": "unshared"})


class IsAdminOnly(permissions.BasePermission):
    def has_permission(self, request, view):
        return bool(
            request.user
            and request.user.is_authenticated
            and (request.user.is_superuser or request.user.role == User.Role.ADMIN)
        )


class AuditLogPagination(PageNumberPagination):
    page_size = 25
    page_size_query_param = "page_size"
    max_page_size = 100


class AuditLogViewSet(viewsets.ReadOnlyModelViewSet):
    serializer_class = AuditLogSerializer
    permission_classes = [IsAdminOnly]
    pagination_class = AuditLogPagination
    filter_backends = [filters.SearchFilter]
    search_fields = ["user_email", "path", "method", "event_type", "details", "ip_address"]

    _SQL_EVENT_TYPES = ["sql_query", "sql_error", "malicious_sql"]
    _NOTEBOOK_EVENT_TYPES = [
        "notebook_error",
        "malicious_notebook",
        "malicious_upload",
        "notebook_query",
        "notebook_exec",
    ]
    _ERROR_EVENT_TYPES = ["sql_error", "visual_error", "notebook_error"]
    _MALICIOUS_EVENT_TYPES = [
        "malicious_sql",
        "malicious_notebook",
        "malicious_upload",
        "unauthorized_access",
    ]

    def get_queryset(self):
        qs = AuditLog.objects.all()
        method = self.request.query_params.get("method")
        if method and method != "ALL":
            qs = qs.filter(method=method)

        category = (self.request.query_params.get("category") or "all").strip().lower()
        if category == "sql":
            qs = qs.filter(
                Q(event_type__in=self._SQL_EVENT_TYPES)
                | Q(path__icontains="/query")
                | Q(path__icontains="/sql")
            )
        elif category == "notebooks":
            qs = qs.filter(
                Q(event_type__in=self._NOTEBOOK_EVENT_TYPES)
                | Q(path__icontains="/notebooks")
            )
        elif category == "errors":
            qs = qs.filter(
                Q(event_type__in=self._ERROR_EVENT_TYPES) | Q(status_code__gte=400)
            )
        elif category == "malicious":
            qs = qs.filter(event_type__in=self._MALICIOUS_EVENT_TYPES)
        return qs

    @action(detail=False, methods=["get"])
    def summary(self, request):
        qs = AuditLog.objects.all()
        by_method = list(
            qs.values("method").annotate(count=Count("id")).order_by("-count")
        )
        sql_count = qs.filter(
            Q(event_type__in=self._SQL_EVENT_TYPES)
            | Q(path__icontains="/query")
            | Q(path__icontains="/sql")
        ).count()
        notebook_count = qs.filter(
            Q(event_type__in=self._NOTEBOOK_EVENT_TYPES)
            | Q(path__icontains="/notebooks")
        ).count()
        total_errors = qs.filter(
            Q(event_type__in=self._ERROR_EVENT_TYPES) | Q(status_code__gte=400)
        ).count()
        return Response(
            {
                "total_users": User.objects.count(),
                "total_dashboards": DashboardCanvas.objects.count(),
                "total_reports": Report.objects.count(),
                "dashboard_accesses": qs.filter(
                    path__startswith="/api/dashboards/", method="GET"
                ).count(),
                "report_accesses": qs.filter(
                    path__startswith="/api/reports/", method="GET"
                ).count(),
                "sql_queries_count": sql_count,
                "notebook_events_count": notebook_count,
                "sql_errors": qs.filter(event_type="sql_error").count(),
                "visual_errors": qs.filter(event_type="visual_error").count(),
                "notebook_errors": qs.filter(event_type="notebook_error").count(),
                "total_errors": total_errors,
                "malicious_attempts": qs.filter(
                    event_type__in=self._MALICIOUS_EVENT_TYPES
                ).count(),
                "pending_users": User.objects.filter(is_active=False).count(),
                "total_events": qs.count(),
                "by_method": by_method,
            }
        )

    @action(
        detail=False,
        methods=["post"],
        permission_classes=[permissions.IsAuthenticated],
    )
    def log_event(self, request):
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method=request.data.get("method", "POST"),
            path=request.data.get("path", "/api/query")[:512],
            event_type=request.data.get("event_type", "api_request")[:48],
            details=str(request.data.get("details", ""))[:2000],
            status_code=int(request.data.get("status_code", 200)),
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response({"status": "logged"}, status=201)

    @action(detail=False, methods=["get"])
    def user_activity(self, request):
        user_id = request.query_params.get("user_id")
        try:
            target = User.objects.get(id=user_id)
        except User.DoesNotExist:
            return Response({"detail": "Usuário não encontrado."}, status=404)

        logs = AuditLog.objects.filter(user=target)

        api_sources_map = {
            ep.id: {
                "name": ep.name,
                "endpoint_type": ep.endpoint_type.upper(),
                "url": ep.url,
            }
            for ep in ApiEndpointSource.objects.all()
        }

        def _describe_source(table_name: str) -> dict:
            raw = (table_name or "").strip()
            if raw.startswith("api_source:"):
                ep_id_str = raw.split(":", 1)[1].strip()
                ep_info = api_sources_map.get(int(ep_id_str)) if ep_id_str.isdigit() else None
                if ep_info:
                    return {
                        "table_name": raw,
                        "source_kind": "api_source",
                        "source_label": f"API ({ep_info['endpoint_type']}): {ep_info['name']}",
                        "source_url": ep_info["url"],
                    }
                return {
                    "table_name": raw,
                    "source_kind": "api_source",
                    "source_label": f"API #{ep_id_str}",
                    "source_url": "",
                }
            return {
                "table_name": raw,
                "source_kind": "duckdb_table" if raw else "none",
                "source_label": raw or "—",
                "source_url": "",
            }

        def _extract_plugins(cfg) -> list[str]:
            if not isinstance(cfg, dict):
                return []
            found: list[str] = []
            if isinstance(cfg.get("plugin"), str) and cfg["plugin"].strip():
                found.append(cfg["plugin"].strip())
            viewers = cfg.get("viewers")
            if isinstance(viewers, dict):
                for v in viewers.values():
                    if isinstance(v, dict) and isinstance(v.get("plugin"), str):
                        p = v["plugin"].strip()
                        if p and p not in found:
                            found.append(p)
            return found

        reports_detailed = []
        for rep in Report.objects.filter(user=target).prefetch_related("tabs"):
            elements = []
            sources_seen: dict[str, dict] = {}
            for tab in rep.tabs.all():
                src = _describe_source(tab.table_name)
                if src["table_name"]:
                    sources_seen[src["table_name"]] = src
                elements.append(
                    {
                        "title": tab.title,
                        "element_type": "tab",
                        "order": tab.order,
                        "plugins": _extract_plugins(tab.perspective_config),
                        **src,
                    }
                )
            reports_detailed.append(
                {
                    "id": rep.id,
                    "title": rep.title,
                    "created_at": rep.created_at,
                    "updated_at": rep.updated_at,
                    "elements_count": len(elements),
                    "data_sources": list(sources_seen.values()),
                    "elements": elements,
                }
            )

        dashboards_detailed = []
        for dash in DashboardCanvas.objects.filter(user=target).prefetch_related("items"):
            elements = []
            sources_seen: dict[str, dict] = {}
            for item in dash.items.all():
                cfg = item.perspective_config if isinstance(item.perspective_config, dict) else {}
                widget_type = (
                    cfg.get("widget_type")
                    or ("multi_tab" if isinstance(cfg.get("tabs"), list) else "perspective")
                )
                src = _describe_source(item.table_name)
                if src["table_name"]:
                    sources_seen[src["table_name"]] = src

                sub_sources = []
                if isinstance(cfg.get("tabs"), list):
                    for st in cfg["tabs"]:
                        if isinstance(st, dict) and st.get("table_name"):
                            s_info = _describe_source(str(st["table_name"]))
                            sources_seen[s_info["table_name"]] = s_info
                            sub_sources.append(s_info["source_label"])

                elements.append(
                    {
                        "item_id": item.item_id,
                        "title": item.title,
                        "element_type": str(widget_type),
                        "size": f"{item.w}×{item.h}",
                        "plugins": _extract_plugins(cfg),
                        "sub_sources": sub_sources,
                        **src,
                    }
                )
            dashboards_detailed.append(
                {
                    "id": dash.id,
                    "title": dash.title,
                    "category": dash.category,
                    "description": dash.description,
                    "created_at": dash.created_at,
                    "updated_at": dash.updated_at,
                    "elements_count": len(elements),
                    "data_sources": list(sources_seen.values()),
                    "elements": elements,
                }
            )

        notebooks_detailed = []
        for nb in NotebookDocument.objects.filter(user=target):
            nb_json = nb.nbformat_json if isinstance(nb.nbformat_json, dict) else {}
            raw_cells = nb_json.get("cells") if isinstance(nb_json.get("cells"), list) else []
            code_cells = [c for c in raw_cells if isinstance(c, dict) and c.get("cell_type") == "code"]
            md_cells = [c for c in raw_cells if isinstance(c, dict) and c.get("cell_type") == "markdown"]
            elements = [
                {
                    "title": f"Célula {idx + 1} ({c.get('cell_type', 'code')})",
                    "element_type": str(c.get("cell_type", "code")),
                    "source_label": f"Kernel {nb.kernel.upper()}",
                    "table_name": f"notebook:{nb.id}",
                    "plugins": [nb.kernel],
                }
                for idx, c in enumerate(raw_cells[:25])
                if isinstance(c, dict)
            ]
            notebooks_detailed.append(
                {
                    "id": nb.id,
                    "title": nb.title,
                    "kernel": nb.kernel,
                    "description": nb.description,
                    "created_at": nb.created_at,
                    "updated_at": nb.updated_at,
                    "elements_count": len(raw_cells),
                    "code_cells_count": len(code_cells),
                    "markdown_cells_count": len(md_cells),
                    "data_sources": [
                        {
                            "table_name": f"notebook:{nb.id}",
                            "source_label": f"Notebook {nb.kernel.upper()}",
                        }
                    ],
                    "elements": elements,
                }
            )

        malicious_types = [
            "malicious_sql",
            "malicious_notebook",
            "malicious_upload",
            "unauthorized_access",
        ]
        error_types = ["sql_error", "visual_error", "notebook_error"]

        return Response(
            {
                "user": {
                    "id": target.id,
                    "email": target.email,
                    "username": target.username,
                    "role": target.role,
                    "date_joined": target.date_joined,
                    "last_login": target.last_login,
                },
                "session_stats": {
                    "total_actions": logs.count(),
                    "sql_queries_count": logs.filter(event_type="sql_query").count(),
                    "malicious_count": logs.filter(event_type__in=malicious_types).count(),
                    "errors_count": logs.filter(event_type__in=error_types).count(),
                    "notebooks_count": len(notebooks_detailed),
                },
                "sql_queries": AuditLogSerializer(
                    logs.filter(event_type="sql_query")[:30], many=True
                ).data,
                "malicious_attempts": AuditLogSerializer(
                    logs.filter(event_type__in=malicious_types)[:50], many=True
                ).data,
                "pages_accessed": AuditLogSerializer(
                    logs.filter(method="GET")[:30], many=True
                ).data,
                "reports_created": reports_detailed,
                "dashboards_created": dashboards_detailed,
                "notebooks_created": notebooks_detailed,
            }
        )


class GlobalSearchView(APIView):
    """Modular system-wide search across users, clients, dashboards, and reports."""

    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        from django.db.models import Q

        q = (request.query_params.get("q") or "").strip()
        if not q:
            return Response(
                {"users": [], "clients": [], "dashboards": [], "reports": []}
            )

        users_qs = User.objects.filter(
            Q(email__icontains=q) | Q(username__icontains=q)
        )[:8]
        clients_qs = Client.objects.filter(
            Q(name__icontains=q) | Q(code__icontains=q)
        )[:8]
        dashboards_qs = DashboardCanvas.objects.filter(
            Q(title__icontains=q) | Q(description__icontains=q)
        )[:8]
        reports_qs = Report.objects.filter(title__icontains=q)[:8]

        return Response(
            {
                "users": [
                    {"id": u.id, "title": u.email, "subtitle": u.role}
                    for u in users_qs
                ],
                "clients": [
                    {"id": c.id, "title": c.name, "subtitle": c.code}
                    for c in clients_qs
                ],
                "dashboards": [
                    {
                        "id": d.id,
                        "title": d.title,
                        "subtitle": d.description or d.category,
                        "icon_name": d.icon_name,
                    }
                    for d in dashboards_qs
                ],
                "reports": [
                    {"id": r.id, "title": r.title, "subtitle": "Relatório"}
                    for r in reports_qs
                ],
            }
        )


class InflationAnalysisViewSet(viewsets.ModelViewSet):
    """CRUD for saved YtD/YoY/MoM inflation analysis definitions."""

    serializer_class = InflationAnalysisSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        user = self.request.user
        if user.role in {"admin", "manager_global"}:
            return InflationAnalysis.objects.all()
        return InflationAnalysis.objects.filter(user=user)

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)


class ReportViewSet(viewsets.ModelViewSet):
    serializer_class = ReportSerializer
    permission_classes = [CanEditDashboards]

    def get_queryset(self):
        user = self.request.user
        base_qs = Report.objects.prefetch_related("tabs", "shares")
        if user.is_superuser or user.role == User.Role.ADMIN:
            return base_qs.all()
        return base_qs.filter(
            Q(user=user) | Q(shares__shared_with=user)
        ).distinct()

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)

    @action(detail=True, methods=["post"])
    def duplicate(self, request, pk=None):
        """Clones a Report and all of its tabs into a new Report owned by the user."""
        source = self.get_object()
        new_title = str(request.data.get("title") or f"{source.title} (Cópia)").strip()[:160]
        copy = Report.objects.create(user=request.user, title=new_title)
        for tab in source.tabs.all():
            ReportTab.objects.create(
                report=copy,
                title=tab.title,
                table_name=tab.table_name,
                perspective_config=tab.perspective_config,
                order=tab.order,
            )
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method="POST",
            path=f"/api/reports/{source.id}/duplicate/",
            event_type="report_duplicate",
            details=f"Relatório '{source.title}' copiado para '{copy.title}' (id={copy.id}).",
            status_code=201,
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response(
            self.get_serializer(copy, context={"request": request}).data,
            status=201,
        )


class DashboardCanvasViewSet(viewsets.ModelViewSet):
    serializer_class = DashboardCanvasSerializer
    permission_classes = [CanEditDashboards]
    filter_backends = [filters.SearchFilter]
    search_fields = ["title", "description", "category"]

    def get_queryset(self):
        from django.db.models import Exists, OuterRef

        user = self.request.user
        fav_subquery = DashboardFavorite.objects.filter(
            dashboard_id=OuterRef("pk"),
            user_id=user.id,
        )
        base_qs = DashboardCanvas.objects.prefetch_related(
            "items", "shares", "favorites"
        ).annotate(_is_favorite=Exists(fav_subquery))
        if user.is_superuser or user.role == User.Role.ADMIN:
            qs = base_qs.all()
        else:
            qs = base_qs.filter(
                Q(user=user) | Q(shares__shared_with=user)
            ).distinct()
        category = self.request.query_params.get("category")
        if category and category != "todos":
            qs = qs.filter(category=category)
        if str(self.request.query_params.get("favorites", "")).lower() in {"1", "true", "yes"}:
            qs = qs.filter(_is_favorite=True)
        return qs.order_by("-_is_favorite", "-updated_at")

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)

    @action(detail=True, methods=["post"])
    def duplicate(self, request, pk=None):
        """Clones a DashboardCanvas and all of its items into a new dashboard."""
        source = self.get_object()
        new_title = str(request.data.get("title") or f"{source.title} (Cópia)").strip()[:160]
        copy = DashboardCanvas.objects.create(
            user=request.user,
            title=new_title,
            description=source.description,
            icon_name=source.icon_name,
            category=source.category,
        )
        for item in source.items.all():
            DashboardCanvasItem.objects.create(
                dashboard=copy,
                item_id=item.item_id,
                title=item.title,
                table_name=item.table_name,
                perspective_config=item.perspective_config,
                x=item.x,
                y=item.y,
                w=item.w,
                h=item.h,
            )
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method="POST",
            path=f"/api/dashboards/{source.id}/duplicate/",
            event_type="dashboard_duplicate",
            details=f"Dashboard '{source.title}' copiado para '{copy.title}' (id={copy.id}).",
            status_code=201,
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response(
            self.get_serializer(copy, context={"request": request}).data,
            status=201,
        )

    @action(
        detail=True,
        methods=["post"],
        permission_classes=[permissions.IsAuthenticated],
    )
    def toggle_favorite(self, request, pk=None):
        dashboard = self.get_object()
        fav, created = DashboardFavorite.objects.get_or_create(
            user=request.user,
            dashboard=dashboard,
        )
        if not created:
            fav.delete()
            return Response({"id": dashboard.id, "is_favorite": False})
        return Response({"id": dashboard.id, "is_favorite": True})

    @action(detail=True, methods=["post"])
    def share(self, request, pk=None):
        dashboard = self.get_object()
        if dashboard.user_id != request.user.id and request.user.role != User.Role.ADMIN:
            return Response(
                {"detail": "Apenas o dono ou Admin pode compartilhar este dashboard."},
                status=403,
            )

        target_id = request.data.get("user_id")
        can_edit = bool(request.data.get("can_edit", False))
        try:
            target_user = User.objects.get(id=target_id)
        except User.DoesNotExist:
            return Response({"detail": "Usuário não encontrado."}, status=404)

        # Restrição de agência: usuários de uma agência só compartilham na mesma agência
        if (
            request.user.role not in {User.Role.ADMIN, User.Role.MANAGER_GLOBAL}
            and request.user.agency_id != target_user.agency_id
        ):
            return Response(
                {"detail": "Você só pode compartilhar com usuários da sua agência."},
                status=403,
            )

        if can_edit and target_user.role not in DASHBOARD_EDITOR_ROLES:
            can_edit = False

        share_obj, _ = DashboardShare.objects.update_or_create(
            dashboard=dashboard,
            shared_with=target_user,
            defaults={"can_edit": can_edit},
        )
        return Response(
            {
                "id": share_obj.id,
                "shared_with": target_user.id,
                "shared_with_email": target_user.email,
                "can_edit": share_obj.can_edit,
            },
            status=201,
        )

    @action(detail=True, methods=["delete"], url_path=r"unshare/(?P<user_id>[0-9]+)")
    def unshare(self, request, pk=None, user_id=None):
        dashboard = self.get_object()
        if dashboard.user_id != request.user.id and request.user.role != User.Role.ADMIN:
            return Response({"detail": "Sem permissão."}, status=403)
        DashboardShare.objects.filter(
            dashboard=dashboard, shared_with_id=user_id
        ).delete()
        return Response({"status": "unshared"})


class IsAdminOnly(permissions.BasePermission):
    def has_permission(self, request, view):
        return bool(
            request.user
            and request.user.is_authenticated
            and (request.user.is_superuser or request.user.role == User.Role.ADMIN)
        )


class AuditLogPagination(PageNumberPagination):
    page_size = 25
    page_size_query_param = "page_size"
    max_page_size = 100


class AuditLogViewSet(viewsets.ReadOnlyModelViewSet):
    serializer_class = AuditLogSerializer
    permission_classes = [IsAdminOnly]
    pagination_class = AuditLogPagination
    filter_backends = [filters.SearchFilter]
    search_fields = ["user_email", "path", "method", "event_type", "details", "ip_address"]

    _SQL_EVENT_TYPES = ["sql_query", "sql_error", "malicious_sql"]
    _NOTEBOOK_EVENT_TYPES = [
        "notebook_error",
        "malicious_notebook",
        "malicious_upload",
        "notebook_query",
        "notebook_exec",
    ]
    _ERROR_EVENT_TYPES = ["sql_error", "visual_error", "notebook_error"]
    _MALICIOUS_EVENT_TYPES = [
        "malicious_sql",
        "malicious_notebook",
        "malicious_upload",
        "unauthorized_access",
    ]

    def get_queryset(self):
        qs = AuditLog.objects.all()
        method = self.request.query_params.get("method")
        if method and method != "ALL":
            qs = qs.filter(method=method)

        category = (self.request.query_params.get("category") or "all").strip().lower()
        if category == "sql":
            qs = qs.filter(
                Q(event_type__in=self._SQL_EVENT_TYPES)
                | Q(path__icontains="/query")
                | Q(path__icontains="/sql")
            )
        elif category == "notebooks":
            qs = qs.filter(
                Q(event_type__in=self._NOTEBOOK_EVENT_TYPES)
                | Q(path__icontains="/notebooks")
            )
        elif category == "errors":
            qs = qs.filter(
                Q(event_type__in=self._ERROR_EVENT_TYPES) | Q(status_code__gte=400)
            )
        elif category == "malicious":
            qs = qs.filter(event_type__in=self._MALICIOUS_EVENT_TYPES)
        return qs

    @action(detail=False, methods=["get"])
    def summary(self, request):
        qs = AuditLog.objects.all()
        by_method = list(
            qs.values("method").annotate(count=Count("id")).order_by("-count")
        )
        sql_count = qs.filter(
            Q(event_type__in=self._SQL_EVENT_TYPES)
            | Q(path__icontains="/query")
            | Q(path__icontains="/sql")
        ).count()
        notebook_count = qs.filter(
            Q(event_type__in=self._NOTEBOOK_EVENT_TYPES)
            | Q(path__icontains="/notebooks")
        ).count()
        total_errors = qs.filter(
            Q(event_type__in=self._ERROR_EVENT_TYPES) | Q(status_code__gte=400)
        ).count()
        return Response(
            {
                "total_users": User.objects.count(),
                "total_dashboards": DashboardCanvas.objects.count(),
                "total_reports": Report.objects.count(),
                "dashboard_accesses": qs.filter(
                    path__startswith="/api/dashboards/", method="GET"
                ).count(),
                "report_accesses": qs.filter(
                    path__startswith="/api/reports/", method="GET"
                ).count(),
                "sql_queries_count": sql_count,
                "notebook_events_count": notebook_count,
                "sql_errors": qs.filter(event_type="sql_error").count(),
                "visual_errors": qs.filter(event_type="visual_error").count(),
                "notebook_errors": qs.filter(event_type="notebook_error").count(),
                "total_errors": total_errors,
                "malicious_attempts": qs.filter(
                    event_type__in=self._MALICIOUS_EVENT_TYPES
                ).count(),
                "pending_users": User.objects.filter(is_active=False).count(),
                "total_events": qs.count(),
                "by_method": by_method,
            }
        )

    @action(
        detail=False,
        methods=["post"],
        permission_classes=[permissions.IsAuthenticated],
    )
    def log_event(self, request):
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method=request.data.get("method", "POST"),
            path=request.data.get("path", "/api/query")[:512],
            event_type=request.data.get("event_type", "api_request")[:48],
            details=str(request.data.get("details", ""))[:2000],
            status_code=int(request.data.get("status_code", 200)),
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response({"status": "logged"}, status=201)

    @action(detail=False, methods=["get"])
    def user_activity(self, request):
        user_id = request.query_params.get("user_id")
        try:
            target = User.objects.get(id=user_id)
        except User.DoesNotExist:
            return Response({"detail": "Usuário não encontrado."}, status=404)

        logs = AuditLog.objects.filter(user=target)

        api_sources_map = {
            ep.id: {
                "name": ep.name,
                "endpoint_type": ep.endpoint_type.upper(),
                "url": ep.url,
            }
            for ep in ApiEndpointSource.objects.all()
        }

        def _describe_source(table_name: str) -> dict:
            raw = (table_name or "").strip()
            if raw.startswith("api_source:"):
                ep_id_str = raw.split(":", 1)[1].strip()
                ep_info = api_sources_map.get(int(ep_id_str)) if ep_id_str.isdigit() else None
                if ep_info:
                    return {
                        "table_name": raw,
                        "source_kind": "api_source",
                        "source_label": f"API ({ep_info['endpoint_type']}): {ep_info['name']}",
                        "source_url": ep_info["url"],
                    }
                return {
                    "table_name": raw,
                    "source_kind": "api_source",
                    "source_label": f"API #{ep_id_str}",
                    "source_url": "",
                }
            return {
                "table_name": raw,
                "source_kind": "duckdb_table" if raw else "none",
                "source_label": raw or "—",
                "source_url": "",
            }

        def _extract_plugins(cfg) -> list[str]:
            if not isinstance(cfg, dict):
                return []
            found: list[str] = []
            if isinstance(cfg.get("plugin"), str) and cfg["plugin"].strip():
                found.append(cfg["plugin"].strip())
            viewers = cfg.get("viewers")
            if isinstance(viewers, dict):
                for v in viewers.values():
                    if isinstance(v, dict) and isinstance(v.get("plugin"), str):
                        p = v["plugin"].strip()
                        if p and p not in found:
                            found.append(p)
            return found

        reports_detailed = []
        for rep in Report.objects.filter(user=target).prefetch_related("tabs"):
            elements = []
            sources_seen: dict[str, dict] = {}
            for tab in rep.tabs.all():
                src = _describe_source(tab.table_name)
                if src["table_name"]:
                    sources_seen[src["table_name"]] = src
                elements.append(
                    {
                        "title": tab.title,
                        "element_type": "tab",
                        "order": tab.order,
                        "plugins": _extract_plugins(tab.perspective_config),
                        **src,
                    }
                )
            reports_detailed.append(
                {
                    "id": rep.id,
                    "title": rep.title,
                    "created_at": rep.created_at,
                    "updated_at": rep.updated_at,
                    "elements_count": len(elements),
                    "data_sources": list(sources_seen.values()),
                    "elements": elements,
                }
            )

        dashboards_detailed = []
        for dash in DashboardCanvas.objects.filter(user=target).prefetch_related("items"):
            elements = []
            sources_seen: dict[str, dict] = {}
            for item in dash.items.all():
                cfg = item.perspective_config if isinstance(item.perspective_config, dict) else {}
                widget_type = (
                    cfg.get("widget_type")
                    or ("multi_tab" if isinstance(cfg.get("tabs"), list) else "perspective")
                )
                src = _describe_source(item.table_name)
                if src["table_name"]:
                    sources_seen[src["table_name"]] = src

                sub_sources = []
                if isinstance(cfg.get("tabs"), list):
                    for st in cfg["tabs"]:
                        if isinstance(st, dict) and st.get("table_name"):
                            s_info = _describe_source(str(st["table_name"]))
                            sources_seen[s_info["table_name"]] = s_info
                            sub_sources.append(s_info["source_label"])

                elements.append(
                    {
                        "item_id": item.item_id,
                        "title": item.title,
                        "element_type": str(widget_type),
                        "size": f"{item.w}×{item.h}",
                        "plugins": _extract_plugins(cfg),
                        "sub_sources": sub_sources,
                        **src,
                    }
                )
            dashboards_detailed.append(
                {
                    "id": dash.id,
                    "title": dash.title,
                    "category": dash.category,
                    "description": dash.description,
                    "created_at": dash.created_at,
                    "updated_at": dash.updated_at,
                    "elements_count": len(elements),
                    "data_sources": list(sources_seen.values()),
                    "elements": elements,
                }
            )

        notebooks_detailed = []
        for nb in NotebookDocument.objects.filter(user=target):
            nb_json = nb.nbformat_json if isinstance(nb.nbformat_json, dict) else {}
            raw_cells = nb_json.get("cells") if isinstance(nb_json.get("cells"), list) else []
            code_cells = [c for c in raw_cells if isinstance(c, dict) and c.get("cell_type") == "code"]
            md_cells = [c for c in raw_cells if isinstance(c, dict) and c.get("cell_type") == "markdown"]
            elements = [
                {
                    "title": f"Célula {idx + 1} ({c.get('cell_type', 'code')})",
                    "element_type": str(c.get("cell_type", "code")),
                    "source_label": f"Kernel {nb.kernel.upper()}",
                    "table_name": f"notebook:{nb.id}",
                    "plugins": [nb.kernel],
                }
                for idx, c in enumerate(raw_cells[:25])
                if isinstance(c, dict)
            ]
            notebooks_detailed.append(
                {
                    "id": nb.id,
                    "title": nb.title,
                    "kernel": nb.kernel,
                    "description": nb.description,
                    "created_at": nb.created_at,
                    "updated_at": nb.updated_at,
                    "elements_count": len(raw_cells),
                    "code_cells_count": len(code_cells),
                    "markdown_cells_count": len(md_cells),
                    "data_sources": [
                        {
                            "table_name": f"notebook:{nb.id}",
                            "source_label": f"Notebook {nb.kernel.upper()}",
                        }
                    ],
                    "elements": elements,
                }
            )

        malicious_types = [
            "malicious_sql",
            "malicious_notebook",
            "malicious_upload",
            "unauthorized_access",
        ]
        error_types = ["sql_error", "visual_error", "notebook_error"]

        return Response(
            {
                "user": {
                    "id": target.id,
                    "email": target.email,
                    "username": target.username,
                    "role": target.role,
                    "date_joined": target.date_joined,
                    "last_login": target.last_login,
                },
                "session_stats": {
                    "total_actions": logs.count(),
                    "sql_queries_count": logs.filter(event_type="sql_query").count(),
                    "malicious_count": logs.filter(event_type__in=malicious_types).count(),
                    "errors_count": logs.filter(event_type__in=error_types).count(),
                    "notebooks_count": len(notebooks_detailed),
                },
                "sql_queries": AuditLogSerializer(
                    logs.filter(event_type="sql_query")[:30], many=True
                ).data,
                "malicious_attempts": AuditLogSerializer(
                    logs.filter(event_type__in=malicious_types)[:50], many=True
                ).data,
                "pages_accessed": AuditLogSerializer(
                    logs.filter(method="GET")[:30], many=True
                ).data,
                "reports_created": reports_detailed,
                "dashboards_created": dashboards_detailed,
                "notebooks_created": notebooks_detailed,
            }
        )


class GlobalSearchView(APIView):
    """Modular system-wide search across users, clients, dashboards, and reports."""

    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        from django.db.models import Q

        q = (request.query_params.get("q") or "").strip()
        if not q:
            return Response(
                {"users": [], "clients": [], "dashboards": [], "reports": []}
            )

        users_qs = User.objects.filter(
            Q(email__icontains=q) | Q(username__icontains=q)
        )[:8]
        clients_qs = Client.objects.filter(
            Q(name__icontains=q) | Q(code__icontains=q)
        )[:8]
        dashboards_qs = DashboardCanvas.objects.filter(
            Q(title__icontains=q) | Q(description__icontains=q)
        )[:8]
        reports_qs = Report.objects.filter(title__icontains=q)[:8]

        return Response(
            {
                "users": [
                    {"id": u.id, "title": u.email, "subtitle": u.role}
                    for u in users_qs
                ],
                "clients": [
                    {"id": c.id, "title": c.name, "subtitle": c.code}
                    for c in clients_qs
                ],
                "dashboards": [
                    {
                        "id": d.id,
                        "title": d.title,
                        "subtitle": d.description or d.category,
                        "icon_name": d.icon_name,
                    }
                    for d in dashboards_qs
                ],
                "reports": [
                    {"id": r.id, "title": r.title, "subtitle": "Relatório"}
                    for r in reports_qs
                ],
            }
        )


class InflationAnalysisViewSet(viewsets.ModelViewSet):
    """CRUD for saved YtD/YoY/MoM inflation analysis definitions."""

    serializer_class = InflationAnalysisSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        user = self.request.user
        if user.role in {"admin", "manager_global"}:
            return InflationAnalysis.objects.all()
        return InflationAnalysis.objects.filter(user=user)

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)

    @action(detail=True, methods=["post"])
    def add_message(self, request, pk=None):
        conversation = self.get_object()
        serializer = ChatMessageSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        serializer.save(conversation=conversation)
        conversation.save(update_fields=["updated_at"])
        return Response(serializer.data, status=201)


class SavedAnalysisViewSet(viewsets.ModelViewSet):
    serializer_class = SavedAnalysisSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        qs = SavedAnalysis.objects.filter(user=self.request.user)
        kind = self.request.query_params.get("kind")
        if kind:
            qs = qs.filter(kind=kind)
        return qs

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)


class DashboardCanvasViewSet(viewsets.ModelViewSet):
    serializer_class = DashboardCanvasSerializer
    permission_classes = [CanEditDashboards]
    filter_backends = [filters.SearchFilter]
    search_fields = ["title", "description", "category"]

    def get_queryset(self):
        qs = (
            DashboardCanvas.objects.prefetch_related("items", "shares")
            .filter(Q(user=self.request.user) | Q(shares__shared_with=self.request.user))
            .distinct()
        )
        category = self.request.query_params.get("category")
        if category and category != "todos":
            qs = qs.filter(category=category)
        return qs

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)

    @action(detail=True, methods=["post"])
    def share(self, request, pk=None):
        dashboard = self.get_object()
        if dashboard.user_id != request.user.id and request.user.role != User.Role.ADMIN:
            return Response(
                {"detail": "Apenas o dono ou Admin pode compartilhar este dashboard."},
                status=403,
            )

        target_id = request.data.get("user_id")
        can_edit = bool(request.data.get("can_edit", False))
        try:
            target_user = User.objects.get(id=target_id)
        except User.DoesNotExist:
            return Response({"detail": "Usuário não encontrado."}, status=404)

        # Restrição de agência: usuários de uma agência só compartilham na mesma agência
        if (
            request.user.role not in {User.Role.ADMIN, User.Role.MANAGER_GLOBAL}
            and request.user.agency_id != target_user.agency_id
        ):
            return Response(
                {"detail": "Você só pode compartilhar com usuários da sua agência."},
                status=403,
            )

        if can_edit and target_user.role not in DASHBOARD_EDITOR_ROLES:
            can_edit = False

        share_obj, _ = DashboardShare.objects.update_or_create(
            dashboard=dashboard,
            shared_with=target_user,
            defaults={"can_edit": can_edit},
        )
        return Response(
            {
                "id": share_obj.id,
                "shared_with": target_user.id,
                "shared_with_email": target_user.email,
                "can_edit": share_obj.can_edit,
            },
            status=201,
        )

    @action(detail=True, methods=["delete"], url_path=r"unshare/(?P<user_id>[0-9]+)")
    def unshare(self, request, pk=None, user_id=None):
        dashboard = self.get_object()
        if dashboard.user_id != request.user.id and request.user.role != User.Role.ADMIN:
            return Response({"detail": "Sem permissão."}, status=403)
        DashboardShare.objects.filter(
            dashboard=dashboard, shared_with_id=user_id
        ).delete()
        return Response({"status": "unshared"})


class IsAdminOnly(permissions.BasePermission):
    def has_permission(self, request, view):
        return bool(
            request.user
            and request.user.is_authenticated
            and (request.user.is_superuser or request.user.role == User.Role.ADMIN)
        )


class AuditLogPagination(PageNumberPagination):
    page_size = 25
    page_size_query_param = "page_size"
    max_page_size = 100


class AuditLogViewSet(viewsets.ReadOnlyModelViewSet):
    serializer_class = AuditLogSerializer
    permission_classes = [IsAdminOnly]
    pagination_class = AuditLogPagination
    filter_backends = [filters.SearchFilter]
    search_fields = ["user_email", "path", "method", "event_type", "details", "ip_address"]

    _SQL_EVENT_TYPES = ["sql_query", "sql_error", "malicious_sql"]
    _NOTEBOOK_EVENT_TYPES = [
        "notebook_error",
        "malicious_notebook",
        "malicious_upload",
        "notebook_query",
        "notebook_exec",
    ]
    _ERROR_EVENT_TYPES = ["sql_error", "visual_error", "notebook_error"]
    _MALICIOUS_EVENT_TYPES = [
        "malicious_sql",
        "malicious_notebook",
        "malicious_upload",
        "unauthorized_access",
    ]

    def get_queryset(self):
        qs = AuditLog.objects.all()
        method = self.request.query_params.get("method")
        if method and method != "ALL":
            qs = qs.filter(method=method)

        category = (self.request.query_params.get("category") or "all").strip().lower()
        if category == "sql":
            qs = qs.filter(
                Q(event_type__in=self._SQL_EVENT_TYPES)
                | Q(path__icontains="/query")
                | Q(path__icontains="/sql")
            )
        elif category == "notebooks":
            qs = qs.filter(
                Q(event_type__in=self._NOTEBOOK_EVENT_TYPES)
                | Q(path__icontains="/notebooks")
            )
        elif category == "errors":
            qs = qs.filter(
                Q(event_type__in=self._ERROR_EVENT_TYPES) | Q(status_code__gte=400)
            )
        elif category == "malicious":
            qs = qs.filter(event_type__in=self._MALICIOUS_EVENT_TYPES)
        return qs

    @action(detail=False, methods=["get"])
    def summary(self, request):
        qs = AuditLog.objects.all()
        by_method = list(
            qs.values("method").annotate(count=Count("id")).order_by("-count")
        )
        sql_count = qs.filter(
            Q(event_type__in=self._SQL_EVENT_TYPES)
            | Q(path__icontains="/query")
            | Q(path__icontains="/sql")
        ).count()
        notebook_count = qs.filter(
            Q(event_type__in=self._NOTEBOOK_EVENT_TYPES)
            | Q(path__icontains="/notebooks")
        ).count()
        total_errors = qs.filter(
            Q(event_type__in=self._ERROR_EVENT_TYPES) | Q(status_code__gte=400)
        ).count()
        return Response(
            {
                "total_users": User.objects.count(),
                "total_dashboards": DashboardCanvas.objects.count(),
                "total_reports": Report.objects.count(),
                "dashboard_accesses": qs.filter(
                    path__startswith="/api/dashboards/", method="GET"
                ).count(),
                "report_accesses": qs.filter(
                    path__startswith="/api/reports/", method="GET"
                ).count(),
                "sql_queries_count": sql_count,
                "notebook_events_count": notebook_count,
                "sql_errors": qs.filter(event_type="sql_error").count(),
                "visual_errors": qs.filter(event_type="visual_error").count(),
                "notebook_errors": qs.filter(event_type="notebook_error").count(),
                "total_errors": total_errors,
                "malicious_attempts": qs.filter(
                    event_type__in=self._MALICIOUS_EVENT_TYPES
                ).count(),
                "pending_users": User.objects.filter(is_active=False).count(),
                "total_events": qs.count(),
                "by_method": by_method,
            }
        )

    @action(
        detail=False,
        methods=["post"],
        permission_classes=[permissions.IsAuthenticated],
    )
    def log_event(self, request):
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method=request.data.get("method", "POST"),
            path=request.data.get("path", "/api/query")[:512],
            event_type=request.data.get("event_type", "api_request")[:48],
            details=str(request.data.get("details", ""))[:2000],
            status_code=int(request.data.get("status_code", 200)),
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response({"status": "logged"}, status=201)

    @action(detail=False, methods=["get"])
    def user_activity(self, request):
        user_id = request.query_params.get("user_id")
        try:
            target = User.objects.get(id=user_id)
        except User.DoesNotExist:
            return Response({"detail": "Usuário não encontrado."}, status=404)

        logs = AuditLog.objects.filter(user=target)

        api_sources_map = {
            ep.id: {
                "name": ep.name,
                "endpoint_type": ep.endpoint_type.upper(),
                "url": ep.url,
            }
            for ep in ApiEndpointSource.objects.all()
        }

        def _describe_source(table_name: str) -> dict:
            raw = (table_name or "").strip()
            if raw.startswith("api_source:"):
                ep_id_str = raw.split(":", 1)[1].strip()
                ep_info = api_sources_map.get(int(ep_id_str)) if ep_id_str.isdigit() else None
                if ep_info:
                    return {
                        "table_name": raw,
                        "source_kind": "api_source",
                        "source_label": f"API ({ep_info['endpoint_type']}): {ep_info['name']}",
                        "source_url": ep_info["url"],
                    }
                return {
                    "table_name": raw,
                    "source_kind": "api_source",
                    "source_label": f"API #{ep_id_str}",
                    "source_url": "",
                }
            return {
                "table_name": raw,
                "source_kind": "duckdb_table" if raw else "none",
                "source_label": raw or "—",
                "source_url": "",
            }

        def _extract_plugins(cfg) -> list[str]:
            if not isinstance(cfg, dict):
                return []
            found: list[str] = []
            if isinstance(cfg.get("plugin"), str) and cfg["plugin"].strip():
                found.append(cfg["plugin"].strip())
            viewers = cfg.get("viewers")
            if isinstance(viewers, dict):
                for v in viewers.values():
                    if isinstance(v, dict) and isinstance(v.get("plugin"), str):
                        p = v["plugin"].strip()
                        if p and p not in found:
                            found.append(p)
            return found

        reports_detailed = []
        for rep in Report.objects.filter(user=target).prefetch_related("tabs"):
            elements = []
            sources_seen: dict[str, dict] = {}
            for tab in rep.tabs.all():
                src = _describe_source(tab.table_name)
                if src["table_name"]:
                    sources_seen[src["table_name"]] = src
                elements.append(
                    {
                        "title": tab.title,
                        "element_type": "tab",
                        "order": tab.order,
                        "plugins": _extract_plugins(tab.perspective_config),
                        **src,
                    }
                )
            reports_detailed.append(
                {
                    "id": rep.id,
                    "title": rep.title,
                    "created_at": rep.created_at,
                    "updated_at": rep.updated_at,
                    "elements_count": len(elements),
                    "data_sources": list(sources_seen.values()),
                    "elements": elements,
                }
            )

        dashboards_detailed = []
        for dash in DashboardCanvas.objects.filter(user=target).prefetch_related("items"):
            elements = []
            sources_seen: dict[str, dict] = {}
            for item in dash.items.all():
                cfg = item.perspective_config if isinstance(item.perspective_config, dict) else {}
                widget_type = (
                    cfg.get("widget_type")
                    or ("multi_tab" if isinstance(cfg.get("tabs"), list) else "perspective")
                )
                src = _describe_source(item.table_name)
                if src["table_name"]:
                    sources_seen[src["table_name"]] = src

                sub_sources = []
                if isinstance(cfg.get("tabs"), list):
                    for st in cfg["tabs"]:
                        if isinstance(st, dict) and st.get("table_name"):
                            s_info = _describe_source(str(st["table_name"]))
                            sources_seen[s_info["table_name"]] = s_info
                            sub_sources.append(s_info["source_label"])

                elements.append(
                    {
                        "item_id": item.item_id,
                        "title": item.title,
                        "element_type": str(widget_type),
                        "size": f"{item.w}×{item.h}",
                        "plugins": _extract_plugins(cfg),
                        "sub_sources": sub_sources,
                        **src,
                    }
                )
            dashboards_detailed.append(
                {
                    "id": dash.id,
                    "title": dash.title,
                    "category": dash.category,
                    "description": dash.description,
                    "created_at": dash.created_at,
                    "updated_at": dash.updated_at,
                    "elements_count": len(elements),
                    "data_sources": list(sources_seen.values()),
                    "elements": elements,
                }
            )

        notebooks_detailed = []
        for nb in NotebookDocument.objects.filter(user=target):
            nb_json = nb.nbformat_json if isinstance(nb.nbformat_json, dict) else {}
            raw_cells = nb_json.get("cells") if isinstance(nb_json.get("cells"), list) else []
            code_cells = [c for c in raw_cells if isinstance(c, dict) and c.get("cell_type") == "code"]
            md_cells = [c for c in raw_cells if isinstance(c, dict) and c.get("cell_type") == "markdown"]
            elements = [
                {
                    "title": f"Célula {idx + 1} ({c.get('cell_type', 'code')})",
                    "element_type": str(c.get("cell_type", "code")),
                    "source_label": f"Kernel {nb.kernel.upper()}",
                    "table_name": f"notebook:{nb.id}",
                    "plugins": [nb.kernel],
                }
                for idx, c in enumerate(raw_cells[:25])
                if isinstance(c, dict)
            ]
            notebooks_detailed.append(
                {
                    "id": nb.id,
                    "title": nb.title,
                    "kernel": nb.kernel,
                    "description": nb.description,
                    "created_at": nb.created_at,
                    "updated_at": nb.updated_at,
                    "elements_count": len(raw_cells),
                    "code_cells_count": len(code_cells),
                    "markdown_cells_count": len(md_cells),
                    "data_sources": [
                        {
                            "table_name": f"notebook:{nb.id}",
                            "source_label": f"Notebook {nb.kernel.upper()}",
                        }
                    ],
                    "elements": elements,
                }
            )

        malicious_types = [
            "malicious_sql",
            "malicious_notebook",
            "malicious_upload",
            "unauthorized_access",
        ]
        error_types = ["sql_error", "visual_error", "notebook_error"]

        return Response(
            {
                "user": {
                    "id": target.id,
                    "email": target.email,
                    "username": target.username,
                    "role": target.role,
                    "date_joined": target.date_joined,
                    "last_login": target.last_login,
                },
                "session_stats": {
                    "total_actions": logs.count(),
                    "sql_queries_count": logs.filter(event_type="sql_query").count(),
                    "malicious_count": logs.filter(event_type__in=malicious_types).count(),
                    "errors_count": logs.filter(event_type__in=error_types).count(),
                    "notebooks_count": len(notebooks_detailed),
                },
                "sql_queries": AuditLogSerializer(
                    logs.filter(event_type="sql_query")[:30], many=True
                ).data,
                "malicious_attempts": AuditLogSerializer(
                    logs.filter(event_type__in=malicious_types)[:50], many=True
                ).data,
                "pages_accessed": AuditLogSerializer(
                    logs.filter(method="GET")[:30], many=True
                ).data,
                "reports_created": reports_detailed,
                "dashboards_created": dashboards_detailed,
                "notebooks_created": notebooks_detailed,
            }
        )


class GlobalSearchView(APIView):
    """Modular system-wide search across users, clients, dashboards, and reports."""

    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        from django.db.models import Q

        q = (request.query_params.get("q") or "").strip()
        if not q:
            return Response(
                {"users": [], "clients": [], "dashboards": [], "reports": []}
            )

        users_qs = User.objects.filter(
            Q(email__icontains=q) | Q(username__icontains=q)
        )[:8]
        clients_qs = Client.objects.filter(
            Q(name__icontains=q) | Q(code__icontains=q)
        )[:8]
        dashboards_qs = DashboardCanvas.objects.filter(
            Q(title__icontains=q) | Q(description__icontains=q)
        )[:8]
        reports_qs = Report.objects.filter(title__icontains=q)[:8]

        return Response(
            {
                "users": [
                    {"id": u.id, "title": u.email, "subtitle": u.role}
                    for u in users_qs
                ],
                "clients": [
                    {"id": c.id, "title": c.name, "subtitle": c.code}
                    for c in clients_qs
                ],
                "dashboards": [
                    {
                        "id": d.id,
                        "title": d.title,
                        "subtitle": d.description or d.category,
                        "icon_name": d.icon_name,
                    }
                    for d in dashboards_qs
                ],
                "reports": [
                    {"id": r.id, "title": r.title, "subtitle": "Relatório"}
                    for r in reports_qs
                ],
            }
        )


class InflationAnalysisViewSet(viewsets.ModelViewSet):
    """CRUD for saved YtD/YoY/MoM inflation analysis definitions."""

    serializer_class = InflationAnalysisSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        user = self.request.user
        if user.role in {"admin", "manager_global"}:
            return InflationAnalysis.objects.all()
        return InflationAnalysis.objects.filter(user=user)

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)


class ReportViewSet(viewsets.ModelViewSet):
    serializer_class = ReportSerializer
    permission_classes = [CanEditDashboards]

    def get_queryset(self):
        user = self.request.user
        base_qs = Report.objects.prefetch_related("tabs", "shares")
        if user.is_superuser or user.role == User.Role.ADMIN:
            return base_qs.all()
        return base_qs.filter(
            Q(user=user) | Q(shares__shared_with=user)
        ).distinct()

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)

    @action(detail=True, methods=["post"])
    def duplicate(self, request, pk=None):
        """Clones a Report and all of its tabs into a new Report owned by the user."""
        source = self.get_object()
        new_title = str(request.data.get("title") or f"{source.title} (Cópia)").strip()[:160]
        copy = Report.objects.create(user=request.user, title=new_title)
        for tab in source.tabs.all():
            ReportTab.objects.create(
                report=copy,
                title=tab.title,
                table_name=tab.table_name,
                perspective_config=tab.perspective_config,
                order=tab.order,
            )
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method="POST",
            path=f"/api/reports/{source.id}/duplicate/",
            event_type="report_duplicate",
            details=f"Relatório '{source.title}' copiado para '{copy.title}' (id={copy.id}).",
            status_code=201,
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response(
            self.get_serializer(copy, context={"request": request}).data,
            status=201,
        )


class DashboardCanvasViewSet(viewsets.ModelViewSet):
    serializer_class = DashboardCanvasSerializer
    permission_classes = [CanEditDashboards]
    filter_backends = [filters.SearchFilter]
    search_fields = ["title", "description", "category"]

    def get_queryset(self):
        from django.db.models import Exists, OuterRef

        user = self.request.user
        fav_subquery = DashboardFavorite.objects.filter(
            dashboard_id=OuterRef("pk"),
            user_id=user.id,
        )
        base_qs = DashboardCanvas.objects.prefetch_related(
            "items", "shares", "favorites"
        ).annotate(_is_favorite=Exists(fav_subquery))
        if user.is_superuser or user.role == User.Role.ADMIN:
            qs = base_qs.all()
        else:
            qs = base_qs.filter(
                Q(user=user) | Q(shares__shared_with=user)
            ).distinct()
        category = self.request.query_params.get("category")
        if category and category != "todos":
            qs = qs.filter(category=category)
        if str(self.request.query_params.get("favorites", "")).lower() in {"1", "true", "yes"}:
            qs = qs.filter(_is_favorite=True)
        return qs.order_by("-_is_favorite", "-updated_at")

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)

    @action(detail=True, methods=["post"])
    def duplicate(self, request, pk=None):
        """Clones a DashboardCanvas and all of its items into a new dashboard."""
        source = self.get_object()
        new_title = str(request.data.get("title") or f"{source.title} (Cópia)").strip()[:160]
        copy = DashboardCanvas.objects.create(
            user=request.user,
            title=new_title,
            description=source.description,
            icon_name=source.icon_name,
            category=source.category,
        )
        for item in source.items.all():
            DashboardCanvasItem.objects.create(
                dashboard=copy,
                item_id=item.item_id,
                title=item.title,
                table_name=item.table_name,
                perspective_config=item.perspective_config,
                x=item.x,
                y=item.y,
                w=item.w,
                h=item.h,
            )
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method="POST",
            path=f"/api/dashboards/{source.id}/duplicate/",
            event_type="dashboard_duplicate",
            details=f"Dashboard '{source.title}' copiado para '{copy.title}' (id={copy.id}).",
            status_code=201,
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response(
            self.get_serializer(copy, context={"request": request}).data,
            status=201,
        )

    @action(
        detail=True,
        methods=["post"],
        permission_classes=[permissions.IsAuthenticated],
    )
    def toggle_favorite(self, request, pk=None):
        dashboard = self.get_object()
        fav, created = DashboardFavorite.objects.get_or_create(
            user=request.user,
            dashboard=dashboard,
        )
        if not created:
            fav.delete()
            return Response({"id": dashboard.id, "is_favorite": False})
        return Response({"id": dashboard.id, "is_favorite": True})

    @action(detail=True, methods=["post"])
    def share(self, request, pk=None):
        dashboard = self.get_object()
        if dashboard.user_id != request.user.id and request.user.role != User.Role.ADMIN:
            return Response(
                {"detail": "Apenas o dono ou Admin pode compartilhar este dashboard."},
                status=403,
            )

        target_id = request.data.get("user_id")
        can_edit = bool(request.data.get("can_edit", False))
        try:
            target_user = User.objects.get(id=target_id)
        except User.DoesNotExist:
            return Response({"detail": "Usuário não encontrado."}, status=404)

        # Restrição de agência: usuários de uma agência só compartilham na mesma agência
        if (
            request.user.role not in {User.Role.ADMIN, User.Role.MANAGER_GLOBAL}
            and request.user.agency_id != target_user.agency_id
        ):
            return Response(
                {"detail": "Você só pode compartilhar com usuários da sua agência."},
                status=403,
            )

        if can_edit and target_user.role not in DASHBOARD_EDITOR_ROLES:
            can_edit = False

        share_obj, _ = DashboardShare.objects.update_or_create(
            dashboard=dashboard,
            shared_with=target_user,
            defaults={"can_edit": can_edit},
        )
        return Response(
            {
                "id": share_obj.id,
                "shared_with": target_user.id,
                "shared_with_email": target_user.email,
                "can_edit": share_obj.can_edit,
            },
            status=201,
        )

    @action(detail=True, methods=["delete"], url_path=r"unshare/(?P<user_id>[0-9]+)")
    def unshare(self, request, pk=None, user_id=None):
        dashboard = self.get_object()
        if dashboard.user_id != request.user.id and request.user.role != User.Role.ADMIN:
            return Response({"detail": "Sem permissão."}, status=403)
        DashboardShare.objects.filter(
            dashboard=dashboard, shared_with_id=user_id
        ).delete()
        return Response({"status": "unshared"})


class IsAdminOnly(permissions.BasePermission):
    def has_permission(self, request, view):
        return bool(
            request.user
            and request.user.is_authenticated
            and (request.user.is_superuser or request.user.role == User.Role.ADMIN)
        )


class AuditLogPagination(PageNumberPagination):
    page_size = 25
    page_size_query_param = "page_size"
    max_page_size = 100


class AuditLogViewSet(viewsets.ReadOnlyModelViewSet):
    serializer_class = AuditLogSerializer
    permission_classes = [IsAdminOnly]
    pagination_class = AuditLogPagination
    filter_backends = [filters.SearchFilter]
    search_fields = ["user_email", "path", "method", "event_type", "details", "ip_address"]

    _SQL_EVENT_TYPES = ["sql_query", "sql_error", "malicious_sql"]
    _NOTEBOOK_EVENT_TYPES = [
        "notebook_error",
        "malicious_notebook",
        "malicious_upload",
        "notebook_query",
        "notebook_exec",
    ]
    _ERROR_EVENT_TYPES = ["sql_error", "visual_error", "notebook_error"]
    _MALICIOUS_EVENT_TYPES = [
        "malicious_sql",
        "malicious_notebook",
        "malicious_upload",
        "unauthorized_access",
    ]

    def get_queryset(self):
        qs = AuditLog.objects.all()
        method = self.request.query_params.get("method")
        if method and method != "ALL":
            qs = qs.filter(method=method)

        category = (self.request.query_params.get("category") or "all").strip().lower()
        if category == "sql":
            qs = qs.filter(
                Q(event_type__in=self._SQL_EVENT_TYPES)
                | Q(path__icontains="/query")
                | Q(path__icontains="/sql")
            )
        elif category == "notebooks":
            qs = qs.filter(
                Q(event_type__in=self._NOTEBOOK_EVENT_TYPES)
                | Q(path__icontains="/notebooks")
            )
        elif category == "errors":
            qs = qs.filter(
                Q(event_type__in=self._ERROR_EVENT_TYPES) | Q(status_code__gte=400)
            )
        elif category == "malicious":
            qs = qs.filter(event_type__in=self._MALICIOUS_EVENT_TYPES)
        return qs

    @action(detail=False, methods=["get"])
    def summary(self, request):
        qs = AuditLog.objects.all()
        by_method = list(
            qs.values("method").annotate(count=Count("id")).order_by("-count")
        )
        sql_count = qs.filter(
            Q(event_type__in=self._SQL_EVENT_TYPES)
            | Q(path__icontains="/query")
            | Q(path__icontains="/sql")
        ).count()
        notebook_count = qs.filter(
            Q(event_type__in=self._NOTEBOOK_EVENT_TYPES)
            | Q(path__icontains="/notebooks")
        ).count()
        total_errors = qs.filter(
            Q(event_type__in=self._ERROR_EVENT_TYPES) | Q(status_code__gte=400)
        ).count()
        return Response(
            {
                "total_users": User.objects.count(),
                "total_dashboards": DashboardCanvas.objects.count(),
                "total_reports": Report.objects.count(),
                "dashboard_accesses": qs.filter(
                    path__startswith="/api/dashboards/", method="GET"
                ).count(),
                "report_accesses": qs.filter(
                    path__startswith="/api/reports/", method="GET"
                ).count(),
                "sql_queries_count": sql_count,
                "notebook_events_count": notebook_count,
                "sql_errors": qs.filter(event_type="sql_error").count(),
                "visual_errors": qs.filter(event_type="visual_error").count(),
                "notebook_errors": qs.filter(event_type="notebook_error").count(),
                "total_errors": total_errors,
                "malicious_attempts": qs.filter(
                    event_type__in=self._MALICIOUS_EVENT_TYPES
                ).count(),
                "pending_users": User.objects.filter(is_active=False).count(),
                "total_events": qs.count(),
                "by_method": by_method,
            }
        )

    @action(
        detail=False,
        methods=["post"],
        permission_classes=[permissions.IsAuthenticated],
    )
    def log_event(self, request):
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method=request.data.get("method", "POST"),
            path=request.data.get("path", "/api/query")[:512],
            event_type=request.data.get("event_type", "api_request")[:48],
            details=str(request.data.get("details", ""))[:2000],
            status_code=int(request.data.get("status_code", 200)),
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response({"status": "logged"}, status=201)

    @action(detail=False, methods=["get"])
    def user_activity(self, request):
        user_id = request.query_params.get("user_id")
        try:
            target = User.objects.get(id=user_id)
        except User.DoesNotExist:
            return Response({"detail": "Usuário não encontrado."}, status=404)

        logs = AuditLog.objects.filter(user=target)

        api_sources_map = {
            ep.id: {
                "name": ep.name,
                "endpoint_type": ep.endpoint_type.upper(),
                "url": ep.url,
            }
            for ep in ApiEndpointSource.objects.all()
        }

        def _describe_source(table_name: str) -> dict:
            raw = (table_name or "").strip()
            if raw.startswith("api_source:"):
                ep_id_str = raw.split(":", 1)[1].strip()
                ep_info = api_sources_map.get(int(ep_id_str)) if ep_id_str.isdigit() else None
                if ep_info:
                    return {
                        "table_name": raw,
                        "source_kind": "api_source",
                        "source_label": f"API ({ep_info['endpoint_type']}): {ep_info['name']}",
                        "source_url": ep_info["url"],
                    }
                return {
                    "table_name": raw,
                    "source_kind": "api_source",
                    "source_label": f"API #{ep_id_str}",
                    "source_url": "",
                }
            return {
                "table_name": raw,
                "source_kind": "duckdb_table" if raw else "none",
                "source_label": raw or "—",
                "source_url": "",
            }

        def _extract_plugins(cfg) -> list[str]:
            if not isinstance(cfg, dict):
                return []
            found: list[str] = []
            if isinstance(cfg.get("plugin"), str) and cfg["plugin"].strip():
                found.append(cfg["plugin"].strip())
            viewers = cfg.get("viewers")
            if isinstance(viewers, dict):
                for v in viewers.values():
                    if isinstance(v, dict) and isinstance(v.get("plugin"), str):
                        p = v["plugin"].strip()
                        if p and p not in found:
                            found.append(p)
            return found

        reports_detailed = []
        for rep in Report.objects.filter(user=target).prefetch_related("tabs"):
            elements = []
            sources_seen: dict[str, dict] = {}
            for tab in rep.tabs.all():
                src = _describe_source(tab.table_name)
                if src["table_name"]:
                    sources_seen[src["table_name"]] = src
                elements.append(
                    {
                        "title": tab.title,
                        "element_type": "tab",
                        "order": tab.order,
                        "plugins": _extract_plugins(tab.perspective_config),
                        **src,
                    }
                )
            reports_detailed.append(
                {
                    "id": rep.id,
                    "title": rep.title,
                    "created_at": rep.created_at,
                    "updated_at": rep.updated_at,
                    "elements_count": len(elements),
                    "data_sources": list(sources_seen.values()),
                    "elements": elements,
                }
            )

        dashboards_detailed = []
        for dash in DashboardCanvas.objects.filter(user=target).prefetch_related("items"):
            elements = []
            sources_seen: dict[str, dict] = {}
            for item in dash.items.all():
                cfg = item.perspective_config if isinstance(item.perspective_config, dict) else {}
                widget_type = (
                    cfg.get("widget_type")
                    or ("multi_tab" if isinstance(cfg.get("tabs"), list) else "perspective")
                )
                src = _describe_source(item.table_name)
                if src["table_name"]:
                    sources_seen[src["table_name"]] = src

                sub_sources = []
                if isinstance(cfg.get("tabs"), list):
                    for st in cfg["tabs"]:
                        if isinstance(st, dict) and st.get("table_name"):
                            s_info = _describe_source(str(st["table_name"]))
                            sources_seen[s_info["table_name"]] = s_info
                            sub_sources.append(s_info["source_label"])

                elements.append(
                    {
                        "item_id": item.item_id,
                        "title": item.title,
                        "element_type": str(widget_type),
                        "size": f"{item.w}×{item.h}",
                        "plugins": _extract_plugins(cfg),
                        "sub_sources": sub_sources,
                        **src,
                    }
                )
            dashboards_detailed.append(
                {
                    "id": dash.id,
                    "title": dash.title,
                    "category": dash.category,
                    "description": dash.description,
                    "created_at": dash.created_at,
                    "updated_at": dash.updated_at,
                    "elements_count": len(elements),
                    "data_sources": list(sources_seen.values()),
                    "elements": elements,
                }
            )

        notebooks_detailed = []
        for nb in NotebookDocument.objects.filter(user=target):
            nb_json = nb.nbformat_json if isinstance(nb.nbformat_json, dict) else {}
            raw_cells = nb_json.get("cells") if isinstance(nb_json.get("cells"), list) else []
            code_cells = [c for c in raw_cells if isinstance(c, dict) and c.get("cell_type") == "code"]
            md_cells = [c for c in raw_cells if isinstance(c, dict) and c.get("cell_type") == "markdown"]
            elements = [
                {
                    "title": f"Célula {idx + 1} ({c.get('cell_type', 'code')})",
                    "element_type": str(c.get("cell_type", "code")),
                    "source_label": f"Kernel {nb.kernel.upper()}",
                    "table_name": f"notebook:{nb.id}",
                    "plugins": [nb.kernel],
                }
                for idx, c in enumerate(raw_cells[:25])
                if isinstance(c, dict)
            ]
            notebooks_detailed.append(
                {
                    "id": nb.id,
                    "title": nb.title,
                    "kernel": nb.kernel,
                    "description": nb.description,
                    "created_at": nb.created_at,
                    "updated_at": nb.updated_at,
                    "elements_count": len(raw_cells),
                    "code_cells_count": len(code_cells),
                    "markdown_cells_count": len(md_cells),
                    "data_sources": [
                        {
                            "table_name": f"notebook:{nb.id}",
                            "source_label": f"Notebook {nb.kernel.upper()}",
                        }
                    ],
                    "elements": elements,
                }
            )

        malicious_types = [
            "malicious_sql",
            "malicious_notebook",
            "malicious_upload",
            "unauthorized_access",
        ]
        error_types = ["sql_error", "visual_error", "notebook_error"]

        return Response(
            {
                "user": {
                    "id": target.id,
                    "email": target.email,
                    "username": target.username,
                    "role": target.role,
                    "date_joined": target.date_joined,
                    "last_login": target.last_login,
                },
                "session_stats": {
                    "total_actions": logs.count(),
                    "sql_queries_count": logs.filter(event_type="sql_query").count(),
                    "malicious_count": logs.filter(event_type__in=malicious_types).count(),
                    "errors_count": logs.filter(event_type__in=error_types).count(),
                    "notebooks_count": len(notebooks_detailed),
                },
                "sql_queries": AuditLogSerializer(
                    logs.filter(event_type="sql_query")[:30], many=True
                ).data,
                "malicious_attempts": AuditLogSerializer(
                    logs.filter(event_type__in=malicious_types)[:50], many=True
                ).data,
                "pages_accessed": AuditLogSerializer(
                    logs.filter(method="GET")[:30], many=True
                ).data,
                "reports_created": reports_detailed,
                "dashboards_created": dashboards_detailed,
                "notebooks_created": notebooks_detailed,
            }
        )


class GlobalSearchView(APIView):
    """Modular system-wide search across users, clients, dashboards, and reports."""

    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        from django.db.models import Q

        q = (request.query_params.get("q") or "").strip()
        if not q:
            return Response(
                {"users": [], "clients": [], "dashboards": [], "reports": []}
            )

        users_qs = User.objects.filter(
            Q(email__icontains=q) | Q(username__icontains=q)
        )[:8]
        clients_qs = Client.objects.filter(
            Q(name__icontains=q) | Q(code__icontains=q)
        )[:8]
        dashboards_qs = DashboardCanvas.objects.filter(
            Q(title__icontains=q) | Q(description__icontains=q)
        )[:8]
        reports_qs = Report.objects.filter(title__icontains=q)[:8]

        return Response(
            {
                "users": [
                    {"id": u.id, "title": u.email, "subtitle": u.role}
                    for u in users_qs
                ],
                "clients": [
                    {"id": c.id, "title": c.name, "subtitle": c.code}
                    for c in clients_qs
                ],
                "dashboards": [
                    {
                        "id": d.id,
                        "title": d.title,
                        "subtitle": d.description or d.category,
                        "icon_name": d.icon_name,
                    }
                    for d in dashboards_qs
                ],
                "reports": [
                    {"id": r.id, "title": r.title, "subtitle": "Relatório"}
                    for r in reports_qs
                ],
            }
        )


class InflationAnalysisViewSet(viewsets.ModelViewSet):
    """CRUD for saved YtD/YoY/MoM inflation analysis definitions."""

    serializer_class = InflationAnalysisSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        user = self.request.user
        if user.role in {"admin", "manager_global"}:
            return InflationAnalysis.objects.all()
        return InflationAnalysis.objects.filter(user=user)

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)



class StatisticalAnalysisViewSet(viewsets.ModelViewSet):
    """CRUD for saved statistical analyses (SARIMA/SARIMAX, PCA, Correlation, KDE/PDF)."""

    serializer_class = StatisticalAnalysisSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        user = self.request.user
        if user.role in {"admin", "manager_global"}:
            return StatisticalAnalysis.objects.all()
        return StatisticalAnalysis.objects.filter(user=user)

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)


class StatisticalMethodologyViewSet(viewsets.ModelViewSet):
    """CRUD for MetricGate-style custom statistical methodologies with Markdown docs."""

    serializer_class = StatisticalMethodologySerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [filters.SearchFilter]
    search_fields = ["name", "category", "summary"]

    def get_queryset(self):
        user = self.request.user
        qs = (
            StatisticalMethodology.objects.select_related("user")
            .prefetch_related("input_fields")
            .filter(Q(is_public=True) | Q(user=user))
        )
        category = self.request.query_params.get("category")
        if category and category != "all":
            qs = qs.filter(category=category)
        return qs

    def perform_create(self, serializer):
        serializer.save(user=self.request.user)


class RepositoryNodeViewSet(viewsets.ModelViewSet):
    """Treebeard-powered hierarchical file/folder manager for analytical assets.

    RBAC:
    - Admin users can view and manage repositories across all users (with optional `owner_id` filter).
    - Non-admin users can only view and manage their own repository nodes.
    """

    serializer_class = RepositoryNodeSerializer
    permission_classes = [permissions.IsAuthenticated]

    def _is_admin(self, user) -> bool:
        return bool(user and (user.is_superuser or user.role == User.Role.ADMIN))

    def get_queryset(self):
        user = self.request.user
        qs = RepositoryNode.objects.select_related("owner")
        if self._is_admin(user):
            owner_id = self.request.query_params.get("owner_id")
            if owner_id and owner_id != "all":
                qs = qs.filter(owner_id=owner_id)
        else:
            qs = qs.filter(owner=user)

        node_type = self.request.query_params.get("node_type")
        if node_type and node_type != "all":
            qs = qs.filter(node_type=node_type)

        search = (self.request.query_params.get("search") or "").strip()
        if search:
            qs = qs.filter(Q(name__icontains=search) | Q(description__icontains=search))

        return qs.order_by("path")

    def list(self, request, *args, **kwargs):
        qs = self.get_queryset()
        flat = request.query_params.get("flat") == "true"
        parent_id = request.query_params.get("parent_id")
        node_type = request.query_params.get("node_type")
        search = (request.query_params.get("search") or "").strip()

        if not flat and not search and (not node_type or node_type == "all"):
            if parent_id and parent_id != "root":
                try:
                    parent = qs.get(id=int(parent_id))
                except (RepositoryNode.DoesNotExist, ValueError):
                    return Response({"detail": "Pasta não encontrada."}, status=404)
                children = parent.get_children().select_related("owner")
                if not self._is_admin(request.user):
                    children = children.filter(owner=request.user)
                qs = children
            elif parent_id == "root":
                qs = qs.filter(depth=1)

        # Sort folders first, then alphabetically by name
        nodes = sorted(qs, key=lambda n: (0 if n.node_type == "folder" else 1, n.name.lower()))
        serializer = self.get_serializer(nodes, many=True)
        return Response(serializer.data)

    def create(self, request, *args, **kwargs):
        name = (request.data.get("name") or "").strip()
        if not name:
            return Response({"detail": "Informe o nome do item ou pasta."}, status=400)

        node_type = request.data.get("node_type", "folder")
        valid_types = {c[0] for c in RepositoryNode.NODE_TYPE_CHOICES}
        if node_type not in valid_types:
            return Response({"detail": f"Tipo inválido: {node_type}"}, status=400)

        parent_id = request.data.get("parent_id")
        target_owner = request.user
        if self._is_admin(request.user) and request.data.get("owner_id"):
            try:
                target_owner = User.objects.get(id=int(request.data["owner_id"]))
            except (User.DoesNotExist, ValueError):
                return Response({"detail": "Usuário proprietário não encontrado."}, status=404)

        node_kwargs = {
            "owner": target_owner,
            "name": name,
            "node_type": node_type,
            "description": str(request.data.get("description") or ""),
            "icon": str(request.data.get("icon") or ""),
            "color": str(request.data.get("color") or ""),
            "resource_id": request.data.get("resource_id"),
            "metadata": request.data.get("metadata") if isinstance(request.data.get("metadata"), dict) else {},
        }

        if parent_id:
            try:
                parent_qs = RepositoryNode.objects.all()
                if not self._is_admin(request.user):
                    parent_qs = parent_qs.filter(owner=request.user)
                parent = parent_qs.get(id=int(parent_id))
            except (RepositoryNode.DoesNotExist, ValueError):
                return Response({"detail": "Pasta destino não encontrada."}, status=404)
            if parent.node_type != "folder":
                return Response({"detail": "O destino deve ser uma pasta."}, status=400)
            node_kwargs["owner"] = parent.owner
            node = parent.add_child(**node_kwargs)
        else:
            node = RepositoryNode.add_root(**node_kwargs)

        serializer = self.get_serializer(node)
        return Response(serializer.data, status=201)

    def destroy(self, request, *args, **kwargs):
        instance = self.get_object()
        # MP_Node.delete() deletes the node and its entire subtree cleanly
        instance.delete()
        return Response(status=204)

    @action(detail=True, methods=["post"])
    def move(self, request, pk=None):
        node = self.get_object()
        target_parent_id = request.data.get("target_parent_id")

        if target_parent_id is None or target_parent_id == "" or target_parent_id == "root":
            if node.depth > 1:
                first_root = RepositoryNode.get_first_root_node()
                if first_root and first_root.id != node.id:
                    node.move(first_root, pos="last-sibling")
            node.refresh_from_db()
            return Response(self.get_serializer(node).data)

        try:
            target_qs = RepositoryNode.objects.all()
            if not self._is_admin(request.user):
                target_qs = target_qs.filter(owner=request.user)
            target = target_qs.get(id=int(target_parent_id))
        except (RepositoryNode.DoesNotExist, ValueError):
            return Response({"detail": "Pasta destino não encontrada."}, status=404)

        if target.node_type != "folder":
            return Response({"detail": "O destino deve ser uma pasta."}, status=400)
        if target.id == node.id or target.is_descendant_of(node):
            return Response(
                {"detail": "Não é possível mover uma pasta para dentro dela mesma."},
                status=400,
            )

        node.move(target, pos="last-child")
        node.refresh_from_db()
        return Response(self.get_serializer(node).data)

    @action(detail=True, methods=["post"])
    def duplicate(self, request, pk=None):
        """Duplicates a repository node (and deep-clones Report, Dashboard, or Notebook)."""
        import copy as _copy

        node = self.get_object()
        if node.node_type == "folder":
            return Response(
                {"detail": "Duplicação direta de pastas não é suportada."},
                status=400,
            )

        new_name = str(request.data.get("name") or f"{node.name} (Cópia)").strip()[:180]
        new_resource_id = node.resource_id
        new_meta = _copy.deepcopy(node.metadata if isinstance(node.metadata, dict) else {})

        if node.node_type == "report" and node.resource_id:
            try:
                src = Report.objects.prefetch_related("tabs").get(id=node.resource_id)
                cloned = Report.objects.create(user=request.user, title=new_name[:160])
                for tab in src.tabs.all():
                    ReportTab.objects.create(
                        report=cloned,
                        title=tab.title,
                        table_name=tab.table_name,
                        perspective_config=tab.perspective_config,
                        order=tab.order,
                    )
                new_resource_id = cloned.id
            except Report.DoesNotExist:
                pass
        elif node.node_type == "dashboard" and node.resource_id:
            try:
                src = DashboardCanvas.objects.prefetch_related("items").get(id=node.resource_id)
                cloned = DashboardCanvas.objects.create(
                    user=request.user,
                    title=new_name[:160],
                    description=src.description,
                    icon_name=src.icon_name,
                    category=src.category,
                )
                for item in src.items.all():
                    DashboardCanvasItem.objects.create(
                        dashboard=cloned,
                        item_id=item.item_id,
                        title=item.title,
                        table_name=item.table_name,
                        perspective_config=item.perspective_config,
                        x=item.x,
                        y=item.y,
                        w=item.w,
                        h=item.h,
                    )
                new_resource_id = cloned.id
            except DashboardCanvas.DoesNotExist:
                pass
        elif node.node_type == "notebook" and node.resource_id:
            try:
                src = NotebookDocument.objects.get(id=node.resource_id)
                cloned = NotebookDocument.objects.create(
                    user=request.user,
                    title=new_name[:180],
                    description=src.description,
                    kernel=src.kernel,
                    nbformat_json=_copy.deepcopy(
                        src.nbformat_json if isinstance(src.nbformat_json, dict) else {}
                    ),
                )
                new_resource_id = cloned.id
            except NotebookDocument.DoesNotExist:
                pass

        parent = node.get_parent()
        node_kwargs = {
            "owner": node.owner,
            "name": new_name,
            "node_type": node.node_type,
            "description": node.description,
            "icon": node.icon,
            "color": node.color,
            "resource_id": new_resource_id,
            "metadata": new_meta,
        }
        dup_node = (
            parent.add_child(**node_kwargs)
            if parent is not None
            else RepositoryNode.add_root(**node_kwargs)
        )
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method="POST",
            path=f"/api/repository-nodes/{node.id}/duplicate/",
            event_type=f"{node.node_type}_duplicate",
            details=f"Item '{node.name}' duplicado para '{dup_node.name}' no repositório.",
            status_code=201,
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response(self.get_serializer(dup_node).data, status=201)

    @action(detail=False, methods=["get"])
    def owners(self, request):
        if not self._is_admin(request.user):
            return Response(
                [{"id": request.user.id, "email": request.user.email, "username": request.user.username}]
            )
        users = User.objects.filter(is_active=True).order_by("email")
        return Response(
            [
                {"id": u.id, "email": u.email, "username": u.username, "role": u.role}
                for u in users
            ]
        )

    @action(detail=False, methods=["get"])
    def available_resources(self, request):
        """Lists existing SQL queries, visuals, reports, dashboards, workspaces,
        and analyses that can be linked into repository folders.
        """
        user = request.user
        is_admin = self._is_admin(user)
        owner_id = request.query_params.get("owner_id") if is_admin else None
        filter_user_id = int(owner_id) if (owner_id and owner_id != "all" and owner_id.isdigit()) else (None if is_admin else user.id)

        def by_user(qs, field="user_id"):
            return qs.filter(**{field: filter_user_id}) if filter_user_id is not None else qs

        items = []
        for s in by_user(SavedAnalysis.objects.filter(kind="sql_query"))[:100]:
            items.append({
                "node_type": "sql_query",
                "resource_id": s.id,
                "name": s.title,
                "metadata": {"table_name": s.table_name},
            })
        for s in by_user(SavedAnalysis.objects.filter(kind="visual_ai"))[:100]:
            items.append({
                "node_type": "visual_ai",
                "resource_id": s.id,
                "name": s.title,
                "metadata": {"table_name": s.table_name},
            })
        for r in by_user(Report.objects.all())[:100]:
            items.append({
                "node_type": "report",
                "resource_id": r.id,
                "name": r.title,
                "metadata": {},
            })
        for d in by_user(DashboardCanvas.objects.all())[:100]:
            items.append({
                "node_type": "dashboard",
                "resource_id": d.id,
                "name": d.title,
                "metadata": {"category": d.category, "description": d.description},
            })
        clients_qs = Client.objects.all() if is_admin else (
            Client.objects.filter(agency_id=user.agency_id) if user.agency_id else Client.objects.none()
        )
        for c in clients_qs[:100]:
            items.append({
                "node_type": "workspace",
                "resource_id": c.id,
                "name": c.name,
                "metadata": {"code": c.code},
            })
        for inf in by_user(InflationAnalysis.objects.all())[:100]:
            items.append({
                "node_type": "inflation",
                "resource_id": inf.id,
                "name": inf.name,
                "metadata": {"mv_name": inf.mv_name, "table_name": inf.table_name},
            })
        for st in by_user(StatisticalAnalysis.objects.all())[:100]:
            items.append({
                "node_type": "statistical",
                "resource_id": st.id,
                "name": st.name,
                "metadata": {"analysis_type": st.analysis_type, "output_table": st.output_table},
            })
        for m in by_user(StatisticalMethodology.objects.all())[:100]:
            items.append({
                "node_type": "methodology",
                "resource_id": m.id,
                "name": m.name,
                "metadata": {"category": m.category, "engine": m.engine},
            })
        for nb in by_user(NotebookDocument.objects.all())[:100]:
            nb_json = nb.nbformat_json if isinstance(nb.nbformat_json, dict) else {}
            cells = nb_json.get("cells")
            items.append({
                "node_type": "notebook",
                "resource_id": nb.id,
                "name": nb.title,
                "metadata": {
                    "kernel": nb.kernel,
                    "cells_count": len(cells) if isinstance(cells, list) else 0,
                },
            })
        return Response(items)

    @action(detail=False, methods=["post"])
    def sync(self, request):
        """Creates default folders and links any unfiled user resources into them."""
        user = request.user
        folder_titles = {
            "sql_query": "Consultas SQL",
            "visual_ai": "Visualizações",
            "report": "Relatórios",
            "dashboard": "Dashboards",
            "workspace": "Workspaces",
            "inflation": "Inflação MV",
            "statistical": "Análises Estatísticas",
            "methodology": "Metodologias",
            "notebook": "Notebooks",
        }
        existing_links = set(
            RepositoryNode.objects.filter(owner=user)
            .exclude(node_type="folder")
            .values_list("node_type", "resource_id")
        )
        root_folders = {
            f.name: f
            for f in RepositoryNode.objects.filter(owner=user, node_type="folder", depth=1)
        }

        def ensure_folder(title: str) -> RepositoryNode:
            if title not in root_folders:
                root_folders[title] = RepositoryNode.add_root(
                    owner=user, name=title, node_type="folder"
                )
            return root_folders[title]

        created_count = 0
        resp = self.available_resources(request)
        for item in resp.data:
            key = (item["node_type"], item["resource_id"])
            if key in existing_links:
                continue
            folder = ensure_folder(folder_titles.get(item["node_type"], "Geral"))
            folder.add_child(
                owner=user,
                name=item["name"],
                node_type=item["node_type"],
                resource_id=item["resource_id"],
                metadata=item.get("metadata") or {},
            )
            existing_links.add(key)
            created_count += 1

        return Response({"synced": created_count})


class ApiEndpointSourceViewSet(viewsets.ModelViewSet):
    """CRUD + secure SSRF-validated GET proxy for external API sources."""

    serializer_class = ApiEndpointSourceSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [filters.SearchFilter]
    search_fields = ["name", "url", "description", "endpoint_type"]

    def get_queryset(self):
        user = self.request.user
        if user.is_superuser or user.role == User.Role.ADMIN:
            return ApiEndpointSource.objects.select_related("owner").all()
        return ApiEndpointSource.objects.select_related("owner").filter(owner=user)

    def perform_create(self, serializer):
        serializer.save(owner=self.request.user)

    @action(detail=True, methods=["post"])
    def fetch(self, request, pk=None):
        """Executes a saved HTTP GET endpoint server-side with SSRF & secret protection."""
        source = self.get_object()
        if source.endpoint_type != "get":
            return Response(
                {"detail": "Este endpoint é do tipo WebSocket. Conecte via cliente WS."},
                status=400,
            )
        try:
            result = fetch_get_endpoint(
                url=source.url,
                auth_type=source.auth_type,
                auth_header_name=source.auth_header_name,
                auth_secret=source.auth_secret,
                custom_headers=source.custom_headers,
                query_params=source.query_params,
                data_path=source.data_path,
                max_rows=source.max_rows,
            )
            return Response(result)
        except ValueError as exc:
            return Response({"detail": str(exc)}, status=400)
        except Exception as exc:
            return Response(
                {"detail": f"Erro ao consultar API externa: {exc}"},
                status=502,
            )

    @action(detail=False, methods=["post"])
    def test_fetch(self, request):
        """Tests an ad-hoc HTTP GET endpoint or validates a WebSocket URL before saving."""
        endpoint_type = (request.data.get("endpoint_type") or "get").strip().lower()
        url = (request.data.get("url") or "").strip()
        if endpoint_type == "websocket":
            try:
                safe_url = validate_external_url(url, "websocket")
                return Response({"valid": True, "url": safe_url, "detail": "URL WebSocket válida."})
            except ValueError as exc:
                return Response({"detail": str(exc)}, status=400)
        try:
            result = fetch_get_endpoint(
                url=url,
                auth_type=request.data.get("auth_type") or "none",
                auth_header_name=request.data.get("auth_header_name") or "Authorization",
                auth_secret=request.data.get("auth_secret") or "",
                custom_headers=request.data.get("custom_headers") or {},
                query_params=request.data.get("query_params") or {},
                data_path=request.data.get("data_path") or "",
                max_rows=int(request.data.get("max_rows") or 500),
            )
            return Response(result)
        except ValueError as exc:
            return Response({"detail": str(exc)}, status=400)
        except Exception as exc:
            return Response(
                {"detail": f"Erro ao testar API externa: {exc}"},
                status=502,
            )


class DataSyncJobViewSet(viewsets.ModelViewSet):
    """Admin-only CRUD & run-log recording for scheduled external DB sync jobs."""

    serializer_class = DataSyncJobSerializer
    permission_classes = [IsAdminOnly]
    queryset = DataSyncJob.objects.prefetch_related("run_logs").all()

    def perform_create(self, serializer):
        freq = serializer.validated_data.get("frequency_minutes", 60)
        serializer.save(
            created_by=self.request.user,
            next_run_at=timezone.now() + timedelta(minutes=freq),
        )

    @action(detail=True, methods=["get"])
    def logs(self, request, pk=None):
        job = self.get_object()
        return Response(
            DataSyncRunLogSerializer(job.run_logs.all()[:30], many=True).data
        )

    @action(detail=True, methods=["get"])
    def secret(self, request, pk=None):
        """Admin-only server-to-server retrieval of stored credentials (e.g. BQ SA JSON)."""
        job = self.get_object()
        return Response({"auth_secret": job.auth_secret or ""})

    @action(detail=True, methods=["post"])
    def record_run(self, request, pk=None):
        """Records the outcome and cascade details of a sync execution."""
        job = self.get_object()
        now = timezone.now()
        status_val = (request.data.get("status") or "success").strip()
        rows_loaded = int(request.data.get("rows_loaded") or 0)
        duration_ms = float(request.data.get("duration_ms") or 0.0)
        cascaded_mvs = request.data.get("cascaded_mvs") or []
        cascaded_views = request.data.get("cascaded_views") or []
        cascaded_analyses = request.data.get("cascaded_analyses") or []
        error_message = str(request.data.get("error_message") or "")

        log = DataSyncRunLog.objects.create(
            job=job,
            finished_at=now,
            status=status_val,
            rows_loaded=rows_loaded,
            duration_ms=duration_ms,
            cascaded_mvs=cascaded_mvs,
            cascaded_views=cascaded_views,
            cascaded_analyses=cascaded_analyses,
            error_message=error_message,
        )
        job.last_run_at = now
        job.next_run_at = now + timedelta(minutes=max(1, job.frequency_minutes))
        job.last_status = status_val
        job.last_duration_ms = duration_ms
        job.last_rows_loaded = rows_loaded
        job.last_cascade_summary = {
            "mvs": cascaded_mvs,
            "views": cascaded_views,
            "analyses": cascaded_analyses,
        }
        job.last_error = error_message
        job.save()
        return Response(
            {
                "job": self.get_serializer(job).data,
                "log": DataSyncRunLogSerializer(log).data,
            }
        )


def _normalize_nbformat(raw_nb: dict | None, kernel: str = "python") -> dict:
    """Normalizes any nbformat JSON dict into a valid nbformat v4.5 structure."""
    nb = dict(raw_nb) if isinstance(raw_nb, dict) else {}
    raw_cells = nb.get("cells")
    cells = []
    if isinstance(raw_cells, list):
        for idx, c in enumerate(raw_cells):
            if not isinstance(c, dict):
                continue
            cell_type = c.get("cell_type", "code")
            if cell_type not in {"code", "markdown", "raw"}:
                cell_type = "code"
            source = c.get("source", "")
            if isinstance(source, list):
                source = "".join(str(line) for line in source)
            elif not isinstance(source, str):
                source = str(source)
            cell_obj = {
                "id": str(c.get("id") or f"cell-{idx + 1}"),
                "cell_type": cell_type,
                "metadata": c.get("metadata") if isinstance(c.get("metadata"), dict) else {},
                "source": source,
            }
            if cell_type == "code":
                cell_obj["execution_count"] = c.get("execution_count")
                cell_obj["outputs"] = (
                    c.get("outputs") if isinstance(c.get("outputs"), list) else []
                )
            cells.append(cell_obj)

    if not cells:
        starter_code = (
            "# Exemplo em Python — acesso direto ao Data Lake\n"
            "print('Tabelas disponíveis:', list_tables())\n"
            if kernel == "python"
            else "# Exemplo em R\nx <- rnorm(100)\nsummary(x)\nhist(x, col = '#6366f1', main = 'Distribuição Normal')\n"
        )
        cells = [
            {
                "id": "cell-1",
                "cell_type": "markdown",
                "metadata": {},
                "source": "# Novo Notebook Analítico\nUse **Shift+Enter** ou o botão **Executar** para rodar cada célula.",
            },
            {
                "id": "cell-2",
                "cell_type": "code",
                "metadata": {},
                "execution_count": None,
                "source": starter_code,
                "outputs": [],
            },
        ]

    kernelspec = (
        {"display_name": "R", "language": "R", "name": "ir"}
        if kernel == "r"
        else {"display_name": "Python 3", "language": "python", "name": "python3"}
    )
    meta = dict(nb.get("metadata") or {})
    meta.setdefault("kernelspec", kernelspec)
    meta.setdefault(
        "language_info",
        {"name": "R" if kernel == "r" else "python"},
    )
    return {
        "nbformat": 4,
        "nbformat_minor": 5,
        "metadata": meta,
        "cells": cells,
    }


def _detect_kernel_from_nb(raw_nb: dict) -> str:
    meta = raw_nb.get("metadata") if isinstance(raw_nb, dict) else {}
    if not isinstance(meta, dict):
        return "python"
    ks = meta.get("kernelspec") if isinstance(meta.get("kernelspec"), dict) else {}
    lang_info = (
        meta.get("language_info") if isinstance(meta.get("language_info"), dict) else {}
    )
    lang = str(ks.get("language") or lang_info.get("name") or ks.get("name") or "").lower()
    if lang in {"r", "ir"}:
        return "r"
    return "python"


class NotebookDocumentViewSet(viewsets.ModelViewSet):
    """CRUD + .ipynb import/export for JupyterLab-style analytical notebooks."""

    serializer_class = NotebookDocumentSerializer
    permission_classes = [permissions.IsAuthenticated]
    filter_backends = [filters.SearchFilter]
    search_fields = ["title", "description", "kernel"]

    def get_queryset(self):
        user = self.request.user
        qs = NotebookDocument.objects.select_related("user")
        if user.is_superuser or user.role == User.Role.ADMIN:
            return qs
        return qs.filter(user=user)

    def perform_create(self, serializer):
        kernel = serializer.validated_data.get("kernel", "python")
        raw_nb = serializer.validated_data.get("nbformat_json")
        normalized = _normalize_nbformat(raw_nb, kernel=kernel)
        serializer.save(user=self.request.user, nbformat_json=normalized)

    def perform_update(self, serializer):
        kernel = serializer.validated_data.get(
            "kernel", serializer.instance.kernel
        )
        raw_nb = serializer.validated_data.get("nbformat_json")
        if raw_nb is not None:
            serializer.save(nbformat_json=_normalize_nbformat(raw_nb, kernel=kernel))
        else:
            serializer.save()

    @action(detail=False, methods=["post"])
    def import_ipynb(self, request):
        """Imports a standard .ipynb JSON payload or uploaded file."""
        import json as _json

        raw_nb = None
        filename = str(request.data.get("filename") or request.data.get("title") or "").strip()

        if "file" in request.FILES:
            uploaded = request.FILES["file"]
            if not filename:
                filename = uploaded.name
            if uploaded.size > 10 * 1024 * 1024:
                AuditLog.objects.create(
                    user=request.user,
                    method="POST",
                    path="/api/notebooks/import_ipynb/",
                    event_type="malicious_upload",
                    details=f"Upload .ipynb excedeu 10 MB: {filename} ({uploaded.size} bytes)",
                    status_code=400,
                )
                return Response(
                    {"detail": "O arquivo .ipynb excede o limite máximo de 10 MB."},
                    status=400,
                )
            try:
                raw_nb = _json.loads(uploaded.read().decode("utf-8"))
            except Exception as exc:
                AuditLog.objects.create(
                    user=request.user,
                    method="POST",
                    path="/api/notebooks/import_ipynb/",
                    event_type="malicious_upload",
                    details=f"Arquivo .ipynb malformado: {filename} | {exc}",
                    status_code=400,
                )
                return Response(
                    {"detail": f"Arquivo .ipynb inválido: {exc}"}, status=400
                )
        else:
            payload = request.data.get("nbformat_json") or request.data.get("content")
            if isinstance(payload, str):
                try:
                    raw_nb = _json.loads(payload)
                except Exception as exc:
                    return Response(
                        {"detail": f"JSON .ipynb inválido: {exc}"}, status=400
                    )
            elif isinstance(payload, dict):
                raw_nb = payload

        if not isinstance(raw_nb, dict) or not isinstance(raw_nb.get("cells"), list):
            return Response(
                {"detail": "O arquivo .ipynb precisa conter um objeto JSON válido com 'cells'."},
                status=400,
            )

        detected_kernel = request.data.get("kernel") or _detect_kernel_from_nb(raw_nb)
        if detected_kernel not in {"python", "r"}:
            detected_kernel = "python"

        title = filename.rsplit(".", 1)[0] if filename.lower().endswith(".ipynb") else filename
        if not title:
            title = "Notebook Importado"

        normalized = _normalize_nbformat(raw_nb, kernel=detected_kernel)
        doc = NotebookDocument.objects.create(
            user=request.user,
            title=title[:180],
            description=str(request.data.get("description") or ""),
            kernel=detected_kernel,
            nbformat_json=normalized,
        )
        return Response(self.get_serializer(doc).data, status=201)

    @action(detail=True, methods=["get"])
    def export_ipynb(self, request, pk=None):
        """Returns the clean nbformat v4.5 JSON ready for .ipynb download."""
        doc = self.get_object()
        normalized = _normalize_nbformat(doc.nbformat_json, kernel=doc.kernel)
        # Convert cell sources to nbformat line-array convention for broad Jupyter compatibility
        export_nb = {
            "nbformat": 4,
            "nbformat_minor": 5,
            "metadata": normalized.get("metadata", {}),
            "cells": [],
        }
        for c in normalized.get("cells", []):
            cell_copy = dict(c)
            src = cell_copy.get("source", "")
            if isinstance(src, str):
                cell_copy["source"] = src.splitlines(keepends=True) if src else []
            export_nb["cells"].append(cell_copy)
        return Response(export_nb)

    @action(detail=True, methods=["post"])
    def export_dashboard(self, request, pk=None):
        """Exports selected notebook cells as a DashboardCanvas with custom widget
        names and editable grid layout (analogous to Report Builder / Canvas).
        """
        doc = self.get_object()
        normalized = _normalize_nbformat(doc.nbformat_json, kernel=doc.kernel)
        cells_by_id = {str(c.get("id")): c for c in normalized.get("cells", [])}

        title = (request.data.get("title") or f"{doc.title} (Dashboard)").strip()[:160]
        description = str(request.data.get("description") or doc.description or "").strip()
        category = str(request.data.get("category") or "geral").strip()[:64]
        layout_items = request.data.get("layout_items")
        if not isinstance(layout_items, list) or not layout_items:
            return Response(
                {"detail": "Informe ao menos um widget em 'layout_items'."},
                status=400,
            )

        dashboard = DashboardCanvas.objects.create(
            user=request.user,
            title=title,
            description=description,
            category=category,
            icon_name="science",
        )

        created_items = []
        metadata_changed = False
        for idx, entry in enumerate(layout_items):
            if not isinstance(entry, dict) or entry.get("included", True) is False:
                continue
            cell_id = str(entry.get("cell_id") or "")
            cell = cells_by_id.get(cell_id)
            if not cell:
                continue

            widget_title = str(entry.get("title") or f"Widget {idx + 1}").strip()[:160]
            cell_meta = cell.setdefault("metadata", {})
            if isinstance(cell_meta, dict) and cell_meta.get("widget_title") != widget_title:
                cell_meta["widget_title"] = widget_title
                metadata_changed = True

            cell_type = cell.get("cell_type", "code")
            cfg = (
                {
                    "type": "notebook_markdown",
                    "notebook_id": doc.id,
                    "cell_id": cell_id,
                    "kernel": doc.kernel,
                    "markdown": cell.get("source", ""),
                }
                if cell_type == "markdown"
                else {
                    "type": "notebook_output",
                    "notebook_id": doc.id,
                    "cell_id": cell_id,
                    "kernel": doc.kernel,
                    "source": cell.get("source", ""),
                    "outputs": cell.get("outputs", []),
                }
            )
            item = DashboardCanvasItem.objects.create(
                dashboard=dashboard,
                item_id=f"nb-{cell_id[:48]}-{idx + 1}",
                title=widget_title,
                table_name=f"notebook_{doc.id}",
                perspective_config=cfg,
                x=max(0, min(11, int(entry.get("x") or 0))),
                y=max(0, int(entry.get("y") or 0)),
                w=max(1, min(12, int(entry.get("w") or 6))),
                h=max(1, min(12, int(entry.get("h") or 4))),
            )
            created_items.append(item)

        if not created_items:
            dashboard.delete()
            return Response(
                {"detail": "Nenhum widget válido selecionado para exportação."},
                status=400,
            )

        if metadata_changed:
            doc.nbformat_json = normalized
            doc.save(update_fields=["nbformat_json", "updated_at"])

        return Response(
            DashboardCanvasSerializer(dashboard, context={"request": request}).data,
            status=201,
        )

    @action(detail=True, methods=["post"])
    def duplicate(self, request, pk=None):
        """Clones a NotebookDocument (nbformat JSON and metadata) into a new notebook."""
        import copy as _copy

        source = self.get_object()
        new_title = str(request.data.get("title") or f"{source.title} (Cópia)").strip()[:180]
        cloned_nb = _copy.deepcopy(
            source.nbformat_json if isinstance(source.nbformat_json, dict) else {}
        )
        copy_doc = NotebookDocument.objects.create(
            user=request.user,
            title=new_title,
            description=source.description,
            kernel=source.kernel,
            nbformat_json=cloned_nb,
        )
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method="POST",
            path=f"/api/notebooks/{source.id}/duplicate/",
            event_type="notebook_duplicate",
            details=f"Notebook '{source.title}' copiado para '{copy_doc.title}' (id={copy_doc.id}).",
            status_code=201,
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response(
            self.get_serializer(copy_doc, context={"request": request}).data,
            status=201,
        )

    @action(detail=True, methods=["get", "post"], url_path="files")
    def workspace_files(self, request, pk=None):
        """Lists or uploads local data files in this user's isolated notebook workspace."""
        import os
        import re

        ALLOWED_EXTS = {
            ".csv", ".tsv", ".txt", ".json", ".xlsx", ".xls",
            ".parquet", ".feather", ".rds", ".rdata",
        }
        MAX_BYTES = 25 * 1024 * 1024  # 25 MB

        doc = self.get_object()
        owner = request.user

        if request.method == "GET":
            qs = NotebookWorkspaceFile.objects.filter(notebook=doc, user=owner)
            return Response(NotebookWorkspaceFileSerializer(qs, many=True).data)

        uploaded = request.FILES.get("file")
        if not uploaded:
            return Response({"detail": "Envie um arquivo no campo 'file'."}, status=400)

        raw_name = os.path.basename(uploaded.name or "")
        safe_name = re.sub(r"[^a-zA-Z0-9._-]", "_", raw_name)[:120]
        _, ext = os.path.splitext(safe_name.lower())
        if not safe_name or ext not in ALLOWED_EXTS:
            AuditLog.objects.create(
                user=owner,
                user_email=owner.email,
                method="POST",
                path=f"/api/notebooks/{doc.id}/files/",
                event_type="malicious_upload",
                details=f"Extensão não permitida no workspace do notebook: {raw_name}",
                status_code=400,
                ip_address=request.META.get("REMOTE_ADDR", "")[:64],
            )
            return Response(
                {
                    "detail": (
                        f"Extensão '{ext or '?'}' não permitida. Use: "
                        + ", ".join(sorted(ALLOWED_EXTS))
                    )
                },
                status=400,
            )

        if uploaded.size > MAX_BYTES:
            return Response(
                {"detail": "O arquivo excede o limite máximo de 25 MB."},
                status=400,
            )

        existing = NotebookWorkspaceFile.objects.filter(
            notebook=doc, user=owner, filename=safe_name
        ).first()
        if existing:
            existing.file.delete(save=False)
            existing.file = uploaded
            existing.content_type = uploaded.content_type or ""
            existing.size_bytes = uploaded.size
            existing.save()
            ws_file = existing
        else:
            ws_file = NotebookWorkspaceFile.objects.create(
                notebook=doc,
                user=owner,
                filename=safe_name,
                content_type=uploaded.content_type or "",
                size_bytes=uploaded.size,
                file=uploaded,
            )

        AuditLog.objects.create(
            user=owner,
            user_email=owner.email,
            method="POST",
            path=f"/api/notebooks/{doc.id}/files/",
            event_type="notebook_file_upload",
            details=f"Arquivo '{safe_name}' ({uploaded.size} bytes) enviado para nb={doc.id}.",
            status_code=201,
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response(
            NotebookWorkspaceFileSerializer(ws_file).data,
            status=201,
        )

    @action(
        detail=True,
        methods=["delete"],
        url_path=r"files/(?P<file_id>[0-9]+)",
    )
    def delete_workspace_file(self, request, pk=None, file_id=None):
        """Deletes a file from this user's isolated notebook workspace."""
        doc = self.get_object()
        ws_file = NotebookWorkspaceFile.objects.filter(
            id=file_id, notebook=doc, user=request.user
        ).first()
        if not ws_file:
            return Response({"detail": "Arquivo não encontrado."}, status=404)
        name = ws_file.filename
        ws_file.delete()
        AuditLog.objects.create(
            user=request.user,
            user_email=request.user.email,
            method="DELETE",
            path=f"/api/notebooks/{doc.id}/files/{file_id}/",
            event_type="notebook_file_delete",
            details=f"Arquivo '{name}' removido do workspace do notebook nb={doc.id}.",
            status_code=200,
            ip_address=request.META.get("REMOTE_ADDR", "")[:64],
        )
        return Response(status=204)
