import 'package:flutter/material.dart';
import 'package:sliver_dashboard/sliver_dashboard.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/widgets/dashboard_icon_picker.dart';
import '../../repository_manager/models/repository_node.dart';
import '../../repository_manager/widgets/repository_picker_dialog.dart';
import '../view_models/dashboard_canvas_view_model.dart';
import '../widgets/dashboard_canvas_card.dart';
import '../widgets/reports_tree_sidebar.dart';

import '../../../core/l10n/app_localizations.dart';
/// Page with a left [ReportsTreeSidebar] of saved Reports & Tabs that can be
/// dragged onto a resizable [SliverDashboard] canvas on the right.
class DashboardCanvasView extends StatefulWidget {
  const DashboardCanvasView({
    super.key,
    required this.authClient,
    this.dashboardId,
  });

  final CoreDjangoClient authClient;
  final int? dashboardId;

  @override
  State<DashboardCanvasView> createState() => _DashboardCanvasViewState();
}

class _DashboardCanvasViewState extends State<DashboardCanvasView> {
  late final DashboardCanvasViewModel _viewModel;
  bool _isDraggingSidebarTab = false;

  @override
  void initState() {
    super.initState();
    _viewModel = DashboardCanvasViewModel(authClient: widget.authClient)
      ..init(dashboardId: widget.dashboardId);
  }

