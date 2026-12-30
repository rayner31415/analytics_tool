import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/permissions/access_policy.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/perspective_ai_assistant.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../repository_manager/models/repository_node.dart';
import '../../repository_manager/widgets/repository_picker_dialog.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';
class _ReportTabState {
  _ReportTabState({
    required this.id,
    required this.title,
    required this.tableName,
    required this.rows,
    this.config,
  });

  final String id;
  String title;
  String tableName;
  Object rows;
  Map<String, Object?>? config;
  final PerspectiveController controller = PerspectiveController();
}

/// Page analogous to Visual IA where users can compose multiple renameable
/// Perspective tabs with AI assistance and save the set as a [Report].
class ReportBuilderView extends StatefulWidget {
  const ReportBuilderView({super.key, required this.authClient});

  final CoreDjangoClient authClient;

  @override
  State<ReportBuilderView> createState() => _ReportBuilderViewState();
}

class _ReportBuilderViewState extends State<ReportBuilderView> {
  late final AnalyticsFastApiClient _apiClient;

  List<String> _tableNames = const [];
  Map<String, List<String>> _tableColumns = const {};
  List<Map<String, Object?>> _savedReports = const [];
  String? _selectedTable;
  int? _editingReportId;
  String _editingReportTitle = '';
  final List<_ReportTabState> _tabs = [];
  int _activeTabIndex = 0;
  int _tabCounter = 0;
  bool _loading = false;
  bool _showChat = false;
  double _chatWidth = 340;
  String? _error;

  _ReportTabState? get _activeTab =>
      _tabs.isNotEmpty && _activeTabIndex < _tabs.length
      ? _tabs[_activeTabIndex]
      : null;

  @override
  void initState() {
    super.initState();
    _apiClient = AnalyticsFastApiClient(authClient: widget.authClient);
    if (_apiClient.isAuthenticated) {
      _initData();
    }
  }

