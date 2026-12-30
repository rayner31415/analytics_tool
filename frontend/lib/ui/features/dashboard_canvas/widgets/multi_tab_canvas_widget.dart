import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import '../../../core/widgets/skeleton_loader.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../core/widgets/dashboard_icon_picker.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../notebooks/models/notebook_models.dart';
import '../../notebooks/widgets/notebook_output_renderer.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';
class MultiTabItem {
  const MultiTabItem({
    required this.id,
    required this.title,
    this.iconName = 'dashboard',
    this.tableName = '',
    this.perspectiveConfig,
  });

  final String id;
  final String title;
  final String iconName;
  final String tableName;
  final Map<String, Object?>? perspectiveConfig;

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'icon_name': iconName,
        'table_name': tableName,
        if (perspectiveConfig != null) 'perspective_config': perspectiveConfig,
      };

  factory MultiTabItem.fromJson(Map<String, Object?> json) => MultiTabItem(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? 'Aba').toString(),
        iconName: (json['icon_name'] ?? 'dashboard').toString(),
        tableName: (json['table_name'] ?? '').toString(),
        perspectiveConfig:
            (json['perspective_config'] as Map?)?.cast<String, Object?>(),
      );
}

/// Modular Multi-Tab widget for DashboardCanvas & DashboardViewerView.
/// Body is transparent; in edit mode, users can add/rename/pick icon for tabs
/// and drag report tabs from the sidebar directly into each tab body.
class MultiTabCanvasWidget extends StatefulWidget {
  const MultiTabCanvasWidget({
    super.key,
    required this.config,
    required this.apiClient,
    required this.isEditing,
    required this.onConfigChanged,
    this.isDraggingSidebarTab = false,
    this.onDropConsumed,
  });

  final Map<String, Object?> config;
  final AnalyticsFastApiClient apiClient;
  final bool isEditing;
  final ValueChanged<Map<String, Object?>> onConfigChanged;
  final bool isDraggingSidebarTab;
  final VoidCallback? onDropConsumed;

  @override
  State<MultiTabCanvasWidget> createState() => _MultiTabCanvasWidgetState();
}

