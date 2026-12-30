import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/perspective_ai_assistant.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../repository_manager/models/repository_node.dart';
import '../../repository_manager/widgets/repository_picker_dialog.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';

/// Dedicated visualization page that loads a DuckDB table directly into
/// [PerspectiveViewerWidget] alongside [PerspectiveAiAssistant] (no SQL input).
class VisualAnalyticsView extends StatefulWidget {
  const VisualAnalyticsView({super.key, required this.authClient});

  final CoreDjangoClient authClient;

  @override
  State<VisualAnalyticsView> createState() => _VisualAnalyticsViewState();
}

class _VisualAnalyticsViewState extends State<VisualAnalyticsView> {
  late final AnalyticsFastApiClient _apiClient;
  final PerspectiveController _perspectiveController = PerspectiveController();

  List<String> _tableNames = const [];
  List<Map<String, Object?>> _savedVisuals = const [];
  List<Map<String, Object?>> _savedQueries = const [];
  String? _selectedTable;
  String? _activeQuery;
  Map<String, Object?>? _activeConfig;
  Object _rows = const <Map<String, Object?>>[];
  bool _loading = false;
  bool _showChat = false;
  double _chatWidth = 340;
  String? _error;

  @override
  void initState() {
    super.initState();
    _apiClient = AnalyticsFastApiClient(authClient: widget.authClient);
    if (_apiClient.isAuthenticated) {
      _loadInitialTable();
      _loadSavedVisuals();
    }
  }

  Future<void> _loadSavedVisuals() async {
    try {
      final results = await Future.wait([
        widget.authClient.getSavedAnalyses(kind: 'visual_ai'),
        widget.authClient.getSavedAnalyses(kind: 'sql_query'),
      ]);
      if (!mounted) return;
      setState(() {
        _savedVisuals = results[0];
        _savedQueries = results[1];
      });
    } catch (_) {}
  }

  Future<void> _loadSavedQuery(Map<String, Object?> item) async {
    final sql = (item['sql_query'] as String?)?.trim() ?? '';
    _activeQuery = sql.isNotEmpty ? sql : null;
    if (sql.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _activeConfig = null;
    });
    try {
      final rows = await _apiClient.executeQuery(sql);
      if (!mounted) return;
      setState(() => _rows = rows);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao executar consulta salva: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _openFromRepository() async {
    if (!widget.authClient.isAuthenticated) return;
    final selected = await RepositoryPickerDialog.openItem(
      context,
      authClient: widget.authClient,
      title: 'Abrir do Repositório (Visual / Consulta)',
      allowedTypes: const {
        RepositoryNodeType.visualAi,
        RepositoryNodeType.sqlQuery,
      },
    );
    if (selected == null || !mounted) return;

    await _loadSavedVisuals();
    if (!mounted) return;

    if (selected.nodeType == RepositoryNodeType.visualAi) {
      final match = _savedVisuals.cast<Map<String, Object?>?>().firstWhere(
        (item) => '${item?['id']}' == selected.resourceId,
        orElse: () => null,
      );
      if (match != null) {
        await _loadSavedVisual(match);
      } else {
        setState(() => _error = 'Visual "${selected.name}" não encontrado.');
      }
    } else if (selected.nodeType == RepositoryNodeType.sqlQuery) {
      final match = _savedQueries.cast<Map<String, Object?>?>().firstWhere(
        (item) => '${item?['id']}' == selected.resourceId,
        orElse: () => null,
      );
      if (match != null) {
        await _loadSavedQuery(match);
      } else {
        setState(() => _error = 'Consulta "${selected.name}" não encontrada.');
      }
    }
  }

  Future<void> _saveCurrentVisual() async {
    if (!widget.authClient.isAuthenticated || _selectedTable == null) return;
    final selection = await RepositoryPickerDialog.saveAs(
      context,
      authClient: widget.authClient,
      title: AppLocalizations.tr('Salvar Visual no Repositório'),
      nodeType: RepositoryNodeType.visualAi,
      initialName: 'Visual $_selectedTable',
    );
    if (selection == null) return;

    try {
      final config = await _perspectiveController.saveConfig();
      final saved = await widget.authClient.createSavedAnalysis({
        'kind': 'visual_ai',
        'title': selection.name,
        'table_name': _selectedTable,
        'perspective_config': config,
      });
      final savedId = saved['id'];
      if (savedId != null) {
        await RepositoryPickerDialog.linkOrUpdateNode(
          authClient: widget.authClient,
          nodeType: RepositoryNodeType.visualAi,
          resourceId: '$savedId',
          name: selection.name,
          parentId: selection.parentId,
          description: selection.description,
          metadata: {'table_name': _selectedTable},
        );
      }
      await _loadSavedVisuals();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Visual "${selection.name}" salvo em ${selection.folderPath}.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Erro ao salvar visual: ${AppMessaging.extractMessage(e)}');
      }
    }
  }

