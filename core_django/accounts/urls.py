from django.urls import include, path
from rest_framework.routers import DefaultRouter
from rest_framework_simplejwt.views import TokenRefreshView, TokenVerifyView

from .access_profiles_api import AccessProfileViewSet
from .client_media_api import ClientMediaLinkViewSet
from .media_channels_api import MediaChannelViewSet
from .notebook_schedule_api import NotebookScheduleViewSet
from .views import (
    AgencyViewSet,
    ApiEndpointSourceViewSet,
    AuditLogViewSet,
    ChatConversationViewSet,
    ClientViewSet,
    CountryViewSet,
    CustomTokenObtainPairView,
    DashboardCanvasViewSet,
    DataSyncJobViewSet,
    GlobalSearchView,
    InflationAnalysisViewSet,
    NotebookDocumentViewSet,
    ReportViewSet,
    RepositoryNodeViewSet,
    SavedAnalysisViewSet,
    StatisticalAnalysisViewSet,
    StatisticalMethodologyViewSet,
    UserViewSet,
)

router = DefaultRouter()
router.register(r"countries", CountryViewSet, basename="country")
router.register(r"agencies", AgencyViewSet, basename="agency")
router.register(r"clients", ClientViewSet, basename="client")
router.register(r"users", UserViewSet, basename="user")
router.register(r"chat-conversations", ChatConversationViewSet, basename="chat-conversation")
router.register(r"saved-analyses", SavedAnalysisViewSet, basename="saved-analysis")
router.register(r"reports", ReportViewSet, basename="report")
router.register(r"dashboards", DashboardCanvasViewSet, basename="dashboard")
router.register(r"audit", AuditLogViewSet, basename="audit")
router.register(r"inflation-analyses", InflationAnalysisViewSet, basename="inflation-analysis")
router.register(r"statistical-analyses", StatisticalAnalysisViewSet, basename="statistical-analysis")
router.register(r"statistical-methodologies", StatisticalMethodologyViewSet, basename="statistical-methodology")
router.register(r"repository-nodes", RepositoryNodeViewSet, basename="repository-node")
router.register(r"api-endpoints", ApiEndpointSourceViewSet, basename="api-endpoint")
router.register(r"data-sync-jobs", DataSyncJobViewSet, basename="data-sync-job")
router.register(r"notebooks", NotebookDocumentViewSet, basename="notebook")
router.register(r"notebook-schedules", NotebookScheduleViewSet, basename="notebook-schedule")
router.register(r"access-profiles", AccessProfileViewSet, basename="access-profile")
router.register(r"media-channels", MediaChannelViewSet, basename="media-channel")
router.register(r"client-media-links", ClientMediaLinkViewSet, basename="client-media-link")

urlpatterns = [
    path("auth/token/", CustomTokenObtainPairView.as_view(), name="token_obtain_pair"),
    path("auth/token/refresh/", TokenRefreshView.as_view(), name="token_refresh"),
    path("auth/token/verify/", TokenVerifyView.as_view(), name="token_verify"),
    path("search/", GlobalSearchView.as_view(), name="global-search"),
    path("", include(router.urls)),
]

