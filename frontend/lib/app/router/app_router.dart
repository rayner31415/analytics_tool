import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../ui/core/layout/app_shell.dart';
import '../../ui/core/theme/app_tokens.dart';
import '../../ui/core/widgets/empty_state_view.dart';
import '../../ui/features/access_profiles/views/access_profiles_view.dart';
import '../../ui/features/accounts/views/account_detail_view.dart';
import '../../ui/features/accounts/views/accounts_view.dart';
import '../../ui/features/auth/views/login_view.dart';
import '../../ui/features/dashboard/views/client_media_dashboard_view.dart';
import '../../ui/features/dashboard/views/client_retail_dashboard_view.dart';
import '../../ui/features/dashboard_canvas/views/dashboard_canvas_view.dart';
import '../../ui/features/dashboards_list/views/dashboard_viewer_view.dart';
import '../../ui/features/dashboards_list/views/dashboards_list_view.dart';
import '../../ui/features/report_builder/views/report_builder_view.dart';
import '../../ui/features/admin/views/admin_management_view.dart';
import '../../ui/features/ai_chat/views/ai_chat_view.dart';
import '../../ui/features/analytics_explorer/views/analytics_explorer_view.dart';
import '../../data/services/analytics_fastapi_client.dart';
import '../../ui/features/audit/views/audit_dashboard_view.dart';
import '../../ui/features/inflation_builder/views/inflation_builder_view.dart';
import '../../ui/features/statistical_lab/views/statistical_lab_view.dart';
import '../../ui/features/repository_manager/views/repository_manager_view.dart';
import '../../ui/features/api_sources/views/api_sources_view.dart';
import '../../ui/features/data_sync/views/data_sync_view.dart';
import '../../ui/features/notebooks/views/notebook_studio_view.dart';
import '../../ui/features/forecast/views/lstm_forecast_view.dart';
import '../../ui/features/server_monitor/views/server_monitor_view.dart';
import '../../ui/features/visual_analytics/views/visual_analytics_view.dart';
import '../../ui/features/settings/views/settings_view.dart';
import '../../ui/features/users/views/user_detail_view.dart';
import '../../ui/features/users/views/users_view.dart';
import '../app_dependencies.dart';
import 'app_routes.dart';