  @override
  void didUpdateWidget(covariant DashboardCanvasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dashboardId != oldWidget.dashboardId) {
      _viewModel.init(dashboardId: widget.dashboardId);
    }
  }

  Future<void> _openDashboardFromRepository() async {
    if (!widget.authClient.isAuthenticated) return;
    final selected = await RepositoryPickerDialog.openItem(
      context,
      authClient: widget.authClient,
      title: 'Abrir Dashboard do Repositório',
      allowedTypes: const {RepositoryNodeType.dashboard},
    );
    if (selected == null || !mounted) return;

    final id = int.tryParse(selected.resourceId);
    if (id != null) {
      await _viewModel.loadDashboard(id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Dashboard "${selected.name}" carregado.')),
        );
      }
    }
  }

  Future<void> _promptSaveDashboard() async {
    final initialTitle = _viewModel.dashboardTitle.isNotEmpty
        ? _viewModel.dashboardTitle
        : 'Dashboard ${DateTime.now().day}/${DateTime.now().month}';
    var iconName = 'dashboard';
    var category = 'geral';

    final selection = await RepositoryPickerDialog.saveAs(
      context,
      authClient: widget.authClient,
      title: _viewModel.editingDashboardId != null
          ? 'Atualizar Dashboard no Repositório'
          : 'Salvar Dashboard no Repositório',
      nodeType: RepositoryNodeType.dashboard,
      initialName: initialTitle,
      showDescriptionField: true,
      extraSaveFields: StatefulBuilder(
        builder: (ctx, setExtraState) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 180,
              child: AppDropdownMenu<String>(
                initialSelection: category,
                labelText: AppLocalizations.tr('Categoria'),
                entries: [
                  DropdownMenuEntry(
                    value: 'geral',
                    label: AppLocalizations.tr('Geral'),
                  ),
                  DropdownMenuEntry(
                    value: 'vendas',
                    label: AppLocalizations.tr('Vendas'),
                  ),
                  DropdownMenuEntry(
                    value: 'midia',
                    label: AppLocalizations.tr('Mídia'),
                  ),
                ],
                onSelected: (v) => setExtraState(() => category = v ?? 'geral'),
              ),
            ),
            const SizedBox(width: AppTokens.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    AppLocalizations.tr('Ícone'),
                    style: Theme.of(ctx).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 6),
                  DashboardIconPicker(
                    selectedIcon: iconName,
                    onSelected: (v) => setExtraState(() => iconName = v),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (selection == null) return;
    final ok = await _viewModel.saveDashboard(
      title: selection.name,
      description: selection.description,
      iconName: iconName,
      category: category,
    );
    if (ok) {
      final dashId = _viewModel.editingDashboardId;
      if (dashId != null) {
        try {
          await RepositoryPickerDialog.linkOrUpdateNode(
            authClient: widget.authClient,
            nodeType: RepositoryNodeType.dashboard,
            resourceId: '$dashId',
            name: selection.name,
            parentId: selection.parentId,
            description: selection.description,
            metadata: {'category': category, 'icon_name': iconName},
          );
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Dashboard "${selection.name}" salvo em ${selection.folderPath}!',
            ),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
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
                          AppLocalizations.tr('Dashboard Canvas (SliverDashboard)'),
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: AppTokens.space4),
                        Text(
                          AppLocalizations.tr('Arraste as abas dos relatórios à esquerda para montar e redimensionar cards no dashboard.'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: widget.authClient.isAuthenticated
                        ? _openDashboardFromRepository
                        : null,
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: Text(AppLocalizations.tr('Abrir do Repositório')),
                  ),
                  const SizedBox(width: AppTokens.space8),
                  FilterChip(
                    avatar: const Icon(Icons.edit_rounded, size: 16),
                    label: Text(AppLocalizations.tr('Modo Edição / Resize')),
                    selected: _viewModel.editMode,
                    onSelected: _viewModel.setEditMode,
                  ),
                  const SizedBox(width: AppTokens.space8),
                  OutlinedButton.icon(
                    onPressed: _viewModel.cards.isEmpty
                        ? null
                        : _viewModel.autoTile,
                    icon: const Icon(
                      Icons.auto_awesome_mosaic_rounded,
                      size: 18,
                    ),
                    label: const Text('Auto-tiling'),
                  ),
                  const SizedBox(width: AppTokens.space8),
                  FilledButton.icon(
                    onPressed: _viewModel.cards.isEmpty
                        ? null
                        : _promptSaveDashboard,
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: Text(AppLocalizations.tr('Salvar Dashboard')),
                  ),
                  const SizedBox(width: AppTokens.space8),
                  FilledButton.tonalIcon(
                    onPressed: _viewModel.addMultiTabCard,
                    icon: const Icon(Icons.tab_rounded, size: 18),
                    label: Text(AppLocalizations.tr('Adicionar Multi-Tab')),
                  ),
                  const SizedBox(width: AppTokens.space8),
                  FilledButton.tonalIcon(
                    onPressed: _viewModel.addKpiCard,
                    icon: const Icon(Icons.add_chart_rounded, size: 18),
                    label: Text(AppLocalizations.tr('Adicionar KPI')),
                  ),
                  const SizedBox(width: AppTokens.space8),
                  IconButton(
                    tooltip: AppLocalizations.tr('Atualizar relatórios'),
                    onPressed: _viewModel.loadingReports
                        ? null
                        : _viewModel.loadReports,
                    icon: const Icon(Icons.refresh_rounded),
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
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ReportsTreeSidebar(
                      reports: _viewModel.reports,
                      isLoading: _viewModel.loadingReports,
                      onTabDragStateChanged: (dragging) {
                        if (_isDraggingSidebarTab != dragging && mounted) {
                          setState(() => _isDraggingSidebarTab = dragging);
                        }
                      },
                    ),
                    const SizedBox(width: AppTokens.space12),
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                AppTokens.radiusMd,
                              ),
                              border: Border.all(
                                color: _isDraggingSidebarTab
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.outlineVariant,
                                width: _isDraggingSidebarTab ? 2 : 1,
                              ),
                            ),
                            child: _viewModel.cards.isEmpty
                                ? Center(
                                    child: Text(
                                      AppLocalizations.tr(
                                        'Arraste uma aba da esquerda para cá.',
                                      ),
                                    ),
                                  )
                                : IgnorePointer(
                                    ignoring: _isDraggingSidebarTab,
                                    child: Dashboard<Object>(
                                      controller:
                                          _viewModel.dashboardController,
                                      dragStartGesture: DragStartGesture.tap,
                                      onItemsDeleted: _viewModel.onItemsDeleted,
                                      itemBuilder: (context, item) {
                                        final card = _viewModel.cards[item.id];
                                        if (card == null) {
                                          return const SizedBox.shrink();
                                        }
                                        return DashboardCanvasCard(
                                          key: ValueKey(item.id),
                                          card: card,
                                          viewModel: _viewModel,
                                          onRemove: () =>
                                              _viewModel.removeCard(item.id),
                                        );
                                      },
                                    ),
                                  ),
                          ),
                          if (_isDraggingSidebarTab || _viewModel.cards.isEmpty)
                            Positioned.fill(
                              child: DragTarget<Map<String, Object?>>(
                                onAcceptWithDetails: (details) {
                                  setState(() => _isDraggingSidebarTab = false);
                                  _viewModel.addDroppedTab(details.data);
                                },
                                builder: (context, candidateData, _) {
                                  final active = candidateData.isNotEmpty;
                                  if (!_isDraggingSidebarTab && !active) {
                                    return const SizedBox.shrink();
                                  }
                                  return AnimatedContainer(
                                    duration: const Duration(milliseconds: 120),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? theme.colorScheme.primary
                                              .withValues(alpha: 0.14)
                                          : theme.colorScheme.primary
                                              .withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(
                                        AppTokens.radiusMd,
                                      ),
                                      border: Border.all(
                                        color: theme.colorScheme.primary,
                                        width: active ? 2.5 : 1.5,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: theme
                                            .colorScheme.surfaceContainerHigh
                                            .withValues(alpha: 0.92),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.add_box_rounded,
                                            size: 20,
                                            color: theme.colorScheme.primary,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            active
                                                ? 'Solte para adicionar o card ao dashboard'
                                                : 'Arraste até aqui e solte para adicionar ao grid',
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
