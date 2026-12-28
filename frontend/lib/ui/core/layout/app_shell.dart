import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../data/services/analytics_fastapi_client.dart';
import '../../../data/services/core_django_client.dart';
import '../widgets/global_search_dialog.dart';
import '../widgets/quick_insights_panel.dart';

import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../features/accounts/view_models/accounts_view_model.dart';
import '../../features/dashboard/view_models/dashboard_view_model.dart';
import '../../features/users/view_models/users_view_model.dart';
import '../l10n/app_localizations.dart';
import '../l10n/locale_controller.dart';
import '../permissions/access_policy.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/theme_controller.dart';
import 'app_navigation_item.dart';
import 'app_sidebar.dart';
import 'app_top_bar.dart';

enum _RightUtilityTab { insights, health, tasks }

/// Gmail-inspired adaptive shell with tonal backdrop, floating white sheet,
/// collapsible left drawer/rail, optional right utility rail, and mobile bar.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.navigationShell,
    required this.accountsRepository,
    required this.authRepository,
    required this.themeController,
    required this.localeController,
    required this.dashboardViewModel,
    required this.usersViewModel,
    required this.accountsViewModel,
    this.coreDjangoClient,
  });

  final StatefulNavigationShell navigationShell;
  final AccountsRepository accountsRepository;
  final AuthRepository authRepository;
  final CoreDjangoClient? coreDjangoClient;
  final ThemeController themeController;
  final LocaleController localeController;
  final DashboardViewModel dashboardViewModel;
  final UsersViewModel usersViewModel;
  final AccountsViewModel accountsViewModel;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  bool _sidebarCollapsed = false;
  bool _hasAutoCollapsedMedium = false;
  _RightUtilityTab? _activeUtilityTab;

  @override
  void initState() {
    super.initState();
    widget.accountsRepository.getAccounts();
    if (widget.usersViewModel.totalCount == 0 &&
        !widget.usersViewModel.isLoading) {
      widget.usersViewModel.load();
    }
    _syncBackgroundFromServer();
    _syncEffectiveAccessFromServer();
  }

  Future<void> _syncEffectiveAccessFromServer() async {
    final client = widget.coreDjangoClient;
    if (client == null || !client.isAuthenticated) return;
    try {
      final data = await client.getMyEffectiveAccess();
      if (!mounted) return;
      AccessPolicy.applyEffectiveAccess(data);
    } catch (_) {}
  }

  List<OrderedNavEntry> _visibleNavigationItems() {
    final role = widget.coreDjangoClient?.currentRole ?? '';
    return buildOrderedNavigationItems()
        .where((e) => AccessPolicy.canAccessPath(e.item.path, role))
        .toList();
  }

  Future<void> _syncBackgroundFromServer() async {
    final client = widget.coreDjangoClient;
    if (client == null || !client.isAuthenticated) return;
    try {
      final data = await client.getMyBackground();
      if (!mounted) return;
      final customUrl = (data['custom_data_url'] ?? '').toString().trim();
      final assetPath = (data['asset_path'] ?? '').toString().trim();
      if (customUrl.isNotEmpty && customUrl.contains(',')) {
        final header = customUrl.split(',').first;
        final b64 = customUrl.split(',').last;
        final mime = header.replaceFirst('data:', '').split(';').first;
        await widget.themeController.setCustomBackground(
          base64Decode(b64),
          mimeType: mime.isNotEmpty ? mime : 'image/jpeg',
        );
      } else if (assetPath.isNotEmpty &&
          assetPath != widget.themeController.backgroundImagePath) {
        await widget.themeController.setBackgroundImage(assetPath);
      }
    } catch (_) {}
  }

  void _onSelectBranch(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  void _handleGlobalSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final client = widget.coreDjangoClient ?? CoreDjangoClient();
    showDialog<void>(
      context: context,
      builder: (_) => GlobalSearchDialog(
        initialQuery: trimmed,
        coreDjangoClient: client,
        fastapiClient: AnalyticsFastApiClient(authClient: client),
      ),
    );
  }

  Future<void> _openComposeQuickActions() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.bolt_rounded),
            const SizedBox(width: AppTokens.space8),
            Text(context.t('Ações rápidas')),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.storage_rounded, size: 18),
                ),
                title: Text(context.t('Data Lake')),
                subtitle: Text(
                  context.t('Explorar tabelas, CSVs e consultas SQL'),
                ),
                onTap: () {
                  Navigator.of(dialogContext).pop();
                  context.go('/analytics-explorer');
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.collections_bookmark_rounded, size: 18),
                ),
                title: Text(context.t('Criar relatório')),
                subtitle: Text(context.t('Montar relatório com abas e IA')),
                onTap: () {
                  Navigator.of(dialogContext).pop();
                  context.go(AppRoutes.reportBuilder);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.grid_view_rounded, size: 18),
                ),
                title: Text(context.t('Criar dashboard')),
                subtitle: Text(
                  context.t('Abrir Canvas para montar dashboard'),
                ),
                onTap: () {
                  Navigator.of(dialogContext).pop();
                  context.go(AppRoutes.dashboardCanvas);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.t('Fechar')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;
    final role = widget.coreDjangoClient?.currentRole ?? '';

    return ValueListenableBuilder<int>(
      valueListenable: AccessPolicy.accessRevision,
      builder: (context, _, _) {
        if (AccessPolicy.needsProfileAssignment(role)) {
          return Scaffold(
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Card(
                  margin: const EdgeInsets.all(24),
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: 48,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Nenhum perfil designado',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Sua conta ainda não possui um perfil de acesso atribuído. '
                          'Solicite a um administrador para liberar os módulos necessários.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: _syncEffectiveAccessFromServer,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Verificar novamente'),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton.icon(
                              onPressed: () {
                                AccessPolicy.clearEffectiveAccess();
                                widget.authRepository.signOut();
                                context.go(AppRoutes.login);
                              },
                              icon: const Icon(Icons.logout_rounded, size: 18),
                              label: const Text('Sair'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isCompact = width < AppTokens.compactMaxWidth;
        final isMedium =
            width >= AppTokens.compactMaxWidth &&
            width < AppTokens.mediumMaxWidth;
        final showRightUtilityRail = width >= AppTokens.wideUtilityMinWidth;

        if (isMedium && !_hasAutoCollapsedMedium) {
          _hasAutoCollapsedMedium = true;
          _sidebarCollapsed = true;
        } else if (!isMedium &&
            width >= AppTokens.mediumMaxWidth &&
            _hasAutoCollapsedMedium) {
          _hasAutoCollapsedMedium = false;
          _sidebarCollapsed = false;
        }

        if (isCompact) {
          return Stack(
            children: [
              Positioned.fill(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
                  child: widget.themeController.customBackgroundBytes != null
                      ? Image.memory(
                          widget.themeController.customBackgroundBytes!,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        )
                      : Image.asset(
                          widget.themeController.backgroundImagePath,
                          fit: BoxFit.cover,
                        ),
                ),
              ),
              Scaffold(
                key: _scaffoldKey,
                backgroundColor: theme.colorScheme.surface.withValues(
                  alpha: 0.8,
                ),
                drawer: Drawer(
                  backgroundColor: semantic.shellBackdrop,
                  child: SafeArea(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([
                        widget.accountsRepository,
                        widget.usersViewModel,
                        AccessPolicy.accessRevision,
                      ]),
                      builder: (context, _) => AppSidebar(
                        selectedIndex: widget.navigationShell.currentIndex,
                        collapsed: false,
                        orderedItems: _visibleNavigationItems(),
                        accounts: widget.accountsRepository.accounts,
                        activeAccountId:
                            widget.accountsRepository.activeAccount?.id,
                        badgeCounts: {
                          1: widget.usersViewModel.totalCount,
                          2: widget.accountsRepository.accounts.length,
                        },
                        onSelectIndex: (index) {
                          Navigator.of(context).pop();
                          _onSelectBranch(index);
                        },
                        onSelectAccount: (accountId) {
                          widget.accountsRepository.selectActiveAccount(
                            accountId,
                          );
                          Navigator.of(context).pop();
                          _onSelectBranch(0);
                        },
                        onOpenAccounts: () {
                          Navigator.of(context).pop();
                          _onSelectBranch(2);
                        },
                        onComposePressed: () {
                          Navigator.of(context).pop();
                          _openComposeQuickActions();
                        },
                      ),
                    ),
                  ),
                ),
                body: SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppTopBar(
                        isCompact: true,
                        accountsRepository: widget.accountsRepository,
                        authRepository: widget.authRepository,
                        themeController: widget.themeController,
                        localeController: widget.localeController,
                        onMenuPressed: () =>
                            _scaffoldKey.currentState?.openDrawer(),
                        onOpenSettings: () => context.go(AppRoutes.settings),
                        onSearchSubmitted: _handleGlobalSearch,
                      ),
                      Expanded(child: widget.navigationShell),
                    ],
                  ),
                ),
                floatingActionButton: FloatingActionButton(
                  tooltip: context.t('Nova ação'),
                  backgroundColor: semantic.composeContainer,
                  foregroundColor: semantic.composeForeground,
                  onPressed: _openComposeQuickActions,
                  child: const Icon(Icons.add_chart_rounded),
                ),
                bottomNavigationBar: NavigationBar(
                  selectedIndex: widget.navigationShell.currentIndex,
                  onDestinationSelected: _onSelectBranch,
                  destinations: [
                    for (final item in appNavigationItems)
                      NavigationDestination(
                        icon: Icon(item.icon),
                        selectedIcon: Icon(item.selectedIcon),
                        label: context.t(item.label),
                      ),
                  ],
                ),
              ),
            ],
          );
        }

        // Gmail Desktop / Tablet Workspace layout
        return Stack(
          children: [
            Positioned.fill(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 2.0, sigmaY: 2.0),
                child: widget.themeController.customBackgroundBytes != null
                    ? Image.memory(
                        widget.themeController.customBackgroundBytes!,
                        fit: BoxFit.fill,
                        gaplessPlayback: true,
                      )
                    : Image.asset(
                        widget.themeController.backgroundImagePath,
                        fit: BoxFit.fill,
                      ),
              ),
            ),
            Scaffold(
              backgroundColor: semantic.shellBackdrop.withValues(alpha: 0.45),
              body: Column(
                children: [
                  AppTopBar(
                    accountsRepository: widget.accountsRepository,
                    authRepository: widget.authRepository,
                    themeController: widget.themeController,
                    localeController: widget.localeController,
                    coreDjangoClient: widget.coreDjangoClient,
                    onMenuPressed: () {
                      setState(() => _sidebarCollapsed = !_sidebarCollapsed);
                    },
                    onOpenSettings: () => context.go(AppRoutes.settings),
                    onSearchSubmitted: _handleGlobalSearch,
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListenableBuilder(
                          listenable: Listenable.merge([
                            widget.accountsRepository,
                            widget.usersViewModel,
                            AccessPolicy.accessRevision,
                          ]),
                          builder: (context, _) => AppSidebar(
                            selectedIndex: widget.navigationShell.currentIndex,
                            collapsed: _sidebarCollapsed,
                            orderedItems: _visibleNavigationItems(),
                            accounts: widget.accountsRepository.accounts,
                            activeAccountId:
                                widget.accountsRepository.activeAccount?.id,
                            badgeCounts: {
                              1: widget.usersViewModel.totalCount,
                              2: widget.accountsRepository.accounts.length,
                            },
                            onSelectIndex: _onSelectBranch,
                            onSelectAccount: (accountId) {
                              widget.accountsRepository.selectActiveAccount(
                                accountId,
                              );
                            },
                            onOpenAccounts: () => _onSelectBranch(2),
                            onComposePressed: _openComposeQuickActions,
                          ),
                        ),
                        Expanded(
                          child: Container(
                            margin: EdgeInsets.only(
                              bottom: AppTokens.space12,
                              right: showRightUtilityRail
                                  ? 0
                                  : AppTokens.space12,
                            ),
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface.withValues(
                                alpha: 0.65,
                              ),
                              borderRadius: BorderRadius.circular(
                                AppTokens.radiusXl,
                              ),
                            ),
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: double
                                      .infinity, //AppTokens.maxContentWidth,
                                ),
                                child: widget.navigationShell,
                              ),
                            ),
                          ),
                        ),
                        if (showRightUtilityRail && _activeUtilityTab != null)
                          _RightSideCompanionPanel(
                            tab: _activeUtilityTab!,
                            accountsRepository: widget.accountsRepository,
                            authRepository: widget.authRepository,
                            coreDjangoClient: widget.coreDjangoClient,
                            usersViewModel: widget.usersViewModel,
                            onClose: () =>
                                setState(() => _activeUtilityTab = null),
                            onNavigate: _onSelectBranch,
                          ),
                        if (showRightUtilityRail)
                          _RightUtilityRail(
                            activeTab: _activeUtilityTab,
                            coreDjangoClient: widget.coreDjangoClient,
                            onSelectTab: (tab) {
                              setState(() {
                                _activeUtilityTab = _activeUtilityTab == tab
                                    ? null
                                    : tab;
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
      },
    );
  }
}

class _RightUtilityRail extends StatelessWidget {
  const _RightUtilityRail({
    required this.activeTab,
    required this.onSelectTab,
    this.coreDjangoClient,
  });

  final _RightUtilityTab? activeTab;
  final ValueChanged<_RightUtilityTab> onSelectTab;
  final CoreDjangoClient? coreDjangoClient;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;
    final theme = Theme.of(context);
    final isAdmin = coreDjangoClient?.isAdmin == true;

    Widget buildIcon(_RightUtilityTab tab, IconData icon, String tooltip) {
      final selected = activeTab == tab;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTokens.space4),
        child: IconButton(
          tooltip: tooltip,
          style: IconButton.styleFrom(
            backgroundColor: selected ? semantic.activeNavPill : null,
            foregroundColor: selected
                ? theme.colorScheme.onPrimaryContainer
                : theme.colorScheme.onSurfaceVariant,
          ),
          onPressed: () => onSelectTab(tab),
          icon: Icon(icon, size: 20),
        ),
      );
    }

    return SizedBox(
      width: AppTokens.rightUtilityWidth,
      child: Column(
        children: [
          const SizedBox(height: AppTokens.space8),
          buildIcon(
            _RightUtilityTab.insights,
            Icons.lightbulb_outline_rounded,
            'Insights rápidos',
          ),
          buildIcon(
            _RightUtilityTab.health,
            Icons.monitor_heart_outlined,
            'Saúde da plataforma',
          ),
          buildIcon(
            _RightUtilityTab.tasks,
            Icons.task_alt_rounded,
            'Pendências de acesso',
          ),
          if (isAdmin) ...[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Divider(height: 1),
            ),
            _AdminRailAlerts(coreDjangoClient: coreDjangoClient!),
          ],
        ],
      ),
    );
  }
}

