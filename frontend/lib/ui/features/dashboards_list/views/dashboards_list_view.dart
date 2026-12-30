import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/permissions/access_policy.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../view_models/dashboards_list_view_model.dart';
import '../widgets/dashboard_list_item_widgets.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';
/// Page listing user-created Dashboards with Card/List toggle, search,
/// category filter, animated loading, and backend-paginated infinite scroll.
class DashboardsListView extends StatefulWidget {
  const DashboardsListView({
    super.key,
    required this.authClient,
  });

  final CoreDjangoClient authClient;

  @override
  State<DashboardsListView> createState() => _DashboardsListViewState();
}

class _DashboardsListViewState extends State<DashboardsListView> {
  late final DashboardsListViewModel _viewModel;
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  List<({String value, String label})> get _categories => [
    (value: 'todos', label: AppLocalizations.tr('Todos')),
    (value: 'geral', label: AppLocalizations.tr('Geral')),
    (value: 'vendas', label: AppLocalizations.tr('Vendas')),
    (value: 'midia', label: AppLocalizations.tr('Mídia')),
  ];

  @override
  void initState() {
    super.initState();
    _viewModel = DashboardsListViewModel(authClient: widget.authClient)
      ..refresh();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 160) {
      _viewModel.loadMore();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    _viewModel.dispose();
    super.dispose();
  }

  void _openDashboard(int id) {
    context.go('${AppRoutes.dashboardView}?id=$id');
  }

  void _editDashboard(int id) {
    context.go('${AppRoutes.dashboardCanvas}?id=$id');
  }