  Future<void> _loadSavedVisual(Map<String, Object?> item) async {
    final table = item['table_name'] as String?;
    final config = (item['perspective_config'] as Map?)
        ?.cast<String, Object?>();
    setState(
      () => _activeConfig = config != null
          ? Map<String, Object?>.from(config)
          : null,
    );
    if (table != null && table.isNotEmpty && table != _selectedTable) {
      await _loadTableData(table);
    }
  }

  Future<void> _loadInitialTable() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final tables = await _apiClient.getTables();
      final names = tables
          .map((t) => t['table'] as String? ?? '')
          .where((n) => n.isNotEmpty)
          .toList();
      if (!mounted) return;

      final target = names.contains('base_praca_programa_preco')
          ? 'base_praca_programa_preco'
          : (names.isNotEmpty ? names.first : null);

      setState(() {
        _tableNames = names;
        _selectedTable = target;
      });

      if (target != null) {
        await _loadTableData(target);
      } else {
        setState(() => _loading = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Erro ao carregar tabelas: ${AppMessaging.extractMessage(e)}';
      });
    }
  }

  Future<void> _loadTableData(String tableName) async {
    setState(() {
      _loading = true;
      _error = null;
      _selectedTable = tableName;
      _activeQuery = null;
    });

    try {
      final arrowBytes = await _apiClient.executeQueryArrow(
        'SELECT * FROM $tableName LIMIT 20000',
      );
      if (!mounted) return;
      setState(() => _rows = arrowBytes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao carregar dados de $tableName: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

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
                      AppLocalizations.tr('Análise Visual (Perspective + IA)'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      AppLocalizations.tr(
                        'Explore os dados no grid e peça pivots ou gráficos ao assistente ao lado.',
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (_tableNames.isNotEmpty || _savedQueries.isNotEmpty)
                DropdownMenu<String>(
                  menuHeight: 300,
                  width: 280,
                  initialSelection: _selectedTable != null
                      ? 'table:$_selectedTable'
                      : null,
                  enableFilter: true,
                  requestFocusOnTap: true,
                  label: Text(AppLocalizations.tr('Tabela / Consulta')),
                  inputDecorationTheme: const InputDecorationTheme(
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  dropdownMenuEntries: [
                    for (final name in _tableNames)
                      DropdownMenuEntry<String>(
                        value: 'table:$name',
                        label: name,
                        leadingIcon: const Icon(
                          Icons.table_chart_outlined,
                          size: 16,
                        ),
                      ),
                    for (final q in _savedQueries)
                      DropdownMenuEntry<String>(
                        value: 'query:${q['id']}',
                        label: '${q['title']}',
                        leadingIcon: const Icon(Icons.code_rounded, size: 16),
                      ),
                  ],
                  onSelected: (value) {
                    if (value == null) return;
                    if (value.startsWith('table:')) {
                      _loadTableData(value.substring(6));
                    } else if (value.startsWith('query:')) {
                      final idStr = value.substring(6);
                      final match = _savedQueries
                          .cast<Map<String, Object?>?>()
                          .firstWhere(
                            (q) => '${q?['id']}' == idStr,
                            orElse: () => null,
                          );
                      if (match != null) _loadSavedQuery(match);
                    }
                  },
                ),
              const SizedBox(width: AppTokens.space8),
              OutlinedButton.icon(
                onPressed: _apiClient.isAuthenticated ? _openFromRepository : null,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: Text(AppLocalizations.tr('Abrir do Repositório')),
              ),
              const SizedBox(width: AppTokens.space8),
              OutlinedButton.icon(
                onPressed: _selectedTable == null ? null : _saveCurrentVisual,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: Text(AppLocalizations.tr('Salvar Visual')),
              ),
              const SizedBox(width: AppTokens.space8),
              IconButton(
                tooltip: AppLocalizations.tr('Recarregar'),
                onPressed: _loading ? null : _loadInitialTable,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: AppTokens.space8),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: AppTokens.space12),
          Expanded(
            child: Stack(
              children: [
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: _loading
                      ? const TableSkeleton()
                      : (_rows is Uint8List
                            ? (_rows as Uint8List).isEmpty
                            : (_rows as List).isEmpty)
                      ? Center(
                          child: Text(
                            _apiClient.isAuthenticated
                                ? 'Nenhum dado disponível.'
                                : 'Faça login primeiro para visualizar os dados.',
                          ),
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: PerspectiveViewerWidget(
                                key: ValueKey('visual-$_selectedTable'),
                                controller: _perspectiveController,
                                data: _rows,
                                config: _activeConfig,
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
                            Offstage(
                              offstage: !_showChat,
                              child: PerspectiveAiAssistant(
                                width: _chatWidth,
                                controller: _perspectiveController,
                                apiClient: _apiClient,
                                selectedTable: _selectedTable,
                                activeQuery: _activeQuery,
                                onClose: () =>
                                    setState(() => _showChat = false),
                                columns:
                                    _rows is List<Map<String, Object?>> &&
                                        (_rows as List).isNotEmpty
                                    ? (_rows as List<Map<String, Object?>>)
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
