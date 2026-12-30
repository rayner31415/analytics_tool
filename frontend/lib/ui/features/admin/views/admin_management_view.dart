import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_data_table.dart';
import '../../../core/widgets/dynamic_form/dynamic_form.dart';
import '../../../core/widgets/dynamic_form/dynamic_form_field.dart';
import '../widgets/admin_access_matrix_tab.dart';
import '../widgets/admin_client_media_tab.dart';
import '../widgets/admin_media_channels_tab.dart';
import '../widgets/admin_user_clients_tab.dart';
import '../widgets/admin_stepper_dialogs.dart';
import '../widgets/admin_summary_bar.dart';
import '../../../core/messaging/app_messaging.dart';

/// Account administration & RBAC view integrated with `core_django` REST + JWT.
///
/// - Multi-Agency ↔ Multi-Client (N:N) management via [DynamicStepperForm].
/// - Non-admin users only see Clients and Users linked to their own Agency.
/// - Admin can assign Clients ↔ Agencies, Users → Agencies, and Reports /
///   Dashboards per User via stepper dialogs or the dedicated Access Matrix tab.
class AdminManagementView extends StatefulWidget {
  const AdminManagementView({
    super.key,
    this.client,
    this.onDataMutated,
  });

  final CoreDjangoClient? client;
  final VoidCallback? onDataMutated;

  @override
  State<AdminManagementView> createState() => _AdminManagementViewState();
}

