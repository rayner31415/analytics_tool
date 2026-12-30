import 'dart:js_interop';
import 'dart:typed_data';

import 'package:animated_tree_view/animated_tree_view.dart';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/perspective_ai_assistant.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/widgets/sql_editor.dart';
import '../../repository_manager/models/repository_node.dart';
import '../../repository_manager/widgets/repository_picker_dialog.dart';

import '../../../core/l10n/app_localizations.dart';
class _ExplorerTab {
  _ExplorerTab({
    required this.id,
    required this.title,
    required this.sql,
  });

  final String id;
  String title;
  String sql;
  Object rows = const <Map<String, Object?>>[];
  bool isLoading = false;
}

/// Demonstration page for querying `analytics_fastapi` (DuckDB + Perspective)
/// with multitab SQL editing and user-session CSV upload.
class AnalyticsExplorerView extends StatefulWidget {
  const AnalyticsExplorerView({
    super.key,
    required this.authClient,
  });

  final CoreDjangoClient authClient;

  @override
  State<AnalyticsExplorerView> createState() => _AnalyticsExplorerViewState();
}

class _AnalyticsExplorerViewState extends State<AnalyticsExplorerView> {
  late final AnalyticsFastApiClient _apiClient;

  final List<_ExplorerTab> _tabs = [
    _ExplorerTab(
      id: 'exp-1',
      title: 'Query 1',
      sql: 'SELECT *\nFROM base_praca_programa_preco\nLIMIT 100;\n',
    ),
  ];
  int _activeTabIndex = 0;
  int _tabCounter = 1;

  final TextEditingController _inlineAiController = TextEditingController();
  final TextEditingController _tableSearchController = TextEditingController();
  String _tableSearchQuery = '';
  bool _generatingSql = false;
  bool _showInlineSqlAi = false;
  List<Map<String, Object?>> _tables = const [];
  List<Map<String, Object?>> _savedQueries = const [];
  bool _loadingTables = false;
  bool _uploadingCsv = false;
  bool _showAiAssistant = false;
  final PerspectiveController _perspectiveController = PerspectiveController();
  String? _error;
  double _editorRatio = 0.38;

  _ExplorerTab get _activeTab => _tabs[_activeTabIndex];

  @override
  void dispose() {
    _inlineAiController.dispose();
    _tableSearchController.dispose();
    super.dispose();
  }
  @override
  void initState() {
    super.initState();
    _apiClient = AnalyticsFastApiClient(authClient: widget.authClient);
    if (_apiClient.isAuthenticated) {
      _loadTables();
      _loadSavedQueries();
    }
  }