/// Admin-only live alert icons with count badges rendered directly inside the
/// right utility rail (pending users, malicious actions, and system errors).
class _AdminRailAlerts extends StatefulWidget {
  const _AdminRailAlerts({required this.coreDjangoClient});

  final CoreDjangoClient coreDjangoClient;

  @override
  State<_AdminRailAlerts> createState() => _AdminRailAlertsState();
}

class _AdminRailAlertsState extends State<_AdminRailAlerts> {
  int _pendingUsers = 0;
  int _noProfileUsers = 0;
  int _maliciousCount = 0;
  int _errorsCount = 0;

  @override
  void initState() {
    super.initState();
    AccessPolicy.accessRevision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    AccessPolicy.accessRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!widget.coreDjangoClient.isAuthenticated ||
        !widget.coreDjangoClient.isAdmin) {
      return;
    }
    try {
      final results = await Future.wait([
        widget.coreDjangoClient.getAuditSummary(),
        widget.coreDjangoClient.getUsersWithoutProfile(),
      ]);
      final summary = results[0];
      final noProfileResp = results[1];
      if (!mounted) return;
      setState(() {
        _pendingUsers = (summary['pending_users'] as num?)?.toInt() ?? 0;
        _noProfileUsers = (noProfileResp['count'] as num?)?.toInt() ?? 0;
        _maliciousCount = (summary['malicious_attempts'] as num?)?.toInt() ?? 0;
        _errorsCount = (summary['total_errors'] as num?)?.toInt() ??
            (((summary['sql_errors'] as num?)?.toInt() ?? 0) +
                ((summary['visual_errors'] as num?)?.toInt() ?? 0) +
                ((summary['notebook_errors'] as num?)?.toInt() ?? 0));
      });
    } catch (_) {}
  }

  Widget _badgeIcon({
    required IconData icon,
    required Color color,
    required int count,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.space4),
      child: IconButton(
        tooltip: '$tooltip ($count)',
        onPressed: onPressed,
        icon: Badge(
          isLabelVisible: count > 0,
          backgroundColor: color,
          textColor: Colors.white,
          offset: const Offset(6, -6),
          label: Text(
            count > 99 ? '99+' : '$count',
            style: const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          child: Icon(
            icon,
            size: 20,
            color: count > 0 ? color : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _badgeIcon(
          icon: Icons.person_outline_rounded,
          color: Colors.amber.shade700,
          count: _pendingUsers,
          tooltip: AppLocalizations.tr('Usuários pendentes'),
          onPressed: () {
            _load();
            context.go(AppRoutes.admin);
          },
        ),
        _badgeIcon(
          icon: Icons.shield_outlined,
          color: Colors.deepPurpleAccent,
          count: _noProfileUsers,
          tooltip: AppLocalizations.tr('Usuários sem perfil'),
          onPressed: () {
            _load();
            context.go('${AppRoutes.accessProfiles}?filter=no_profile');
          },
        ),
        _badgeIcon(
          icon: Icons.gpp_maybe_outlined,
          color: cs.error,
          count: _maliciousCount,
          tooltip: AppLocalizations.tr('Ações maliciosas'),
          onPressed: () {
            _load();
            context.go(AppRoutes.audit);
          },
        ),
        _badgeIcon(
          icon: Icons.error_outline_rounded,
          color: Colors.deepOrange,
          count: _errorsCount,
          tooltip: AppLocalizations.tr('Erros registrados'),
          onPressed: () {
            _load();
            context.go(AppRoutes.audit);
          },
        ),
      ],
    );
  }
}

class _RightSideCompanionPanel extends StatelessWidget {
  const _RightSideCompanionPanel({
    required this.tab,
    required this.accountsRepository,
    required this.authRepository,
    this.coreDjangoClient,
    required this.usersViewModel,
    required this.onClose,
    required this.onNavigate,
  });

  final _RightUtilityTab tab;
  final AccountsRepository accountsRepository;
  final AuthRepository authRepository;
  final CoreDjangoClient? coreDjangoClient;
  final UsersViewModel usersViewModel;
  final VoidCallback onClose;
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;

    final title = switch (tab) {
      _RightUtilityTab.insights => 'Insights Rápidos',
      _RightUtilityTab.health => 'Saúde da Coleta',
      _RightUtilityTab.tasks => 'Pendências',
    };

    return Container(
      width: AppTokens.rightPanelWidth,
      margin: const EdgeInsets.only(
        left: AppTokens.space12,
        bottom: AppTokens.space12,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusXl),
        border: Border.all(color: semantic.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.space16,
              AppTokens.space12,
              AppTokens.space8,
              AppTokens.space12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                IconButton(
                  tooltip: AppLocalizations.tr('Fechar painel'),
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppTokens.space16),
              children: [
                if (tab == _RightUtilityTab.insights) ...[
                  if (coreDjangoClient?.isAdmin == true) ...[
                    _AdminAlertsShortcuts(
                      coreDjangoClient: coreDjangoClient,
                    ),
                    const SizedBox(height: AppTokens.space12),
                  ],
                  QuickInsightsPanel(
                    fastapiClient: AnalyticsFastApiClient(
                      authClient: coreDjangoClient ?? CoreDjangoClient(),
                    ),
                  ),
                  const SizedBox(height: AppTokens.space16),
                  Text(AppLocalizations.tr('Workspace em foco'), style: theme.textTheme.labelMedium),
                  const SizedBox(height: AppTokens.space8),
                  ListenableBuilder(
                    listenable: accountsRepository,
                    builder: (context, _) {
                      final active = accountsRepository.activeAccount;
                      if (active == null) return const SizedBox.shrink();
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppTokens.space12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                active.name,
                                style: theme.textTheme.labelLarge,
                              ),
                              const SizedBox(height: AppTokens.space4),
                              Text(
                                'Plano ${active.plan.label} • ${active.activeSeats} assentos',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: AppTokens.space16),
                  FilledButton.tonal(
                    onPressed: () => onNavigate(0),
                    child: Text(AppLocalizations.tr('Ver Dashboard Completo')),
                  ),
                ] else if (tab == _RightUtilityTab.health) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.check_circle_outline_rounded),
                    title: Text(AppLocalizations.tr('Ingestão SDK Web')),
                    subtitle: Text(AppLocalizations.tr('Operacional • latência média 49ms')),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.check_circle_outline_rounded),
                    title: Text(AppLocalizations.tr('Pipeline de Eventos')),
                    subtitle: Text(AppLocalizations.tr('99.98% de disponibilidade')),
                  ),
                ] else ...[
                  ListenableBuilder(
                    listenable: usersViewModel,
                    builder: (context, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${usersViewModel.invitedCount} convite(s) pendente(s)',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppTokens.space8),
                        Text(
                          '${usersViewModel.suspendedCount} conta(s) de usuário suspensa(s).',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: AppTokens.space16),
                        OutlinedButton(
                          onPressed: () => onNavigate(1),
                          child: Text(AppLocalizations.tr('Revisar usuários')),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminAlertsShortcuts extends StatefulWidget {
  const _AdminAlertsShortcuts({this.coreDjangoClient});

  final CoreDjangoClient? coreDjangoClient;

  @override
  State<_AdminAlertsShortcuts> createState() => _AdminAlertsShortcutsState();
}

class _AdminAlertsShortcutsState extends State<_AdminAlertsShortcuts> {
  int _pendingUsers = 0;
  int _maliciousCount = 0;
  int _errorsCount = 0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final client = widget.coreDjangoClient;
    if (client == null || !client.isAuthenticated) return;
    try {
      final summary = await client.getAuditSummary();
      if (!mounted) return;
      final pending = (summary['pending_users'] as num?)?.toInt() ?? 0;
      final malicious = (summary['malicious_attempts'] as num?)?.toInt() ?? 0;
      final errors = (summary['total_errors'] as num?)?.toInt() ??
          (((summary['sql_errors'] as num?)?.toInt() ?? 0) +
              ((summary['visual_errors'] as num?)?.toInt() ?? 0) +
              ((summary['notebook_errors'] as num?)?.toInt() ?? 0));
      setState(() {
        _pendingUsers = pending;
        _maliciousCount = malicious;
        _errorsCount = errors;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (!_loaded) {
      return const SizedBox.shrink();
    }

    Widget tile({
      required IconData icon,
      required Color color,
      required String label,
      required int count,
      required String route,
    }) {
      return InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        onTap: () => context.go(route),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(AppTokens.radiusSm),
            border: Border.all(color: color.withValues(alpha: 0.30)),
          ),
          child: Row(
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              AppLocalizations.tr('Atalhos & Alertas'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: AppLocalizations.tr('Atualizar'),
              icon: const Icon(Icons.refresh_rounded, size: 15),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              onPressed: _load,
            ),
          ],
        ),
        const SizedBox(height: 6),
        tile(
          icon: Icons.person_outline_rounded,
          color: _pendingUsers > 0 ? Colors.amber.shade700 : cs.primary,
          label: AppLocalizations.tr('Usuários pendentes'),
          count: _pendingUsers,
          route: AppRoutes.admin,
        ),
        const SizedBox(height: 6),
        tile(
          icon: Icons.gpp_maybe_outlined,
          color: _maliciousCount > 0 ? cs.error : cs.outline,
          label: AppLocalizations.tr('Ações maliciosas'),
          count: _maliciousCount,
          route: AppRoutes.audit,
        ),
        const SizedBox(height: 6),
        tile(
          icon: Icons.error_outline_rounded,
          color: _errorsCount > 0 ? Colors.deepOrange : cs.outline,
          label: AppLocalizations.tr('Erros registrados'),
          count: _errorsCount,
          route: AppRoutes.audit,
        ),
      ],
    );
  }
}