class _MultiTabCanvasWidgetState extends State<MultiTabCanvasWidget>
    with TickerProviderStateMixin {
  late List<MultiTabItem> _tabs;
  TabController? _tabController;
  final Map<String, Object> _tabData = {};
  final Map<String, String> _tabErrors = {};
  final Set<String> _loadingTabs = {};

  bool _isNotebookTab(MultiTabItem tab) {
    final t = tab.perspectiveConfig?['type']?.toString();
    return t == 'notebook_markdown' || t == 'notebook_output';
  }

  @override
  void initState() {
    super.initState();
    _tabs = _parseTabs(widget.config);
    _rebuildController();
    _loadAllTabs();
  }

  @override
  void didUpdateWidget(covariant MultiTabCanvasWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config != widget.config) {
      final next = _parseTabs(widget.config);
      if (next.length != _tabs.length) {
        _tabs = next;
        _rebuildController();
      } else {
        _tabs = next;
      }
      _loadAllTabs();
    }
  }

  List<MultiTabItem> _parseTabs(Map<String, Object?> cfg) {
    final raw = (cfg['tabs'] as List?) ?? const [];
    if (raw.isEmpty) {
      return const [MultiTabItem(id: 'tab-1', title: 'Aba 1')];
    }
    return raw
        .map((e) => MultiTabItem.fromJson((e as Map).cast<String, Object?>()))
        .toList();
  }

  void _rebuildController() {
    final prevIndex = _tabController?.index ?? 0;
    _tabController?.dispose();
    _tabController = TabController(
      length: _tabs.length,
      vsync: this,
      initialIndex: prevIndex.clamp(0, _tabs.length - 1),
    );
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  void _emit() {
    widget.onConfigChanged({
      'type': 'multi_tab',
      'tabs': _tabs.map((t) => t.toJson()).toList(),
    });
  }

  Future<void> _loadAllTabs() async {
    for (final tab in _tabs) {
      if (_isNotebookTab(tab)) continue;
      if (tab.tableName.isNotEmpty &&
          !_tabData.containsKey(tab.id) &&
          !_tabErrors.containsKey(tab.id) &&
          !_loadingTabs.contains(tab.id)) {
        _loadTab(tab);
      }
    }
  }

  Future<void> _loadTab(MultiTabItem tab) async {
    if (_isNotebookTab(tab)) return;
    setState(() {
      _loadingTabs.add(tab.id);
      _tabErrors.remove(tab.id);
    });
    try {
      final bytes = await widget.apiClient.executeQueryArrow(
        'SELECT * FROM ${tab.tableName} LIMIT 100000',
      );
      if (!mounted) return;
      setState(() {
        _tabData[tab.id] = bytes;
        _loadingTabs.remove(tab.id);
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _tabErrors[tab.id] = 'Erro ao carregar dados: ${AppMessaging.extractMessage(e)}';
          _loadingTabs.remove(tab.id);
        });
      }
    }
  }

  void _addTab() {
    final nextId = 'tab-${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _tabs = [
        ..._tabs,
        MultiTabItem(id: nextId, title: 'Aba ${_tabs.length + 1}'),
      ];
      _rebuildController();
      _tabController?.index = _tabs.length - 1;
    });
    _emit();
  }

  void _removeTab(int index) {
    if (_tabs.length <= 1) return;
    final removed = _tabs[index];
    setState(() {
      _tabs = List.of(_tabs)..removeAt(index);
      _tabData.remove(removed.id);
      _tabErrors.remove(removed.id);
      _rebuildController();
    });
    _emit();
  }

  Future<void> _editTab(int index) async {
    final current = _tabs[index];
    var title = current.title;
    var iconName = current.iconName;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(AppLocalizations.tr('Editar Aba')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: title,
                  decoration: InputDecoration(labelText: AppLocalizations.tr('Nome da aba')),
                  onChanged: (v) => title = v,
                ),
                const SizedBox(height: 12),
                Text(AppLocalizations.tr('Ícone'), style: Theme.of(ctx).textTheme.labelMedium),
                const SizedBox(height: 8),
                DashboardIconPicker(
                  selectedIcon: iconName,
                  onSelected: (v) => setDialogState(() => iconName = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(AppLocalizations.tr('Cancelar')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(AppLocalizations.tr('Salvar')),
            ),
          ],
        ),
      ),
    );

    if (ok == true && title.trim().isNotEmpty) {
      setState(() {
        _tabs[index] = MultiTabItem(
          id: current.id,
          title: title.trim(),
          iconName: iconName,
          tableName: current.tableName,
          perspectiveConfig: current.perspectiveConfig,
        );
      });
      _emit();
    }
  }

  void _onDropIntoTab(int index, Map<String, Object?> dropped) {
    final tableName = (dropped['table_name'] ?? '').toString();
    if (tableName.isEmpty) return;
    final current = _tabs[index];
    final updated = MultiTabItem(
      id: current.id,
      title: current.title,
      iconName: current.iconName,
      tableName: tableName,
      perspectiveConfig:
          (dropped['perspective_config'] as Map?)?.cast<String, Object?>(),
    );
    setState(() {
      _tabs[index] = updated;
      _tabData.remove(current.id);
      _tabErrors.remove(current.id);
    });
    _emit();
    _loadTab(updated);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = _tabController;
    if (controller == null) return const SizedBox.shrink();

    return Container(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TabBar(
                  controller: controller,
                  isScrollable: true,
                  tabs: [
                    for (var i = 0; i < _tabs.length; i++)
                      Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(dashboardIconFor(_tabs[i].iconName), size: 16),
                            const SizedBox(width: 6),
                            Text(_tabs[i].title),
                            if (widget.isEditing) ...[
                              const SizedBox(width: 4),
                              InkWell(
                                onTap: () => _editTab(i),
                                child: const Icon(Icons.edit_rounded, size: 14),
                              ),
                              if (_tabs.length > 1) ...[
                                const SizedBox(width: 4),
                                InkWell(
                                  onTap: () => _removeTab(i),
                                  child: const Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.isEditing)
                IconButton(
                  tooltip: AppLocalizations.tr('Adicionar aba'),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  onPressed: _addTab,
                ),
            ],
          ),
          Expanded(
            child: Container(
              color: Colors.transparent,
              child: TabBarView(
                controller: controller,
                children: [
                  for (var i = 0; i < _tabs.length; i++)
                    _buildTabBody(i, _tabs[i], theme),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody(int index, MultiTabItem tab, ThemeData theme) {
    final cfg = tab.perspectiveConfig;
    final cfgType = cfg?['type']?.toString();
    final err = _tabErrors[tab.id];

    Widget content;
    if (cfgType == 'notebook_markdown') {
      content = SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: SelectionArea(
          child: GptMarkdown(
            (cfg?['markdown'] ?? '').toString(),
            useDollarSignsForLatex: true,
          ),
        ),
      );
    } else if (cfgType == 'notebook_output') {
      final rawOutputs = cfg?['outputs'];
      final outputs = rawOutputs is List
          ? rawOutputs
              .whereType<Map>()
              .map(
                (o) => NotebookCellOutput.fromJson(
                  Map<String, dynamic>.from(o),
                ),
              )
              .toList()
          : const <NotebookCellOutput>[];
      content = outputs.isEmpty
          ? Center(
              child: Text(
                'Célula sem saída registrada.',
                style: theme.textTheme.bodySmall,
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: NotebookOutputRenderer(outputs: outputs),
            );
    } else if (_loadingTabs.contains(tab.id)) {
      content = const TableSkeleton(rows: 5, columns: 4);
    } else if (tab.tableName.isEmpty) {
      content = Center(
        child: Text(
          widget.isEditing
              ? 'Arraste um elemento do relatório para esta aba.'
              : 'Aba vazia.',
          style: theme.textTheme.bodySmall,
        ),
      );
    } else if (err != null) {
      content = Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            err,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
      );
    } else if (_tabData[tab.id] == null) {
      content = const TableSkeleton(rows: 5, columns: 4);
    } else {
      content = IgnorePointer(
        ignoring: widget.isDraggingSidebarTab,
        child: PerspectiveViewerWidget(
          key: ValueKey('multitab-${tab.id}-${tab.tableName}'),
          data: _tabData[tab.id]!,
          config: tab.perspectiveConfig,
        ),
      );
    }

    if (!widget.isEditing && !widget.isDraggingSidebarTab) return content;

    return DragTarget<Map<String, Object?>>(
      onAcceptWithDetails: (details) {
        widget.onDropConsumed?.call();
        _onDropIntoTab(index, details.data);
      },
      builder: (context, candidate, rejected) {
        final active = candidate.isNotEmpty;
        return Container(
          decoration: BoxDecoration(
            color: active
                ? theme.colorScheme.primary.withValues(alpha: 0.14)
                : widget.isDraggingSidebarTab
                    ? theme.colorScheme.primary.withValues(alpha: 0.04)
                    : Colors.transparent,
            border: active
                ? Border.all(color: theme.colorScheme.primary, width: 2.5)
                : widget.isDraggingSidebarTab
                    ? Border.all(
                        color: theme.colorScheme.primary.withValues(alpha: 0.45),
                        width: 1.2,
                      )
                    : null,
          ),
          child: content,
        );
      },
    );
  }
}

