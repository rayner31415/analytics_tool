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
                  child: Image.asset(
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
                      ]),
                      builder: (context, _) => AppSidebar(
                        selectedIndex: widget.navigationShell.currentIndex,
                        collapsed: false,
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
                child: Image.asset(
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
                          ]),
                          builder: (context, _) => AppSidebar(
                            selectedIndex: widget.navigationShell.currentIndex,
                            collapsed: _sidebarCollapsed,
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
  }
}

class _RightUtilityRail extends StatelessWidget {
  const _RightUtilityRail({required this.activeTab, required this.onSelectTab});

  final _RightUtilityTab? activeTab;
  final ValueChanged<_RightUtilityTab> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;
    final theme = Theme.of(context);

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
        ],
      ),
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