class _AdminManagementViewState extends State<AdminManagementView>
    with TickerProviderStateMixin {
  late final CoreDjangoClient _client;
  late TabController _tabController;

  bool _loading = false;
  String? _error;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  int _clientsPage = 1;
  int _agenciesPage = 1;
  int _countriesPage = 1;
  int _usersPage = 1;

  PaginatedResponse _clients = const PaginatedResponse(
    items: [],
    count: 0,
    hasNext: false,
    hasPrevious: false,
  );
  PaginatedResponse _agencies = const PaginatedResponse(
    items: [],
    count: 0,
    hasNext: false,
    hasPrevious: false,
  );
  PaginatedResponse _countries = const PaginatedResponse(
    items: [],
    count: 0,
    hasNext: false,
    hasPrevious: false,
  );
  PaginatedResponse _users = const PaginatedResponse(
    items: [],
    count: 0,
    hasNext: false,
    hasPrevious: false,
  );
  List<Map<String, Object?>> _reports = const [];
  List<Map<String, Object?>> _dashboards = const [];
  List<String> _availableTables = const [];

  int get _tabCount => _client.isAdmin ? 8 : 6;

  @override
  void initState() {
    super.initState();
    _client = widget.client ?? CoreDjangoClient();
    _tabController = TabController(length: _tabCount, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && mounted) setState(() {});
    });
    if (_client.isAuthenticated) {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _rebuildTabControllerIfNeeded() {
    if (_tabController.length == _tabCount) return;
    final prev = _tabController.index.clamp(0, _tabCount - 1);
    _tabController.dispose();
    _tabController = TabController(
      length: _tabCount,
      initialIndex: prev,
      vsync: this,
    );
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && mounted) setState(() {});
    });
  }

  Future<void> _loadAll() async {
    if (!_client.isAuthenticated) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final futures = <Future<Object>>[
        _client.getClients(page: _clientsPage, search: _searchQuery),
        _client.getAgencies(page: _agenciesPage, search: _searchQuery),
        _client.getCountries(page: _countriesPage, search: _searchQuery),
        _client.getUsers(page: _usersPage, search: _searchQuery),
        if (_client.isAdmin) _client.getReports(),
        if (_client.isAdmin) _client.getDashboards(page: 1),
        if (_client.isAdmin)
          AnalyticsFastApiClient(authClient: _client)
              .getTables()
              .catchError((_) => <Map<String, Object?>>[]),
      ];
      final results = await Future.wait(futures);
      if (!mounted) return;
      _rebuildTabControllerIfNeeded();
      setState(() {
        _clients = results[0] as PaginatedResponse;
        _agencies = results[1] as PaginatedResponse;
        _countries = results[2] as PaginatedResponse;
        _users = results[3] as PaginatedResponse;
        if (_client.isAdmin && results.length >= 7) {
          _reports = results[4] as List<Map<String, Object?>>;
          _dashboards = (results[5] as PaginatedResponse).items;
          _availableTables = (results[6] as List<Map<String, Object?>>)
              .map((t) => (t['table'] ?? '').toString())
              .where((t) => t.isNotEmpty)
              .toList();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao carregar dados: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openLoginDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(AppLocalizations.tr('Conectar ao Backend Django (JWT)')),
        content: SizedBox(
          width: 380,
          child: DynamicForm(
            fields: [
              DynamicFieldSchema(
                name: 'email',
                label: AppLocalizations.tr('E-mail'),
                type: DynamicFieldType.email,
                required: true,
                prefixIcon: Icons.email_outlined,
              ),
              DynamicFieldSchema(
                name: 'password',
                label: AppLocalizations.tr('Senha'),
                type: DynamicFieldType.password,
                required: true,
                prefixIcon: Icons.lock_outline,
              ),
            ],
            submitLabel: 'Entrar',
            onSubmit: (values) async {
              Navigator.of(dialogContext).pop();
              setState(() {
                _loading = true;
                _error = null;
              });
              try {
                await _client.login(
                  email: values['email'] as String,
                  password: values['password'] as String,
                );
                await _loadAll();
              } catch (e) {
                if (mounted) {
                  setState(() {
                    _loading = false;
                    _error = 'Falha na autenticação JWT: ${AppMessaging.extractMessage(e)}';
                  });
                }
              }
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(AppLocalizations.tr('Cancelar')),
          ),
        ],
      ),
    );
  }

  Future<void> _openEntityDialog(
    int tabIndex, {
    Map<String, Object?>? existing,
  }) async {
    if (!_client.isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.tr('Apenas usuários Admin podem cadastrar ou editar.'),
          ),
        ),
      );
      return;
    }

    var saved = false;
    switch (tabIndex) {
      case 0:
        saved = await showClientStepperDialog(
          context,
          client: _client,
          agencies: _agencies.items,
          availableTables: _availableTables,
          existing: existing,
        );
      case 1:
        saved = await showAgencyStepperDialog(
          context,
          client: _client,
          countries: _countries.items,
          clients: _clients.items,
          users: _users.items,
          availableTables: _availableTables,
          existing: existing,
        );
      case 2:
        saved = await showCountryFormDialog(
          context,
          client: _client,
          existing: existing,
        );
      case 3:
        saved = await showUserStepperDialog(
          context,
          client: _client,
          countries: _countries.items,
          agencies: _agencies.items,
          reports: _reports,
          dashboards: _dashboards,
          availableTables: _availableTables,
          existing: existing,
        );
    }

    if (saved && mounted) {
      widget.onDataMutated?.call();
      await _loadAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Alterações salvas com sucesso!')),
        );
      }
    }
  }

  String _createButtonLabel() {
    return switch (_tabController.index) {
      0 => 'Novo Cliente',
      1 => 'Nova Agência',
      2 => 'Novo País',
      3 => 'Novo Usuário',
      _ => 'Novo Registro',
    };
  }

  Widget _buildStatusPill(bool active) {
    final color = active ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        active ? 'Ativo' : 'Inativo',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildClientsTab() {
    final scheme = Theme.of(context).colorScheme;
    return AppDataTable<Map<String, Object?>>(
      items: _clients.items,
      columns: [
        AppTableColumn(
          label: 'Cliente',
          width: 210,
          cellBuilder: (_, c) => Text(
            '${c['name'] ?? ''}',
            style: const TextStyle(fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        AppTableColumn(
          label: 'Código',
          width: 120,
          cellBuilder: (_, c) => Text('${c['code'] ?? ''}'),
        ),
        AppTableColumn(
          label: 'Agências Vinculadas',
          width: 300,
          cellBuilder: (_, c) {
            final names = (c['agency_names'] as List?) ?? const [];
            if (names.isEmpty) {
              return Text(
                'Sem agência',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              );
            }
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final name in names) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$name',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                ],
              ),
            );
          },
        ),
        AppTableColumn(
          label: 'Países',
          width: 160,
          cellBuilder: (_, c) => Text(
            '${c['country_name'] ?? '—'}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        AppTableColumn(
          label: 'Status',
          width: 100,
          cellBuilder: (_, c) => _buildStatusPill(c['is_active'] == true),
        ),
      ],
      currentPage: _clientsPage,
      totalCount: _clients.count,
      hasNext: _clients.hasNext,
      hasPrevious: _clients.hasPrevious,
      onRowTap: _client.isAdmin
          ? (c) => _openEntityDialog(0, existing: c)
          : null,
      onPageChanged: (p) {
        _clientsPage = p;
        _loadAll();
      },
      emptyText: AppLocalizations.tr('Nenhum cliente encontrado.'),
    );
  }

  Widget _buildAgenciesTab() {
    final scheme = Theme.of(context).colorScheme;
    return AppDataTable<Map<String, Object?>>(
      items: _agencies.items,
      columns: [
        AppTableColumn(
          label: 'Agência',
          width: 220,
          cellBuilder: (_, a) => Text(
            '${a['name'] ?? ''}',
            style: const TextStyle(fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        AppTableColumn(
          label: 'Código',
          width: 120,
          cellBuilder: (_, a) => Text('${a['code'] ?? ''}'),
        ),
        AppTableColumn(
          label: 'País',
          width: 160,
          cellBuilder: (_, a) => Text('${a['country_name'] ?? '—'}'),
        ),
        AppTableColumn(
          label: 'Clientes',
          width: 140,
          cellBuilder: (_, a) => Chip(
            avatar: const Icon(Icons.business_center_rounded, size: 14),
            label: Text('${a['clients_count'] ?? 0} clientes'),
            visualDensity: VisualDensity.compact,
          ),
        ),
        AppTableColumn(
          label: 'Usuários',
          width: 140,
          cellBuilder: (_, a) => Chip(
            avatar: Icon(Icons.group_rounded, size: 14, color: scheme.primary),
            label: Text('${a['users_count'] ?? 0} usuários'),
            visualDensity: VisualDensity.compact,
          ),
        ),
        AppTableColumn(
          label: 'Status',
          width: 100,
          cellBuilder: (_, a) => _buildStatusPill(a['is_active'] == true),
        ),
      ],
      currentPage: _agenciesPage,
      totalCount: _agencies.count,
      hasNext: _agencies.hasNext,
      hasPrevious: _agencies.hasPrevious,
      onRowTap: _client.isAdmin
          ? (a) => _openEntityDialog(1, existing: a)
          : null,
      onPageChanged: (p) {
        _agenciesPage = p;
        _loadAll();
      },
      emptyText: AppLocalizations.tr('Nenhuma agência encontrada.'),
    );
  }

  Widget _buildCountriesTab() {
    return AppDataTable<Map<String, Object?>>(
      items: _countries.items,
      columns: [
        AppTableColumn(
          label: 'País',
          width: 260,
          cellBuilder: (_, c) => Text(
            '${c['name'] ?? ''}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        AppTableColumn(
          label: 'Código',
          width: 140,
          cellBuilder: (_, c) => Text('${c['code'] ?? ''}'),
        ),
        AppTableColumn(
          label: 'Status',
          width: 120,
          cellBuilder: (_, c) => _buildStatusPill(c['is_active'] == true),
        ),
      ],
      currentPage: _countriesPage,
      totalCount: _countries.count,
      hasNext: _countries.hasNext,
      hasPrevious: _countries.hasPrevious,
      onRowTap: _client.isAdmin
          ? (c) => _openEntityDialog(2, existing: c)
          : null,
      onPageChanged: (p) {
        _countriesPage = p;
        _loadAll();
      },
      emptyText: AppLocalizations.tr('Nenhum país encontrado.'),
    );
  }

  Widget _buildUsersTab() {
    final scheme = Theme.of(context).colorScheme;
    return AppDataTable<Map<String, Object?>>(
      items: _users.items,
      columns: [
        AppTableColumn(
          label: 'Usuário',
          width: 250,
          cellBuilder: (_, u) => Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${u['username'] ?? ''}',
                style: const TextStyle(fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '${u['email'] ?? ''}',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        AppTableColumn(
          label: 'Perfil',
          width: 140,
          cellBuilder: (_, u) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '${u['role'] ?? ''}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        AppTableColumn(
          label: 'Agência',
          width: 180,
          cellBuilder: (_, u) => Text(
            '${u['agency_name'] ?? '—'}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        AppTableColumn(
          label: 'Acessos Liberados',
          width: 210,
          cellBuilder: (_, u) => Row(
            children: [
              Chip(
                avatar: const Icon(Icons.collections_bookmark_rounded, size: 13),
                label: Text(
                  '${((u['shared_report_ids'] as List?) ?? const []).length} rel.',
                ),
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 6),
              Chip(
                avatar: const Icon(Icons.view_quilt_rounded, size: 13),
                label: Text(
                  '${((u['shared_dashboard_ids'] as List?) ?? const []).length} dash.',
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
        AppTableColumn(
          label: 'Status',
          width: 100,
          cellBuilder: (_, u) => _buildStatusPill(u['is_active'] == true),
        ),
        if (_client.isAdmin)
          AppTableColumn(
            label: 'Ações',
            width: 84,
            cellBuilder: (_, u) {
              final active = u['is_active'] == true;
              final userId = (u['id'] as num?)?.toInt();
              return IconButton(
                tooltip: active
                    ? AppLocalizations.tr('Desativar usuário')
                    : AppLocalizations.tr('Ativar usuário'),
                icon: Icon(
                  active
                      ? Icons.person_off_outlined
                      : Icons.person_add_alt_1_outlined,
                  size: 18,
                  color: active
                      ? Theme.of(context).colorScheme.error
                      : Colors.green,
                ),
                onPressed: userId == null
                    ? null
                    : () async {
                        try {
                          final res = await _client.toggleUserActive(userId);
                          if (!mounted) return;
                          final nowActive = res['is_active'] == true;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                nowActive
                                    ? 'Usuário ${res['email']} ativado.'
                                    : 'Usuário ${res['email']} desativado.',
                              ),
                            ),
                          );
                          await _loadAll();
                        } catch (e) {
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('$e'),
                              backgroundColor:
                                  Theme.of(context).colorScheme.error,
                            ),
                          );
                        }
                      },
              );
            },
          ),
      ],
      currentPage: _usersPage,
      totalCount: _users.count,
      hasNext: _users.hasNext,
      hasPrevious: _users.hasPrevious,
      onRowTap: _client.isAdmin
          ? (u) => _openEntityDialog(3, existing: u)
          : null,
      onPageChanged: (p) {
        _usersPage = p;
        _loadAll();
      },
      emptyText: AppLocalizations.tr('Nenhum usuário encontrado.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (!_client.isAuthenticated) {
      return Center(
        child: Card(
          margin: const EdgeInsets.all(24),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.admin_panel_settings_rounded,
                  size: 48,
                  color: scheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  AppLocalizations.tr('Administração & Controle de Acesso'),
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  'Conecte-se com sua conta para gerenciar clientes, agências, usuários e permissões.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: _openLoginDialog,
                  icon: const Icon(Icons.login_rounded),
                  label: Text(AppLocalizations.tr('Conectar')),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: AppTokens.pagePaddingWide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top header
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      scheme.primary.withValues(alpha: 0.25),
                      scheme.tertiary.withValues(alpha: 0.18),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.admin_panel_settings_rounded,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.tr('Administração & Governança'),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      _client.isAdmin
                          ? 'Gerencie clientes multi-agência, equipes e acessos a relatórios e dashboards.'
                          : 'Visualização restrita aos clientes e equipe da sua agência.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 240,
                height: 38,
                child: TextField(
                  controller: _searchController,
                  onSubmitted: (v) {
                    _searchQuery = v.trim();
                    _clientsPage = 1;
                    _agenciesPage = 1;
                    _countriesPage = 1;
                    _usersPage = 1;
                    _loadAll();
                  },
                  decoration: InputDecoration(
                    hintText: 'Buscar registro...',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              _searchQuery = '';
                              _loadAll();
                            },
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: AppLocalizations.tr('Atualizar'),
                onPressed: _loading ? null : _loadAll,
                icon: const Icon(Icons.refresh_rounded),
              ),
              if (_client.isAdmin && _tabController.index < 4) ...[
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: () => _openEntityDialog(_tabController.index),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(_createButtonLabel()),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),

          // Animated KPI summary bar
          AdminSummaryBar(
            activeTabIndex: _tabController.index,
            onSelectTab: (idx) => _tabController.animateTo(idx),
            items: [
              AdminSummaryItem(
                label: 'Clientes',
                count: _clients.count,
                icon: Icons.business_center_rounded,
                color: const Color(0xFF6366F1),
                tabIndex: 0,
              ),
              AdminSummaryItem(
                label: 'Agências',
                count: _agencies.count,
                icon: Icons.apartment_rounded,
                color: const Color(0xFF0EA5E9),
                tabIndex: 1,
              ),
              AdminSummaryItem(
                label: 'Países',
                count: _countries.count,
                icon: Icons.public_rounded,
                color: const Color(0xFF10B981),
                tabIndex: 2,
              ),
              AdminSummaryItem(
                label: 'Usuários',
                count: _users.count,
                icon: Icons.group_rounded,
                color: const Color(0xFFF59E0B),
                tabIndex: 3,
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (_error != null) ...[
            Text(_error!, style: TextStyle(color: scheme.error)),
            const SizedBox(height: 8),
          ],

          // Tab bar
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              dividerColor: Colors.transparent,
              tabs: [
                Tab(
                  icon: const Icon(Icons.business_center_outlined, size: 18),
                  text: context.t('Clientes'),
                ),
                Tab(
                  icon: const Icon(Icons.apartment_outlined, size: 18),
                  text: context.t('Agências'),
                ),
                Tab(
                  icon: const Icon(Icons.public_outlined, size: 18),
                  text: context.t('Países'),
                ),
                Tab(
                  icon: const Icon(Icons.group_outlined, size: 18),
                  text: context.t('Usuários'),
                ),
                Tab(
                  icon: const Icon(Icons.campaign_outlined, size: 18),
                  text: context.t('Meios de Mídia'),
                ),
                Tab(
                  icon: const Icon(Icons.link_rounded, size: 18),
                  text: context.t('Mídias por Cliente'),
                ),
                if (_client.isAdmin)
                  Tab(
                    icon: const Icon(Icons.assignment_ind_outlined, size: 18),
                    text: context.t('Clientes por Usuário'),
                  ),
                if (_client.isAdmin)
                  Tab(
                    icon: const Icon(Icons.key_rounded, size: 18),
                    text: context.t('Acessos & Vínculos'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          Expanded(
            child: _loading
                ? const TableSkeleton(rows: 7, columns: 5)
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildClientsTab(),
                      _buildAgenciesTab(),
                      _buildCountriesTab(),
                      _buildUsersTab(),
                      AdminMediaChannelsTab(
                        client: _client,
                        availableTables: _availableTables,
                        onUpdated: () => widget.onDataMutated?.call(),
                      ),
                      AdminClientMediaTab(
                        client: _client,
                        clients: _clients.items,
                        availableTables: _availableTables,
                        onUpdated: () => widget.onDataMutated?.call(),
                      ),
                      if (_client.isAdmin)
                        AdminUserClientsTab(
                          client: _client,
                          users: _users.items,
                          clients: _clients.items,
                          onUpdated: () {
                            widget.onDataMutated?.call();
                            _loadAll();
                          },
                        ),
                      if (_client.isAdmin)
                        AdminAccessMatrixTab(
                          client: _client,
                          users: _users.items,
                          agencies: _agencies.items,
                          clients: _clients.items,
                          reports: _reports,
                          dashboards: _dashboards,
                          availableTables: _availableTables,
                          onUpdated: () {
                            widget.onDataMutated?.call();
                            _loadAll();
                          },
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