  Future<void> _duplicateDashboard(int id) async {
    try {
      final copy = await widget.authClient.duplicateDashboard(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Dashboard duplicado como "${copy['title']}".'),
        ),
      );
      await _viewModel.refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao duplicar dashboard: ${AppMessaging.extractMessage(e)}')),
        );
      }
    }
  }

  Future<void> _openShareDialog(Map<String, Object?> dashboard) async {
    final dashboardId = dashboard['id'] as int;
    final usersResp = await widget.authClient.getUsers();
    if (!mounted) return;

    int? selectedUserId;
    var canEdit = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Compartilhar "${dashboard['title']}"'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppDropdownMenu<int>(
                  initialSelection: selectedUserId,
                  labelText: AppLocalizations.tr('Usuário'),
                  entries: [
                    for (final u in usersResp.items)
                      DropdownMenuEntry(
                        value: u['id'] as int,
                        label: '${u['email']} (${u['role']})',
                      ),
                  ],
                  onSelected: (v) => setDialogState(() => selectedUserId = v),
                ),
                const SizedBox(height: AppTokens.space12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(AppLocalizations.tr('Permitir edição')),
                  subtitle: Text(
                    AppLocalizations.tr('Aplicado apenas se o perfil do usuário permitir.'),
                  ),
                  value: canEdit,
                  onChanged: (v) => setDialogState(() => canEdit = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(AppLocalizations.tr('Cancelar')),
            ),
            FilledButton(
              onPressed: selectedUserId == null
                  ? null
                  : () async {
                      Navigator.of(ctx).pop();
                      try {
                        await widget.authClient.shareDashboard(
                          dashboardId: dashboardId,
                          userId: selectedUserId!,
                          canEdit: canEdit,
                        );
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(AppLocalizations.tr('Dashboard compartilhado!')),
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Erro ao compartilhar: ${AppMessaging.extractMessage(e)}'),
                            ),
                          );
                        }
                      }
                    },
              child: Text(AppLocalizations.tr('Compartilhar')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        return Padding(
          padding: AppTokens.pagePaddingWide,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppLocalizations.tr('Meus Dashboards'),
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: AppTokens.space4),
                        Text(
                          AppLocalizations.tr('Dashboards salvos no Canvas com paginação e infinite scroll.'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.grid_view_rounded, size: 18),
                        label: Text(AppLocalizations.tr('Cards')),
                      ),
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.view_list_rounded, size: 18),
                        label: Text(AppLocalizations.tr('Lista')),
                      ),
                    ],
                    selected: {_viewModel.isGridView},
                    onSelectionChanged: (_) => _viewModel.toggleViewMode(),
                  ),
                  const SizedBox(width: AppTokens.space8),
                  IconButton(
                    tooltip: AppLocalizations.tr('Atualizar'),
                    onPressed: _viewModel.isLoading ? null : _viewModel.refresh,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.space12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        hintText: AppLocalizations.tr('Buscar dashboard por nome ou descrição...'),
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _viewModel.search.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _searchController.clear();
                                  _viewModel.setSearch('');
                                },
                              )
                            : null,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: _viewModel.setSearch,
                    ),
                  ),
                  const SizedBox(width: AppTokens.space12),
                  Wrap(
                    spacing: AppTokens.space8,
                    children: [
                      FilterChip(
                        avatar: Icon(
                          _viewModel.onlyFavorites
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          size: 17,
                          color: _viewModel.onlyFavorites
                              ? const Color(0xFFF59E0B)
                              : null,
                        ),
                        label: Text(AppLocalizations.tr('Favoritos')),
                        selected: _viewModel.onlyFavorites,
                        onSelected: (_) => _viewModel.toggleOnlyFavorites(),
                      ),
                      for (final cat in _categories)
                        ChoiceChip(
                          label: Text(cat.label),
                          selected: _viewModel.category == cat.value,
                          onSelected: (_) => _viewModel.setCategory(cat.value),
                        ),
                    ],
                  ),
                ],
              ),
              if (_viewModel.error != null) ...[
                const SizedBox(height: AppTokens.space8),
                Text(
                  _viewModel.error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              const SizedBox(height: AppTokens.space12),
              Expanded(
                child: _viewModel.isLoading
                    ? const TableSkeleton()
                    : _viewModel.items.isEmpty
                        ? Center(
                            child: Text(AppLocalizations.tr('Nenhum dashboard encontrado.')),
                          )
                        : _viewModel.isGridView
                            ? GridView.builder(
                                controller: _scrollController,
                                gridDelegate:
                                    const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 310,
                                  mainAxisSpacing: AppTokens.space16,
                                  crossAxisSpacing: AppTokens.space16,
                                  childAspectRatio: 1.1,
                                ),
                                itemCount: _viewModel.items.length +
                                    (_viewModel.isLoadingMore ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index >= _viewModel.items.length) {
                                    return const Card(
                                      child: KpiSkeleton(),
                                    );
                                  }
                                  final item = _viewModel.items[index];
                                  final id = item['id'] as int;
                                  final canEdit = AccessPolicy.canEditDashboards(
                                    widget.authClient.currentRole,
                                  );
                                  return DashboardGridCard(
                                    dashboard: item,
                                    index: index,
                                    onOpen: () => _openDashboard(id),
                                    onToggleFavorite: () =>
                                        _viewModel.toggleFavorite(id),
                                    onShare: (item['is_owner'] == true ||
                                            widget.authClient.isAdmin)
                                        ? () => _openShareDialog(item)
                                        : null,
                                    onEdit: canEdit
                                        ? () => _editDashboard(id)
                                        : null,
                                    onDuplicate: canEdit
                                        ? () => _duplicateDashboard(id)
                                        : null,
                                    onDelete: canEdit
                                        ? () => _viewModel.deleteDashboard(id)
                                        : null,
                                  );
                                },
                              )
                            : ListView.separated(
                                controller: _scrollController,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                  horizontal: 2,
                                ),
                                itemCount: _viewModel.items.length +
                                    (_viewModel.isLoadingMore ? 1 : 0),
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: AppTokens.space8),
                                itemBuilder: (context, index) {
                                    if (index >= _viewModel.items.length) {
                                      return const SizedBox(
                                        height: 64,
                                        child: ListSkeleton(
                                          itemCount: 1,
                                          leadingCircle: false,
                                          dense: true,
                                        ),
                                      );
                                    }
                                    final item = _viewModel.items[index];
                                    final id = item['id'] as int;
                                    final canEdit =
                                        AccessPolicy.canEditDashboards(
                                      widget.authClient.currentRole,
                                    );
                                    return DashboardListRow(
                                      dashboard: item,
                                      index: index,
                                      onOpen: () => _openDashboard(id),
                                      onToggleFavorite: () =>
                                          _viewModel.toggleFavorite(id),
                                      onShare: (item['is_owner'] == true ||
                                              widget.authClient.isAdmin)
                                          ? () => _openShareDialog(item)
                                          : null,
                                      onEdit: canEdit
                                          ? () => _editDashboard(id)
                                          : null,
                                      onDuplicate: canEdit
                                          ? () => _duplicateDashboard(id)
                                          : null,
                                      onDelete: canEdit
                                          ? () => _viewModel.deleteDashboard(id)
                                          : null,
                                    );
                                  },
                                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