  void _addTab({String? title, String? sql}) {
    _tabCounter++;
    setState(() {
      _tabs.add(
        _ExplorerTab(
          id: 'exp-$_tabCounter',
          title: title ?? 'Query $_tabCounter',
          sql: sql ?? 'SELECT *\nFROM base_praca_programa_preco\nLIMIT 100;\n',
        ),
      );
      _activeTabIndex = _tabs.length - 1;
    });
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
      builder: (dialogContext) => AlertDialog(
        title: Text(AppLocalizations.tr('Renomear aba')),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          decoration: InputDecoration(
            labelText: AppLocalizations.tr('Nome da aba'),
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => draft = value,
          onFieldSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(AppLocalizations.tr('Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(draft),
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

  Future<void> _loadSavedQueries() async {
    try {
      final list = await widget.authClient.getSavedAnalyses(kind: 'sql_query');
      if (!mounted) return;
      setState(() => _savedQueries = list);
    } catch (_) {}
  }

  Future<void> _openQueryFromRepository() async {
    if (!widget.authClient.isAuthenticated) return;
    final selected = await RepositoryPickerDialog.openItem(
      context,
      authClient: widget.authClient,
      title: 'Abrir Consulta SQL do Repositório',
      allowedTypes: const {RepositoryNodeType.sqlQuery},
    );
    if (selected == null || !mounted) return;

    await _loadSavedQueries();
    if (!mounted) return;

    final match = _savedQueries.cast<Map<String, Object?>?>().firstWhere(
      (item) => '${item?['id']}' == selected.resourceId,
      orElse: () => null,
    );
    if (match != null) {
      _addTab(
        title: '${match['title'] ?? selected.name}',
        sql: '${match['sql_query'] ?? ''}',
      );
      _runQuery();
    } else {
      setState(() => _error = 'Consulta "${selected.name}" não encontrada.');
    }
  }

  Future<void> _saveCurrentQuery() async {
    if (!widget.authClient.isAuthenticated) return;
    final selection = await RepositoryPickerDialog.saveAs(
      context,
      authClient: widget.authClient,
      title: AppLocalizations.tr('Salvar Consulta no Repositório'),
      nodeType: RepositoryNodeType.sqlQuery,
      initialName: _activeTab.title,
    );
    if (selection == null) return;

    try {
      final saved = await widget.authClient.createSavedAnalysis({
        'kind': 'sql_query',
        'title': selection.name,
        'sql_query': _activeTab.sql,
      });
      final savedId = saved['id'];
      if (savedId != null) {
        await RepositoryPickerDialog.linkOrUpdateNode(
          authClient: widget.authClient,
          nodeType: RepositoryNodeType.sqlQuery,
          resourceId: '$savedId',
          name: selection.name,
          parentId: selection.parentId,
          description: selection.description,
        );
      }
      await _loadSavedQueries();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Consulta "${selection.name}" salva em ${selection.folderPath}.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Erro ao salvar consulta: ${AppMessaging.extractMessage(e)}');
      }
    }
  }

  Future<void> _generateInlineSql() async {
    final promptText = _inlineAiController.text.trim();
    if (promptText.isEmpty || _generatingSql) return;
    if (!_apiClient.isAuthenticated) {
      setState(() => _error = 'Faça login primeiro para usar o assistente IA.');
      return;
    }

    setState(() {
      _generatingSql = true;
      _error = null;
    });

    final prompt =
        'Gere APENAS um bloco ```sql ... ``` com uma consulta DuckDB válida para: "$promptText".';
    final buffer = StringBuffer();

    try {
      await for (final chunk in _apiClient.askGemmaStream(prompt)) {
        buffer.write(chunk);
      }
      final fullText = buffer.toString();
      final match = RegExp(
        r'```sql\s*(.*?)```',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(fullText);

      final generatedSql = (match != null ? match.group(1)! : fullText).trim();
      if (generatedSql.isNotEmpty && mounted) {
        setState(() {
          _activeTab.sql = '$generatedSql\n';
          _inlineAiController.clear();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Erro ao gerar SQL com IA: ${AppMessaging.extractMessage(e)}');
      }
    } finally {
      if (mounted) {
        setState(() => _generatingSql = false);
      }
    }
  }

  Future<void> _loadTables() async {
    setState(() {
      _loadingTables = true;
      _error = null;
    });
    try {
      final tables = await _apiClient.getTables();
      if (!mounted) return;
      setState(() => _tables = tables);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao carregar tabelas do DuckDB: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) {
        setState(() => _loadingTables = false);
      }
    }
  }

  Future<void> _runQuery() async {
    if (!_apiClient.isAuthenticated) {
      setState(() => _error = 'Faça login primeiro para consultar o DuckDB.');
      return;
    }
    final tab = _activeTab;
    final trimmed = tab.sql.trim();
    if (trimmed.isEmpty || tab.isLoading) return;

    setState(() {
      tab.isLoading = true;
      _error = null;
    });

    try {
      final rows = await _apiClient.executeQueryArrow(trimmed);
      if (!mounted) return;
      setState(() => tab.rows = rows);
      final upper = trimmed.toUpperCase();
      if (upper.startsWith('CREATE') || upper.startsWith('DROP')) {
        await _loadTables();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = AppMessaging.extractMessage(e));
    } finally {
      if (mounted) {
        setState(() => tab.isLoading = false);
      }
    }
  }

  void _pickAndUploadCsv() {
    if (!_apiClient.isAuthenticated) {
      setState(() => _error = 'Faça login primeiro para carregar um CSV.');
      return;
    }

    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = '.csv';

    input.onChange.listen((_) async {
      final files = input.files;
      if (files == null || files.length == 0) return;
      final file = files.item(0);
      if (file == null) return;

      setState(() {
        _uploadingCsv = true;
        _error = null;
      });

      try {
        final buffer = await file.arrayBuffer().toDart;
        final bytes = Uint8List.view(buffer.toDart);
        final res = await _apiClient.uploadCsv(
          fileName: file.name,
          bytes: bytes,
        );
        final tableName = res['table'] as String?;
        final rowCount = res['row_count'] ?? 0;

        await _loadTables();
        if (!mounted) return;

        if (tableName != null) {
          _addTab(
            title: file.name,
            sql: 'SELECT *\nFROM $tableName\nLIMIT 100;\n',
          );
          await _runQuery();
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'CSV "${file.name}" carregado na tabela $tableName ($rowCount linhas).',
              ),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          setState(() => _error = 'Erro ao carregar CSV: ${AppMessaging.extractMessage(e)}');
        }
      } finally {
        if (mounted) {
          setState(() => _uploadingCsv = false);
        }
      }
    });

    input.click();
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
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
                      AppLocalizations.tr('Data Lake Explorer (DuckDB)'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      AppLocalizations.tr('Consulte os dados do analytics_fastapi em múltiplas abas ou carregue seu próprio CSV.'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _saveCurrentQuery,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: Text(AppLocalizations.tr('Salvar Consulta')),
              ),
              const SizedBox(width: AppTokens.space8),
              OutlinedButton.icon(
                onPressed: _uploadingCsv ? null : _pickAndUploadCsv,
                icon: _uploadingCsv
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_file_rounded, size: 18),
                label: Text(_uploadingCsv ? 'Enviando...' : 'Carregar CSV'),
              ),
              const SizedBox(width: AppTokens.space8),
              OutlinedButton.icon(
                onPressed: _loadingTables ? null : _loadTables,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(AppLocalizations.tr('Atualizar Tabelas')),
              ),
              const SizedBox(width: AppTokens.space8),
              FilledButton.icon(
                onPressed: _activeTab.isLoading ? null : _runQuery,
                icon: _activeTab.isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 18),
                label:
                    Text(_activeTab.isLoading ? 'Executando...' : 'Executar'),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: AppTokens.space8),
            Text(
              _error!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: AppTokens.space12),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 260,
                  child: Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(AppTokens.space12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.folder_copy_outlined,
                                    size: 18,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: AppTokens.space8),
                                  Text(
                                    AppLocalizations.tr('Repositório'),
                                    style: theme.textTheme.titleSmall,
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppTokens.space8),
                              OutlinedButton.icon(
                                onPressed: _apiClient.isAuthenticated
                                    ? _openQueryFromRepository
                                    : null,
                                icon: const Icon(
                                  Icons.folder_open_rounded,
                                  size: 17,
                                ),
                                label: Text(
                                  AppLocalizations.tr('Abrir Consulta'),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.all(AppTokens.space12),
                          child: Row(
                            children: [
                              Icon(
                                Icons.dataset_outlined,
                                size: 18,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: AppTokens.space8),
                              Text(
                                AppLocalizations.tr('Tabelas DuckDB'),
                                style: theme.textTheme.titleSmall,
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.all(AppTokens.space8),
                          child: TextField(
                            controller: _tableSearchController,
                            decoration: InputDecoration(
                              hintText: AppLocalizations.tr('Buscar tabela ou coluna...'),
                              prefixIcon: const Icon(Icons.search_rounded, size: 18),
                              suffixIcon: _tableSearchQuery.isNotEmpty
                                  ? IconButton(
                                      tooltip: AppLocalizations.tr('Limpar'),
                                      icon: const Icon(Icons.close_rounded, size: 16),
                                      onPressed: () {
                                        _tableSearchController.clear();
                                        setState(() => _tableSearchQuery = '');
                                      },
                                    )
                                  : null,
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (v) =>
                                setState(() => _tableSearchQuery = v.trim().toLowerCase()),
                          ),
                        ),
                        Expanded(
                          child: _loadingTables
                              ? const TreeSkeleton(itemCount: 8)
                              : _tables.isEmpty
                                  ? Center(
                                      child: Padding(
                                        padding:
                                            EdgeInsets.all(AppTokens.space12),
                                        child: Text(
                                          AppLocalizations.tr('Nenhuma tabela carregada.'),
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    )
                                  : _buildAnimatedTablesTree(theme),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.space12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTabBar(),
                      const SizedBox(height: AppTokens.space8),
                      if (_showInlineSqlAi) ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _inlineAiController,
                                decoration: InputDecoration(
                                  hintText:
                                      AppLocalizations.tr('Pedir SQL à IA (ex: top 10 programas por preço)...'),
                                  prefixIcon: Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 18,
                                    color: theme.colorScheme.primary,
                                  ),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onSubmitted: (_) => _generateInlineSql(),
                              ),
                            ),
                            const SizedBox(width: AppTokens.space8),
                            FilledButton.tonalIcon(
                              onPressed:
                                  _generatingSql ? null : _generateInlineSql,
                              icon: _generatingSql
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.auto_awesome_rounded,
                                      size: 16),
                              label: Text(
                                _generatingSql ? 'Gerando...' : 'Gerar SQL',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppTokens.space8),
                      ],
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            const dividerHeight = 12.0;
                            final availableHeight =
                                (constraints.maxHeight - dividerHeight)
                                    .clamp(120.0, double.infinity);
                            final editorHeight = availableHeight * _editorRatio;
                            final resultsHeight =
                                availableHeight - editorHeight;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  height: editorHeight,
                                  child: SqlEditor(
                                    key: ValueKey(_activeTab.id),
                                    value: _activeTab.sql,
                                    onChanged: (value) =>
                                        _activeTab.sql = value,
                                    onExecute: (value) {
                                      _activeTab.sql = value;
                                      _runQuery();
                                    },
                                  ),
                                ),
                                MouseRegion(
                                  cursor: SystemMouseCursors.resizeRow,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onVerticalDragUpdate: (details) {
                                      setState(() {
                                        _editorRatio = (_editorRatio +
                                                details.delta.dy /
                                                    availableHeight)
                                            .clamp(0.2, 0.8);
                                      });
                                    },
                                    child: SizedBox(
                                      height: dividerHeight,
                                      child: Center(
                                        child: Container(
                                          width: 48,
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: theme
                                                .colorScheme.outlineVariant,
                                            borderRadius:
                                                BorderRadius.circular(2),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  height: resultsHeight,
                                  child: Card(
                                    clipBehavior: Clip.antiAlias,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: AppTokens.space12,
                                            vertical: AppTokens.space8,
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.table_view_rounded,
                                                size: 18,
                                                color:
                                                    theme.colorScheme.primary,
                                              ),
                                              const SizedBox(
                                                  width: AppTokens.space8),
                                              Text(
                                                _activeTab.rows is Uint8List
                                                    ? 'Resultados DuckDB (Arrow IPC: ${_formatBytes((_activeTab.rows as Uint8List).length)})'
                                                    : 'Resultados DuckDB (${(_activeTab.rows as List).length} linhas)',
                                                style:
                                                    theme.textTheme.titleSmall,
                                              ),
                                              const Spacer(),
                                              FilterChip(
                                                avatar: const Icon(
                                                  Icons.auto_awesome_rounded,
                                                  size: 16,
                                                ),
                                                label:
                                                    Text(AppLocalizations.tr('Assistente IA')),
                                                selected: _showAiAssistant,
                                                onSelected: (v) => setState(
                                                  () => _showAiAssistant = v,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Divider(height: 1),
                                        Expanded(
                                          child: _activeTab.isLoading
                                              ? const TableSkeleton()
                                              : (_activeTab.rows is Uint8List
                                                      ? (_activeTab.rows
                                                              as Uint8List)
                                                          .isEmpty
                                                      : (_activeTab.rows
                                                              as List)
                                                          .isEmpty)
                                                  ? Center(
                                                      child: Text(
                                                        AppLocalizations.tr('Execute uma consulta SQL para visualizar os dados.'),
                                                      ),
                                                    )
                                                  : Row(
                                                      children: [
                                                        Expanded(
                                                          child:
                                                              PerspectiveViewerWidget(
                                                            key: ValueKey(
                                                              'explorer-perspective-${_activeTab.id}',
                                                            ),
                                                            controller:
                                                                _perspectiveController,
                                                            data:
                                                                _activeTab.rows,
                                                          ),
                                                        ),
                                                        if (_showAiAssistant)
                                                          PerspectiveAiAssistant(
                                                            controller:
                                                                _perspectiveController,
                                                            apiClient:
                                                                _apiClient,
                                                            activeQuery:
                                                                _activeTab.sql,
                                                            onClose: () =>
                                                                setState(
                                                                  () =>
                                                                      _showAiAssistant =
                                                                          false,
                                                                ),
                                                            columns: _activeTab
                                                                        .rows
                                                                    is List<
                                                                        Map<
                                                                            String,
                                                                            Object?>> &&
                                                                (_activeTab.rows
                                                                        as List)
                                                                    .isNotEmpty
                                                                ? (_activeTab.rows
                                                                        as List<
                                                                            Map<
                                                                                String,
                                                                                Object?>>)
                                                                    .first
                                                                    .keys
                                                                    .toList()
                                                                : const <String>[],
                                                          ),
                                                      ],
                                                    ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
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
  }

  Widget _buildAnimatedTablesTree(ThemeData theme) {
    final root = TreeNode<Map<String, String>>.root();
    final tempGroup = TreeNode<Map<String, String>>(
      key: 'grp_temp',
      data: {'kind': 'group', 'name': 'CSVs Carregados (Sessão)'},
    );
    final baseGroup = TreeNode<Map<String, String>>(
      key: 'grp_base',
      data: {'kind': 'group', 'name': 'Tabelas DuckDB'},
    );
    final viewsGroup = TreeNode<Map<String, String>>(
      key: 'grp_views',
      data: {'kind': 'group', 'name': 'Views'},
    );
    final mvGroup = TreeNode<Map<String, String>>(
      key: 'grp_mvs',
      data: {'kind': 'group', 'name': 'Materialized Views'},
    );

    for (final table in _tables) {
      final name = table['table'] as String? ?? '';
      final isTemp = table['temporary'] == true;
      final cols = (table['columns'] as List? ?? const [])
          .cast<Map<String, Object?>>();

      final matchingCols = _tableSearchQuery.isEmpty
          ? cols
          : cols
              .where((c) => '${c['name']}'.toLowerCase().contains(_tableSearchQuery))
              .toList();

      final tableMatches = _tableSearchQuery.isEmpty ||
          name.toLowerCase().contains(_tableSearchQuery) ||
          matchingCols.isNotEmpty;

      if (!tableMatches) continue;

      final tableNode = TreeNode<Map<String, String>>(
        key: 'tbl_$name',
        data: {
          'kind': 'table',
          'name': name,
          'temporary': isTemp.toString(),
        },
      );

      for (final col in (name.toLowerCase().contains(_tableSearchQuery)
          ? cols
          : matchingCols)) {
        final colName = '${col['name']}';
        tableNode.add(
          TreeNode<Map<String, String>>(
            key: 'col_${name}_$colName',
            data: {
              'kind': 'column',
              'name': colName,
              'type': '${col['type']}',
            },
          ),
        );
      }
      final itemKind = (table['kind'] ?? 'table').toString();
      if (isTemp) {
        tempGroup.add(tableNode);
      } else if (itemKind == 'view') {
        viewsGroup.add(tableNode);
      } else if (itemKind == 'materialized_view') {
        mvGroup.add(tableNode);
      } else {
        baseGroup.add(tableNode);
      }
    }

    if (tempGroup.childrenAsList.isNotEmpty) root.add(tempGroup);
    if (baseGroup.childrenAsList.isNotEmpty) root.add(baseGroup);
    if (viewsGroup.childrenAsList.isNotEmpty) root.add(viewsGroup);
    if (mvGroup.childrenAsList.isNotEmpty) root.add(mvGroup);

    if (root.childrenAsList.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppTokens.space12),
          child: Text(AppLocalizations.tr('Nenhuma tabela encontrada.')),
        ),
      );
    }

    return TreeView.simple<Map<String, String>>(
      tree: root,
      showRootNode: false,
      expansionIndicatorBuilder: (context, node) => ChevronIndicator.rightDown(
        tree: node,
        color: theme.colorScheme.onSurfaceVariant,
        padding: const EdgeInsets.only(right: 8),
      ),
      indentation: const Indentation(style: IndentStyle.roundJoint),
      builder: (context, node) {
        final data = node.data;
        if (data == null) return const SizedBox.shrink();
        final kind = data['kind'];
        final name = data['name'] ?? '';

        if (kind == 'group') {
          return ListTile(
            dense: true,
            leading: Icon(
              name.contains('CSV')
                  ? Icons.folder_special_outlined
                  : Icons.storage_rounded,
              size: 16,
              color: theme.colorScheme.primary,
            ),
            title: Text(
              name,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          );
        }

        if (kind == 'table') {
          final isTemp = data['temporary'] == 'true';
          return ListTile(
            dense: true,
            leading: Icon(
              isTemp ? Icons.upload_file_rounded : Icons.table_chart_outlined,
              size: 16,
            ),
            title: Text(
              name,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: AppLocalizations.tr('Consultar tabela'),
                  icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
                  onPressed: () {
                    setState(() {
                      _activeTab.sql = 'SELECT *\nFROM $name\nLIMIT 100;\n';
                    });
                    _runQuery();
                  },
                ),
                if (isTemp)
                  PopupMenuButton<String>(
                    tooltip: AppLocalizations.tr('Opções da tabela CSV'),
                    icon: const Icon(Icons.more_vert_rounded, size: 18),
                    onSelected: (action) async {
                      if (action == 'rename') {
                        await _promptRenameTempTable(name);
                      } else if (action == 'delete') {
                        await _apiClient.deleteTempTable(name);
                        await _loadTables();
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text(AppLocalizations.tr('Renomear')),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(AppLocalizations.tr('Deletar')),
                      ),
                    ],
                  ),
              ],
            ),
          );
        }

        return ListTile(
          dense: true,
          title: Text(name, style: theme.textTheme.bodySmall),
          trailing: Text(
            data['type'] ?? '',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      },
    );
  }

  Future<void> _promptRenameTempTable(String oldName) async {
    var draft = oldName;
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.tr('Renomear tabela CSV')),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          decoration: InputDecoration(
            labelText: AppLocalizations.tr('Novo nome'),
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
    if (trimmed != null && trimmed.isNotEmpty && trimmed != oldName) {
      await _apiClient.renameTempTable(oldName, trimmed);
      await _loadTables();
    }
  }

  Widget _buildTabBar() {
    return SizedBox(
      height: 38,
      child: Row(
        children: [
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _tabs.length,
              separatorBuilder: (_, _) => const SizedBox(width: AppTokens.space8),
              itemBuilder: (context, index) {
                final tab = _tabs[index];
                final isActive = index == _activeTabIndex;
                return Tooltip(
                  message: AppLocalizations.tr('Clique duas vezes para renomear'),
                  child: GestureDetector(
                    onDoubleTap: () => _renameTab(index),
                    child: InputChip(
                      selected: isActive,
                      label: Text(tab.title),
                      onPressed: () => setState(() => _activeTabIndex = index),
                      onDeleted:
                          _tabs.length > 1 ? () => _closeTab(index) : null,
                      deleteIcon: const Icon(Icons.close_rounded, size: 16),
                      showCheckmark: false,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: AppTokens.space8),
          FilterChip(
            avatar: const Icon(Icons.auto_awesome_rounded, size: 16),
            label: Text(AppLocalizations.tr('IA SQL')),
            selected: _showInlineSqlAi,
            onSelected: (v) => setState(() => _showInlineSqlAi = v),
          ),
          const SizedBox(width: AppTokens.space8),
          IconButton.outlined(
            tooltip: AppLocalizations.tr('Nova aba'),
            onPressed: _addTab,
            icon: const Icon(Icons.add_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}