import '../../ui/core/l10n/app_localizations.dart';
/// Builds the declarative multi-route [GoRouter] with auth protection and shell.
GoRouter createAppRouter(AppDependencies dependencies) {
  return GoRouter(
    initialLocation: AppRoutes.dashboard,
    refreshListenable: dependencies.authRepository,
    redirect: (context, state) {
      final isLoggedIn = dependencies.authRepository.isAuthenticated;
      final isLoggingIn = state.matchedLocation == AppRoutes.login;

      if (!isLoggedIn && !isLoggingIn) {
        return AppRoutes.login;
      }

      if (isLoggedIn && (isLoggingIn || state.matchedLocation == '/')) {
        return AppRoutes.dashboard;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        builder: (context, state) => LoginView(
          viewModel: dependencies.loginViewModel,
          themeController: dependencies.themeController,
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => AppShell(
          navigationShell: navigationShell,
          accountsRepository: dependencies.accountsRepository,
          authRepository: dependencies.authRepository,
          themeController: dependencies.themeController,
          localeController: dependencies.localeController,
          dashboardViewModel: dependencies.dashboardViewModel,
          usersViewModel: dependencies.usersViewModel,
          accountsViewModel: dependencies.accountsViewModel,
          coreDjangoClient: dependencies.coreDjangoClient,
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.dashboard,
                name: 'dashboard',
                builder: (context, state) => ClientRetailDashboardView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.users,
                name: 'users',
                builder: (context, state) =>
                    UsersView(viewModel: dependencies.usersViewModel),
                routes: [
                  GoRoute(
                    path: ':id',
                    name: AppRoutes.userDetail,
                    builder: (context, state) => UserDetailView(
                      userId: state.pathParameters['id'] ?? '',
                      viewModel: dependencies.usersViewModel,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.accounts,
                name: 'accounts',
                builder: (context, state) =>
                    AccountsView(viewModel: dependencies.accountsViewModel),
                routes: [
                  GoRoute(
                    path: ':id',
                    name: AppRoutes.accountDetail,
                    builder: (context, state) => AccountDetailView(
                      accountId: state.pathParameters['id'] ?? '',
                      viewModel: dependencies.accountsViewModel,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.admin,
                name: 'admin',
                builder: (context, state) => AdminManagementView(
                  client: dependencies.coreDjangoClient,
                  onDataMutated: () {
                    dependencies.accountsRepository.getAccounts(
                      forceRefresh: true,
                    );
                    dependencies.usersRepository.getUsers(
                      forceRefresh: true,
                    );
                  },
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.analyticsExplorer,
                name: 'analytics-explorer',
                builder: (context, state) => AnalyticsExplorerView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.aiChat,
                name: 'ai-chat',
                builder: (context, state) => AiChatView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.visualAnalytics,
                name: 'visual-analytics',
                builder: (context, state) => VisualAnalyticsView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.clientReports,
                name: 'client-reports',
                builder: (context, state) => ClientMediaDashboardView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.reportBuilder,
                name: 'report-builder',
                builder: (context, state) => ReportBuilderView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.dashboardCanvas,
                name: 'dashboard-canvas',
                builder: (context, state) => DashboardCanvasView(
                  authClient: dependencies.coreDjangoClient,
                  dashboardId: int.tryParse(
                    state.uri.queryParameters['id'] ?? '',
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.dashboardsList,
                name: 'dashboards-list',
                builder: (context, state) => DashboardsListView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.audit,
                name: 'audit',
                builder: (context, state) => AuditDashboardView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.serverMonitor,
                name: 'server-monitor',
                builder: (context, state) => ServerMonitorView(
                  fastapiClient: AnalyticsFastApiClient(
                    authClient: dependencies.coreDjangoClient,
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.inflationBuilder,
                name: 'inflation-builder',
                builder: (context, state) => InflationBuilderView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.statisticalLab,
                name: 'statistical-lab',
                builder: (context, state) => StatisticalLabView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.repositoryManager,
                name: 'repository-manager',
                builder: (context, state) => RepositoryManagerView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.apiSources,
                name: 'api-sources',
                builder: (context, state) => ApiSourcesView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.dataSync,
                name: 'data-sync',
                builder: (context, state) => DataSyncView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.notebooks,
                name: 'notebooks',
                builder: (context, state) => NotebookStudioView(
                  djangoClient: dependencies.coreDjangoClient,
                  analyticsClient: AnalyticsFastApiClient(
                    authClient: dependencies.coreDjangoClient,
                  ),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.forecast,
                name: 'forecast',
                builder: (context, state) => LstmForecastView(
                  authClient: dependencies.coreDjangoClient,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                name: 'settings',
                builder: (context, state) =>
                    SettingsView(viewModel: dependencies.settingsViewModel),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.accessProfiles,
                name: 'access-profiles',
                builder: (context, state) => AccessProfilesView(
                  authClient: dependencies.coreDjangoClient,
                  initialFilter: state.uri.queryParameters['filter'],
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.dashboardView,
                name: 'dashboard-view',
                builder: (context, state) => DashboardViewerView(
                  authClient: dependencies.coreDjangoClient,
                  dashboardId: int.tryParse(
                    state.uri.queryParameters['id'] ?? '',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Padding(
        padding: AppTokens.pagePaddingWide,
        child: EmptyStateView(
          icon: Icons.route_outlined,
          title: AppLocalizations.tr('Página não encontrada'),
          message: 'A rota "${state.uri.path}" não existe na aplicação.',
          actionLabel: 'Voltar para o Dashboard',
          onAction: () => context.go(AppRoutes.dashboard),
        ),
      ),
    ),
  );
}
