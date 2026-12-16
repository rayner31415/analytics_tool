from django.db.models import Count, Q
from django.utils import timezone
from datetime import timedelta
from rest_framework import filters, permissions, viewsets
from rest_framework.decorators import action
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
    DashboardFavorite,
    DashboardShare,
    DataSyncJob,
    DataSyncRunLog,
    InflationAnalysis,
    Report,
    ReportShare,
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
        user = self.request.user
        base_qs = Client.objects.select_related("agency").prefetch_related(
            "agencies", "agencies__country"
        )
        if user.is_superuser or user.role in {
            User.Role.ADMIN,
            User.Role.MANAGER_GLOBAL,
        }:
            return base_qs.distinct()
        if user.agency_id:
            return base_qs.filter(
                Q(agencies__id=user.agency_id) | Q(agency_id=user.agency_id)
            ).distinct()
        return base_qs.none()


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


class ChatConversationViewSet(viewsets.ModelViewSet):
    serializer_class = ChatConversationSerializer
    permission_classes = [permissions.IsAuthenticated]

    def get_queryset(self):
        return ChatConversation.objects.prefetch_related("messages").filter(
            user=self.request.user
        )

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


class AuditLogViewSet(viewsets.ReadOnlyModelViewSet):
    serializer_class = AuditLogSerializer
    permission_classes = [IsAdminOnly]
    filter_backends = [filters.SearchFilter]
    search_fields = ["user_email", "path", "method"]

    def get_queryset(self):
        qs = AuditLog.objects.all()
        method = self.request.query_params.get("method")
        if method and method != "ALL":
            qs = qs.filter(method=method)
        return qs

    @action(detail=False, methods=["get"])
    def summary(self, request):
        qs = AuditLog.objects.all()
        by_method = list(
            qs.values("method").annotate(count=Count("id")).order_by("-count")
        )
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
                "sql_errors": qs.filter(event_type="sql_error").count(),
                "visual_errors": qs.filter(event_type="visual_error").count(),
                "malicious_attempts": qs.filter(event_type="malicious_sql").count(),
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
                    "malicious_count": logs.filter(event_type="malicious_sql").count(),
                    "errors_count": logs.filter(
                        event_type__in=["sql_error", "visual_error"]
                    ).count(),
                },
                "sql_queries": AuditLogSerializer(
                    logs.filter(event_type="sql_query")[:30], many=True
                ).data,
                "malicious_attempts": AuditLogSerializer(
                    logs.filter(event_type="malicious_sql")[:30], many=True
                ).data,
                "pages_accessed": AuditLogSerializer(
                    logs.filter(method="GET")[:30], many=True
                ).data,
                "reports_created": reports_detailed,
                "dashboards_created": dashboards_detailed,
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


class AuditLogViewSet(viewsets.ReadOnlyModelViewSet):
    serializer_class = AuditLogSerializer
    permission_classes = [IsAdminOnly]
    filter_backends = [filters.SearchFilter]
    search_fields = ["user_email", "path", "method"]

    def get_queryset(self):
        qs = AuditLog.objects.all()
        method = self.request.query_params.get("method")
        if method and method != "ALL":
            qs = qs.filter(method=method)
        return qs

    @action(detail=False, methods=["get"])
    def summary(self, request):
        qs = AuditLog.objects.all()
        by_method = list(
            qs.values("method").annotate(count=Count("id")).order_by("-count")
        )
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
                "sql_errors": qs.filter(event_type="sql_error").count(),
                "visual_errors": qs.filter(event_type="visual_error").count(),
                "malicious_attempts": qs.filter(event_type="malicious_sql").count(),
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
                    "malicious_count": logs.filter(event_type="malicious_sql").count(),
                    "errors_count": logs.filter(
                        event_type__in=["sql_error", "visual_error"]
                    ).count(),
                },
                "sql_queries": AuditLogSerializer(
                    logs.filter(event_type="sql_query")[:30], many=True
                ).data,
                "malicious_attempts": AuditLogSerializer(
                    logs.filter(event_type="malicious_sql")[:30], many=True
                ).data,
                "pages_accessed": AuditLogSerializer(
                    logs.filter(method="GET")[:30], many=True
                ).data,
                "reports_created": reports_detailed,
                "dashboards_created": dashboards_detailed,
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


class AuditLogViewSet(viewsets.ReadOnlyModelViewSet):
    serializer_class = AuditLogSerializer
    permission_classes = [IsAdminOnly]
    filter_backends = [filters.SearchFilter]
    search_fields = ["user_email", "path", "method"]

    def get_queryset(self):
        qs = AuditLog.objects.all()
        method = self.request.query_params.get("method")
        if method and method != "ALL":
            qs = qs.filter(method=method)
        return qs

    @action(detail=False, methods=["get"])
    def summary(self, request):
        qs = AuditLog.objects.all()
        by_method = list(
            qs.values("method").annotate(count=Count("id")).order_by("-count")
        )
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
                "sql_errors": qs.filter(event_type="sql_error").count(),
                "visual_errors": qs.filter(event_type="visual_error").count(),
                "malicious_attempts": qs.filter(event_type="malicious_sql").count(),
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
                    "malicious_count": logs.filter(event_type="malicious_sql").count(),
                    "errors_count": logs.filter(
                        event_type__in=["sql_error", "visual_error"]
                    ).count(),
                },
                "sql_queries": AuditLogSerializer(
                    logs.filter(event_type="sql_query")[:30], many=True
                ).data,
                "malicious_attempts": AuditLogSerializer(
                    logs.filter(event_type="malicious_sql")[:30], many=True
                ).data,
                "pages_accessed": AuditLogSerializer(
                    logs.filter(method="GET")[:30], many=True
                ).data,
                "reports_created": reports_detailed,
                "dashboards_created": dashboards_detailed,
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


class AuditLogViewSet(viewsets.ReadOnlyModelViewSet):
    serializer_class = AuditLogSerializer
    permission_classes = [IsAdminOnly]
    filter_backends = [filters.SearchFilter]
    search_fields = ["user_email", "path", "method"]

    def get_queryset(self):
        qs = AuditLog.objects.all()
        method = self.request.query_params.get("method")
        if method and method != "ALL":
            qs = qs.filter(method=method)
        return qs

    @action(detail=False, methods=["get"])
    def summary(self, request):
        qs = AuditLog.objects.all()
        by_method = list(
            qs.values("method").annotate(count=Count("id")).order_by("-count")
        )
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
                "sql_errors": qs.filter(event_type="sql_error").count(),
                "visual_errors": qs.filter(event_type="visual_error").count(),
                "malicious_attempts": qs.filter(event_type="malicious_sql").count(),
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
                    "malicious_count": logs.filter(event_type="malicious_sql").count(),
                    "errors_count": logs.filter(
                        event_type__in=["sql_error", "visual_error"]
                    ).count(),
                },
                "sql_queries": AuditLogSerializer(
                    logs.filter(event_type="sql_query")[:30], many=True
                ).data,
                "malicious_attempts": AuditLogSerializer(
                    logs.filter(event_type="malicious_sql")[:30], many=True
                ).data,
                "pages_accessed": AuditLogSerializer(
                    logs.filter(method="GET")[:30], many=True
                ).data,
                "reports_created": reports_detailed,
                "dashboards_created": dashboards_detailed,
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