  Future<void> _initData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        _apiClient.getTables(),
        widget.authClient.getReports(),
      ]);
      if (!mounted) return;

      final tables = results[0]
          .map((t) => t['table'] as String? ?? '')
          .where((n) => n.isNotEmpty)
          .toList();
      final colsMap = <String, List<String>>{};
      for (final t in results[0]) {
        final name = t['table'] as String? ?? '';
        final rawCols = t['columns'];
        if (name.isNotEmpty && rawCols is List) {
          colsMap[name] = rawCols
              .map((c) => c is Map ? (c['name'] ?? '').toString() : c.toString())
              .where((c) => c.isNotEmpty)
              .toList();
        }
      }

      setState(() {
        _tableNames = tables;
        _tableColumns = colsMap;
        _selectedTable ??= tables.isNotEmpty ? tables.first : null;
        _savedReports = results[1];
      });

      if (_tabs.isEmpty && _selectedTable != null) {
        await _addTab(_selectedTable!);
      }
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = 'Erro ao inicializar construtor de relatórios: ${AppMessaging.extractMessage(e)}',
      );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<Object> _loadRowsForSource(
    String tableName, {
    String? fallbackJsonRows,
  }) async {
    if (tableName.startsWith('api_source:')) {
      final endpointId = int.tryParse(
        tableName.substring('api_source:'.length),
      );
      if (endpointId != null) {
        try {
          final res = await widget.authClient.fetchApiEndpoint(endpointId);
          final rawRows = (res['rows'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => e.cast<String, Object?>())
              .toList();
          if (rawRows.isNotEmpty) return rawRows;
        } catch (_) {
          // Fallback to WebSocket/saved snapshot below if available
        }
      }
      if (fallbackJsonRows != null && fallbackJsonRows.trim().isNotEmpty) {
        final decoded = jsonDecode(fallbackJsonRows);
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .map((e) => e.cast<String, Object?>())
              .toList();
        }
      }
      throw Exception(
        'Não foi possível carregar dados da Fonte de API ($tableName).',
      );
    }
    return _apiClient.executeQueryArrow(
      'SELECT * FROM $tableName LIMIT 100000',
    );
  }

  Future<void> _snapshotActiveTabConfig() async {
    final tab = _activeTab;
    if (tab == null) return;
    try {
      final liveCfg = await tab.controller.saveWorkspace();
      if (liveCfg.isNotEmpty) {
        tab.config = liveCfg;
      }
    } catch (_) {}
  }

  Future<void> _switchTab(int index) async {
    if (index == _activeTabIndex || index < 0 || index >= _tabs.length) return;
    await _snapshotActiveTabConfig();
    if (!mounted) return;
    setState(() => _activeTabIndex = index);
  }

  Future<void> _addTab(
    String tableName, {
    String? title,
    Map<String, Object?>? config,
    String? fallbackJsonRows,
  }) async {
    await _snapshotActiveTabConfig();
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final rows = await _loadRowsForSource(
        tableName,
        fallbackJsonRows: fallbackJsonRows,
      );
      if (!mounted) return;
      _tabCounter++;
      setState(() {
        _tabs.add(
          _ReportTabState(
            id: 'rtab-$_tabCounter',
            title: title ?? 'Aba $_tabCounter',
            tableName: tableName,
            rows: rows,
            config: config,
          ),
        );
        _activeTabIndex = _tabs.length - 1;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao adicionar aba: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _addSavedVisualFromRepository() async {
    if (!widget.authClient.isAuthenticated) return;
    final selected = await RepositoryPickerDialog.openItem(
      context,
      authClient: widget.authClient,
      title: AppLocalizations.tr('Adicionar Visualização ao Relatório'),
      allowedTypes: const {RepositoryNodeType.visualAi},
    );
    if (selected == null || !mounted) return;

    try {
      final visuals = await widget.authClient.getSavedAnalyses(
        kind: 'visual_ai',
      );
      if (!mounted) return;
      final match = visuals.cast<Map<String, Object?>?>().firstWhere(
        (v) => '${v?['id']}' == selected.resourceId,
        orElse: () => null,
      );
      if (match == null) {
        setState(
          () => _error = 'Visualização "${selected.name}" não encontrada.',
        );
        return;
      }
      final table = (match['table_name'] ?? '').toString();
      final title = (match['title'] ?? selected.name).toString();
      final cfg = (match['perspective_config'] as Map?)?.cast<String, Object?>();
      final snapshot = (match['sql_query'] ?? '').toString();
      if (table.isEmpty) return;
      await _addTab(
        table,
        title: title,
        config: cfg,
        fallbackJsonRows: snapshot,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Erro ao adicionar visualização: ${AppMessaging.extractMessage(e)}');
      }
    }
  }

  Future<void> _updateActiveTabTable(String tableName) async {
    final tab = _activeTab;
    if (tab == null) {
      await _addTab(tableName);
      return;
    }
    setState(() {
      _loading = true;
      _selectedTable = tableName;
    });
    try {
      final rows = await _apiClient.executeQueryArrow(
        'SELECT * FROM $tableName LIMIT 100000',
      );
      if (!mounted) return;
      setState(() {
        tab.tableName = tableName;
        tab.rows = rows;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao atualizar tabela da aba: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _closeTab(int index) {
    if (_tabs.length <= 1) return;
    setState(() {
      _tabs.removeAt(index);
      if (_activeTabIndex >= _tabs.length) {
        _activeTabIndex = _tabs.length - 1;
      } else if (_activeTabIndex > index) {
        _activeTabIndex--;
      }
    });
  }

  Future<void> _renameTab(int index) async {
    var draft = _tabs[index].title;
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.tr('Renomear aba')),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          decoration: InputDecoration(
            labelText: AppLocalizations.tr('Nome da aba'),
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => draft = v,
          onFieldSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(AppLocalizations.tr('Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(draft),
            child: Text(AppLocalizations.tr('Salvar')),
          ),
        ],
      ),
    );
    final trimmed = newName?.trim();
    if (trimmed != null && trimmed.isNotEmpty && mounted) {
      setState(() => _tabs[index].title = trimmed);
    }
  }

  Future<void> _openReportFromRepository() async {
    if (!widget.authClient.isAuthenticated) return;
    final selected = await RepositoryPickerDialog.openItem(
      context,
      authClient: widget.authClient,
      title: 'Abrir Relatório do Repositório',
      allowedTypes: const {RepositoryNodeType.report},
    );
    if (selected == null || !mounted) return;

    try {
      final reports = await widget.authClient.getReports();
      if (!mounted) return;
      setState(() => _savedReports = reports);
      final match = _savedReports.cast<Map<String, Object?>?>().firstWhere(
        (rep) => '${rep?['id']}' == selected.resourceId,
        orElse: () => null,
      );
      if (match != null) {
        await _loadReport(match);
      } else {
        setState(() => _error = 'Relatório "${selected.name}" não encontrado.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Erro ao abrir relatório: ${AppMessaging.extractMessage(e)}');
      }
    }
  }

  Future<void> _duplicateActiveReport() async {
    final repId = _editingReportId;
    if (repId == null) return;
    try {
      final copy = await widget.authClient.duplicateReport(repId);
      final updated = await widget.authClient.getReports();
      if (!mounted) return;
      setState(() => _savedReports = updated);
      await _loadReport(copy);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Relatório duplicado como "${copy['title']}".'),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Erro ao duplicar relatório: ${AppMessaging.extractMessage(e)}');
    }
  }

  Future<void> _saveReport() async {
    if (_tabs.isEmpty) return;
    final initialTitle = _editingReportTitle.isNotEmpty
        ? _editingReportTitle
        : 'Relatório ${DateTime.now().day}/${DateTime.now().month}';
    final selection = await RepositoryPickerDialog.saveAs(
      context,
      authClient: widget.authClient,
      title: _editingReportId != null
          ? 'Atualizar Relatório no Repositório'
          : 'Salvar Relatório no Repositório',
      nodeType: RepositoryNodeType.report,
      initialName: initialTitle,
    );
    if (selection == null) return;

    try {
      await _snapshotActiveTabConfig();
      final tabsPayload = <Map<String, Object?>>[];
      for (var i = 0; i < _tabs.length; i++) {
        final tab = _tabs[i];
        final cfg = tab.config ?? const <String, Object?>{};
        tabsPayload.add({
          'title': tab.title,
          'table_name': tab.tableName,
          'perspective_config': cfg,
          'order': i,
        });
      }

      final Map<String, Object?> saved;
      if (_editingReportId != null) {
        saved = await widget.authClient.updateReport(
          id: _editingReportId!,
          title: selection.name,
          tabs: tabsPayload,
        );
      } else {
        saved = await widget.authClient.createReport(
          title: selection.name,
          tabs: tabsPayload,
        );
      }
      final savedId = saved['id'] as int?;
      if (savedId != null) {
        await RepositoryPickerDialog.linkOrUpdateNode(
          authClient: widget.authClient,
          nodeType: RepositoryNodeType.report,
          resourceId: '$savedId',
          name: selection.name,
          parentId: selection.parentId,
          description: selection.description,
          metadata: {'tabs_count': tabsPayload.length},
        );
      }
      final updated = await widget.authClient.getReports();
      if (!mounted) return;
      setState(() {
        _editingReportId = savedId;
        _editingReportTitle = (saved['title'] as String?) ?? selection.name;
        _savedReports = updated;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Relatório "${selection.name}" salvo em ${selection.folderPath} (${tabsPayload.length} abas).',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Erro ao salvar relatório: ${AppMessaging.extractMessage(e)}');
      }
    }
  }

  Future<void> _loadReport(Map<String, Object?> report) async {
    final rawTabs = (report['tabs'] as List<dynamic>? ?? const [])
        .map((e) => (e as Map).cast<String, Object?>())
        .toList();
    if (rawTabs.isEmpty) return;

    setState(() {
      _editingReportId = report['id'] as int?;
      _editingReportTitle = (report['title'] as String?) ?? '';
      _tabs.clear();
      _activeTabIndex = 0;
      _loading = true;
    });

    for (final item in rawTabs) {
      final table = item['table_name'] as String?;
      final title = item['title'] as String?;
      final cfg = (item['perspective_config'] as Map?)?.cast<String, Object?>();
      if (table != null && table.isNotEmpty) {
        await _addTab(table, title: title, config: cfg);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeTab = _activeTab;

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
                      AppLocalizations.tr('Construtor de Relatórios'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      AppLocalizations.tr('Monte abas com Perspective + IA (duplo clique para renomear) e salve o conjunto.'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (_tableNames.isNotEmpty)
                DropdownMenu<String>(
                  menuHeight: 280,
                  width: 240,
                  initialSelection:
                      _tableNames.contains(activeTab?.tableName)
                          ? activeTab?.tableName
                          : _selectedTable,
                  enableFilter: true,
                  requestFocusOnTap: true,
                  label: Text(AppLocalizations.tr('Tabela')),
                  inputDecorationTheme: const InputDecorationTheme(
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  dropdownMenuEntries: [
                    for (final name in _tableNames)
                      DropdownMenuEntry<String>(value: name, label: name),
                  ],
                  onSelected: (v) {
                    if (v != null) _updateActiveTabTable(v);
                  },
                ),
              const SizedBox(width: AppTokens.space8),
              OutlinedButton.icon(
                onPressed: _apiClient.isAuthenticated
                    ? _openReportFromRepository
                    : null,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: Text(AppLocalizations.tr('Abrir do Repositório')),
              ),
              const SizedBox(width: AppTokens.space8),
              OutlinedButton.icon(
                onPressed: _apiClient.isAuthenticated && !_loading
                    ? _addSavedVisualFromRepository
                    : null,
                icon: const Icon(Icons.api_rounded, size: 18),
                label: Text(AppLocalizations.tr('Adicionar Visual')),
              ),
              const SizedBox(width: AppTokens.space8),
              OutlinedButton.icon(
                onPressed: _selectedTable == null || _loading
                    ? null
                    : () => _addTab(_selectedTable!),
                icon: const Icon(Icons.add_chart_rounded, size: 18),
                label: Text(AppLocalizations.tr('Nova Aba')),
              ),
              const SizedBox(width: AppTokens.space8),
              if (AccessPolicy.canEditDashboards(widget.authClient.currentRole) &&
                  _editingReportId != null) ...[
                OutlinedButton.icon(
                  onPressed: _duplicateActiveReport,
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  label: Text(AppLocalizations.tr('Duplicar')),
                ),
                const SizedBox(width: AppTokens.space8),
              ],
              if (AccessPolicy.canEditDashboards(widget.authClient.currentRole))
                FilledButton.icon(
                  onPressed: _tabs.isEmpty ? null : _saveReport,
                  icon: const Icon(Icons.save_rounded, size: 18),
                  label: Text(
                    _editingReportId != null
                        ? 'Atualizar Relatório'
                        : 'Salvar Relatório',
                  ),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: AppTokens.space8),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (_tabs.isNotEmpty) ...[
            const SizedBox(height: AppTokens.space8),
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _tabs.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppTokens.space8),
                itemBuilder: (context, index) {
                  final tab = _tabs[index];
                  final isActive = index == _activeTabIndex;
                  return Tooltip(
                    message: AppLocalizations.tr('Clique duas vezes para renomear'),
                    child: GestureDetector(
                      onDoubleTap: () => _renameTab(index),
                      child: InputChip(
                        avatar: tab.tableName.startsWith('api_source:')
                            ? const Icon(Icons.api_rounded, size: 15)
                            : null,
                        selected: isActive,
                        label: Text(tab.title),
                        onPressed: () => _switchTab(index),
                        onDeleted: _tabs.length > 1
                            ? () => _closeTab(index)
                            : null,
                        deleteIcon: const Icon(Icons.close_rounded, size: 16),
                        showCheckmark: false,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: AppTokens.space12),
          Expanded(
            child: Stack(
              children: [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: _loading || activeTab == null
                      ? const TableSkeleton()
                      : Row(
                          children: [
                            Expanded(
                              child: PerspectiveViewerWidget(
                                key: ValueKey(
                                  '${activeTab.id}-${activeTab.tableName}',
                                ),
                                controller: activeTab.controller,
                                data: activeTab.rows,
                                config: activeTab.config,
                                showFilterBar: true,
                                initialFilterBarExpanded: true,
                                columns: _tableColumns[activeTab.tableName],
                              ),
                            ),
                            if (_showChat)
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeColumn,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragUpdate: (details) {
                                    setState(() {
                                      _chatWidth =
                                          (_chatWidth - details.delta.dx).clamp(
                                            260.0,
                                            620.0,
                                          );
                                    });
                                  },
                                  child: Container(
                                    width: 8,
                                    color: theme
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    child: Center(
                                      child: Container(
                                        width: 3,
                                        height: 40,
                                        decoration: BoxDecoration(
                                          color:
                                              theme.colorScheme.outlineVariant,
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (activeTab.rows is Uint8List
                                ? (activeTab.rows as Uint8List).isNotEmpty
                                : (activeTab.rows as List).isNotEmpty)
                              Offstage(
                                offstage: !_showChat,
                                child: PerspectiveAiAssistant(
                                  width: _chatWidth,
                                  controller: activeTab.controller,
                                  apiClient: _apiClient,
                                  selectedTable: activeTab.tableName,
                                  onClose: () =>
                                      setState(() => _showChat = false),
                                  columns:
                                      activeTab.rows
                                              is List<Map<String, Object?>> &&
                                          (activeTab.rows as List).isNotEmpty
                                      ? (activeTab.rows
                                                as List<Map<String, Object?>>)
                                            .first
                                            .keys
                                            .toList()
                                      : const <String>[],
                                ),
                              ),
                          ],
                        ),
                ),
                if (!_showChat)
                  Positioned(
                    right: AppTokens.space16,
                    bottom: AppTokens.space16,
                    child: FloatingActionButton.small(
                      tooltip: 'Abrir chat IA',
                      onPressed: () => setState(() => _showChat = true),
                      child: const Icon(Icons.auto_awesome_rounded),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
