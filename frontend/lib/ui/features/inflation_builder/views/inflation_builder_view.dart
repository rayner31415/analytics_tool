import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';
import 'package:flutter/services.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/widgets/searchable_multi_select.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/sql_editor.dart';
import '../../../core/messaging/app_messaging.dart';

/// Modular builder to compute YtD, YoY, and MoM inflation and materialize it
/// as a DuckDB Materialized View (`mv_*`), saving metadata to `core_django`.
class InflationBuilderView extends StatefulWidget {
  const InflationBuilderView({super.key, required this.authClient});

  final CoreDjangoClient authClient;

  @override
  State<InflationBuilderView> createState() => _InflationBuilderViewState();
}

class _InflationBuilderViewState extends State<InflationBuilderView> {
  late final AnalyticsFastApiClient _apiClient;

  List<Map<String, Object?>> _tables = const [];
  String? _selectedTable;
  List<String> _columns = const [];

  final Set<String> _matchColumns = {};
  final Set<String> _descriptiveColumns = {};
  final Set<String> _metricColumns = {};
  String? _yearColumn;
  String? _monthColumn;
  String _aggregation = 'AVG';
  String _missingDataStrategy = 'ignore';
  final TextEditingController _anchorYearController = TextEditingController();
  int? _anchorMonth;
  final TextEditingController _mvNameController = TextEditingController(
    text: 'mv_inflacao_analise',
  );

  List<Map<String, Object?>> _savedAnalyses = const [];

  bool _loadingTables = true;
  bool _building = false;
  String? _error;
  String? _createdMvName;
  int? _createdRowCount;
  String? _generatedSql;
  Uint8List? _previewArrowBytes;

  @override
  void initState() {
    super.initState();
    _apiClient = AnalyticsFastApiClient(authClient: widget.authClient);
    _loadTables();
    _loadSavedAnalyses();
  }

  @override
  void dispose() {
    _anchorYearController.dispose();
    _mvNameController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedAnalyses() async {
    try {
      final items = await widget.authClient.listInflationAnalyses();
      if (mounted) setState(() => _savedAnalyses = items);
    } catch (_) {}
  }

  Future<void> _loadAnalysisItem(Map<String, Object?> item) async {
    final tableName = (item['table_name'] ?? '').toString();
    if (tableName.isNotEmpty) _selectTable(tableName);
    setState(() {
      _matchColumns
        ..clear()
        ..addAll(
          (item['match_columns'] as List? ?? const []).map((e) => e.toString()),
        );
      _descriptiveColumns
        ..clear()
        ..addAll(
          (item['descriptive_columns'] as List? ?? const []).map(
            (e) => e.toString(),
          ),
        );
      _yearColumn = (item['year_column'] ?? '').toString();
      _monthColumn = (item['month_column'] ?? '').toString();
      _metricColumns.clear();
      final savedMetrics = (item['metric_columns'] as List? ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
      if (savedMetrics.isNotEmpty) {
        _metricColumns.addAll(savedMetrics);
      } else {
        final single = (item['metric_column'] ?? '').toString();
        if (single.isNotEmpty) _metricColumns.add(single);
      }
      _aggregation = (item['aggregation'] ?? 'AVG').toString();
      _missingDataStrategy = (item['missing_data_strategy'] ?? 'ignore')
          .toString();
      _anchorYearController.text = item['ytd_anchor_year'] != null
          ? '${item['ytd_anchor_year']}'
          : '';
      _anchorMonth = (item['ytd_anchor_month'] as num?)?.toInt();
      _mvNameController.text = (item['mv_name'] ?? '').toString();
      _createdMvName = (item['mv_name'] ?? '').toString();
      _createdRowCount = (item['row_count'] as num?)?.toInt();
      _generatedSql = (item['sql_definition'] ?? '').toString();
    });
    if (_createdMvName != null && _createdMvName!.isNotEmpty) {
      try {
        final bytes = await _apiClient.executeQueryArrow(
          'SELECT * FROM $_createdMvName LIMIT 100000',
        );
        if (mounted) setState(() => _previewArrowBytes = bytes);
      } catch (_) {}
    }
  }

  Future<void> _loadTables() async {
    setState(() {
      _loadingTables = true;
      _error = null;
    });
    try {
      final list = await _apiClient.getTables();
      if (!mounted) return;
      setState(() {
        _tables = list;
        _loadingTables = false;
      });
      if (list.isNotEmpty) {
        final first = (list.first['table'] ?? '').toString();
        if (first.isNotEmpty) _selectTable(first);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erro ao carregar tabelas: ${AppMessaging.extractMessage(e)}';
        _loadingTables = false;
      });
    }
  }

  void _selectTable(String tableName) {
    final entry = _tables.firstWhere(
      (t) => t['table'] == tableName,
      orElse: () => const {},
    );
    final cols = (entry['columns'] as List? ?? const [])
        .map((c) => ((c as Map)['name'] ?? '').toString())
        .where((n) => n.isNotEmpty)
        .toList();

    setState(() {
      _selectedTable = tableName;
      _columns = cols;
      _matchColumns.clear();
      _descriptiveColumns.clear();
      _metricColumns.clear();
      _yearColumn = cols.firstWhere(
        (c) =>
            c.toLowerCase().contains('ano') || c.toLowerCase().contains('year'),
        orElse: () => cols.isNotEmpty ? cols.first : '',
      );
      _monthColumn = cols.firstWhere(
        (c) =>
            c.toLowerCase().contains('mes') ||
            c.toLowerCase().contains('month'),
        orElse: () =>
            cols.length > 1 ? cols[1] : (cols.isNotEmpty ? cols.first : ''),
      );
      final defaultMetric = cols.firstWhere(
        (c) =>
            c.toLowerCase().contains('price') ||
            c.toLowerCase().contains('preco') ||
            c.toLowerCase().contains('vl_') ||
            c.toLowerCase().contains('valor'),
        orElse: () => cols.isNotEmpty ? cols.last : '',
      );
      if (defaultMetric.isNotEmpty) {
        _metricColumns.add(defaultMetric);
      }
      _mvNameController.text = 'mv_inflacao_$tableName';
    });
  }

  Future<void> _buildMv() async {
    if (_selectedTable == null ||
        _matchColumns.isEmpty ||
        _yearColumn == null ||
        _monthColumn == null ||
        _metricColumns.isEmpty ||
        _mvNameController.text.trim().isEmpty) {
      setState(() {
        _error =
            'Selecione a tabela, ao menos 1 coluna de match, ano, mês, ao menos 1 métrica e nome da MV.';
      });
      return;
    }

    setState(() {
      _building = true;
      _error = null;
    });

    try {
      final anchorYear = int.tryParse(_anchorYearController.text.trim());
      final metricsList = _metricColumns.toList();
      final res = await _apiClient.buildInflationMv(
        tableName: _selectedTable!,
        matchColumns: _matchColumns.toList(),
        descriptiveColumns: _descriptiveColumns
            .where((c) => !_matchColumns.contains(c))
            .toList(),
        yearColumn: _yearColumn!,
        monthColumn: _monthColumn!,
        metricColumn: metricsList.first,
        metricColumns: metricsList,
        aggregation: _aggregation,
        missingDataStrategy: _missingDataStrategy,
        ytdAnchorYear: anchorYear,
        ytdAnchorMonth: _anchorMonth,
        mvName: _mvNameController.text.trim(),
      );
      final mvName = (res['mv_name'] ?? '').toString();
      final rowCount = (res['row_count'] as num?)?.toInt() ?? 0;
      final sqlDef = (res['sql'] ?? '').toString();
      await widget.authClient
          .createInflationAnalysis({
            'name': mvName,
            'mv_name': mvName,
            'table_name': _selectedTable!,
            'match_columns': _matchColumns.toList(),
            'descriptive_columns': _descriptiveColumns
                .where((c) => !_matchColumns.contains(c))
                .toList(),
            'year_column': _yearColumn!,
            'month_column': _monthColumn!,
            'metric_column': metricsList.first,
            'metric_columns': metricsList,
            'aggregation': _aggregation,
            'missing_data_strategy': _missingDataStrategy,
            'ytd_anchor_year': ?anchorYear,
            if (_anchorMonth != null) 'ytd_anchor_month': _anchorMonth,
            'sql_definition': sqlDef,
            'row_count': rowCount,
          })
          .catchError((_) => <String, Object?>{});
      await _loadSavedAnalyses();
      final arrowBytes = await _apiClient.executeQueryArrow(
        'SELECT * FROM $mvName LIMIT 100000',
      );
      if (!mounted) return;
      setState(() {
        _createdMvName = mvName;
        _createdRowCount = rowCount;
        _generatedSql = sqlDef;
        _previewArrowBytes = arrowBytes;
        _building = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erro ao gerar Materialized View: ${AppMessaging.extractMessage(e)}';
        _building = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tableNames = _tables
        .map((t) => (t['table'] ?? '').toString())
        .where((n) => n.isNotEmpty)
        .toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewerHeight = (constraints.maxHeight * 0.58).clamp(400.0, 900.0);
        return SingleChildScrollView(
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
                      context.t('Cálculo de Inflação (YtD, YoY e MoM)'),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      context.t(
                        'Configure a tabela, colunas de match, ano/mês, métrica e estratégia de missing data para gerar a Materialized View.',
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _building ? null : _buildMv,
                icon: _building
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_graph_rounded, size: 18),
                label: Text(context.t('Gerar Materialized View')),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space12),
          if (_savedAnalyses.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: _savedAnalyses.map((item) {
                final id = (item['id'] as num?)?.toInt();
                final label = (item['mv_name'] ?? item['name'] ?? '')
                    .toString();
                return InputChip(
                  avatar: const Icon(Icons.trending_up_rounded, size: 16),
                  label: Text(label),
                  onPressed: () => _loadAnalysisItem(item),
                  onDeleted: id == null
                      ? null
                      : () async {
                          await widget.authClient.deleteInflationAnalysis(id);
                          await _loadSavedAnalyses();
                        },
                );
              }).toList(),
            ),
            const SizedBox(height: AppTokens.space8),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.space16),
              child: _loadingTables
                  ? const SizedBox(
                      height: 180,
                      child: TableSkeleton(rows: 3, columns: 4),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: AppTokens.space12,
                          runSpacing: AppTokens.space12,
                          children: [
                            SizedBox(
                              width: 240,
                              child: AppDropdownMenu<String>(
                                initialSelection:
                                    tableNames.contains(_selectedTable)
                                        ? _selectedTable
                                        : null,
                                labelText: AppLocalizations.tr('Tabela de origem'),
                                entries: tableNames
                                    .map(
                                      (t) => DropdownMenuEntry(value: t, label: t),
                                    )
                                    .toList(),
                                onSelected: (v) {
                                  if (v != null) _selectTable(v);
                                },
                              ),
                            ),
                            SizedBox(
                              width: 180,
                              child: AppDropdownMenu<String>(
                                initialSelection: _columns.contains(_yearColumn)
                                    ? _yearColumn
                                    : null,
                                labelText: AppLocalizations.tr('Coluna Ano'),
                                entries: _columns
                                    .map(
                                      (c) => DropdownMenuEntry(value: c, label: c),
                                    )
                                    .toList(),
                                onSelected: (v) =>
                                    setState(() => _yearColumn = v),
                              ),
                            ),
                            SizedBox(
                              width: 180,
                              child: AppDropdownMenu<String>(
                                initialSelection: _columns.contains(_monthColumn)
                                    ? _monthColumn
                                    : null,
                                labelText: AppLocalizations.tr('Coluna Mês'),
                                entries: _columns
                                    .map(
                                      (c) => DropdownMenuEntry(value: c, label: c),
                                    )
                                    .toList(),
                                onSelected: (v) =>
                                    setState(() => _monthColumn = v),
                              ),
                            ),
                            SizedBox(
                              width: 140,
                              child: AppDropdownMenu<String>(
                                initialSelection: _aggregation,
                                labelText: AppLocalizations.tr('Agregação'),
                                entries:
                                    const ['AVG', 'SUM', 'MEDIAN', 'MIN', 'MAX']
                                        .map(
                                          (a) => DropdownMenuEntry(
                                            value: a,
                                            label: a,
                                          ),
                                        )
                                        .toList(),
                                onSelected: (v) =>
                                    setState(() => _aggregation = v ?? 'AVG'),
                              ),
                            ),
                            SizedBox(
                              width: 260,
                              child: AppDropdownMenu<String>(
                                initialSelection: _missingDataStrategy,
                                labelText: AppLocalizations.tr('Missing Data'),
                                entries: [
                                  DropdownMenuEntry(
                                    value: 'ignore',
                                    label: AppLocalizations.tr(
                                      'Ignorar lacunas (NULL)',
                                    ),
                                  ),
                                  DropdownMenuEntry(
                                    value: 'ffill',
                                    label: AppLocalizations.tr(
                                      'Forward-Fill (último valor)',
                                    ),
                                  ),
                                  DropdownMenuEntry(
                                    value: 'zero',
                                    label: AppLocalizations.tr('Preencher com 0'),
                                  ),
                                ],
                                onSelected: (v) => setState(
                                  () => _missingDataStrategy = v ?? 'ignore',
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 140,
                              child: TextField(
                                controller: _anchorYearController,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: AppLocalizations.tr('Ano Âncora YtD'),
                                  hintText: 'Ex: 2024',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 150,
                              child: AppDropdownMenu<int?>(
                                initialSelection: _anchorMonth,
                                labelText: AppLocalizations.tr('Mês Âncora YtD'),
                                entries: [
                                  DropdownMenuEntry<int?>(
                                    value: null,
                                    label: AppLocalizations.tr('Auto (YoY)'),
                                  ),
                                  for (var m = 1; m <= 12; m++)
                                    DropdownMenuEntry<int?>(
                                      value: m,
                                      label: 'Mês $m',
                                    ),
                                ],
                                onSelected: (v) =>
                                    setState(() => _anchorMonth = v),
                              ),
                            ),
                            SizedBox(
                              width: 260,
                              child: TextField(
                                controller: _mvNameController,
                                decoration: InputDecoration(
                                  labelText: AppLocalizations.tr('Nome da Materialized View'),
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppTokens.space12),
                        Text(
                          context.t('Colunas de Métrica (selecione 1 ou mais):'),
                          style: theme.textTheme.labelMedium,
                        ),
                        const SizedBox(height: 6),
                        SearchableMultiSelect<String>(
                          options: _columns
                              .map(
                                (col) => SearchableMultiSelectOption<String>(
                                  value: col,
                                  label: col,
                                  avatar: const Icon(
                                    Icons.functions_rounded,
                                    size: 15,
                                  ),
                                ),
                              )
                              .toList(),
                          selectedValues: _metricColumns,
                          onChanged: (next) => setState(() {
                            _metricColumns
                              ..clear()
                              ..addAll(next);
                          }),
                        ),
                        const SizedBox(height: AppTokens.space12),
                        Text(
                          context.t('Colunas de Match do Item:'),
                          style: theme.textTheme.labelMedium,
                        ),
                        const SizedBox(height: 6),
                        SearchableMultiSelect<String>(
                          options: _columns
                              .map(
                                (col) => SearchableMultiSelectOption<String>(
                                  value: col,
                                  label: col,
                                ),
                              )
                              .toList(),
                          selectedValues: _matchColumns,
                          onChanged: (next) => setState(() {
                            _matchColumns
                              ..clear()
                              ..addAll(next);
                            _descriptiveColumns.removeAll(_matchColumns);
                          }),
                        ),
                        const SizedBox(height: AppTokens.space12),
                        Text(
                          context.t(
                            'Colunas Descritivas no Resultado (opcional — não altera o match):',
                          ),
                          style: theme.textTheme.labelMedium,
                        ),
                        const SizedBox(height: 6),
                        SearchableMultiSelect<String>(
                          options: _columns
                              .where((col) => !_matchColumns.contains(col))
                              .map(
                                (col) => SearchableMultiSelectOption<String>(
                                  value: col,
                                  label: col,
                                ),
                              )
                              .toList(),
                          selectedValues: _descriptiveColumns,
                          onChanged: (next) => setState(() {
                            _descriptiveColumns
                              ..clear()
                              ..addAll(next);
                          }),
                        ),
                      ],
                    ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppTokens.space8),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (_createdMvName != null) ...[
            const SizedBox(height: AppTokens.space8),
            Row(
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  color: theme.colorScheme.primary,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Text(
                  'Materialized View "$_createdMvName" criada com ${_createdRowCount ?? 0} linhas.',
                  style: theme.textTheme.labelLarge,
                ),
                const Spacer(),
                if (_generatedSql != null)
                  TextButton.icon(
                    onPressed: () {
                      showDialog<void>(
                        context: context,
                        builder: (ctx) => Dialog(
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: SizedBox(
                            width: 840,
                            height: 540,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 10),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.code_rounded,
                                        color: theme.colorScheme.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'SQL (CodeMirror) — $_createdMvName',
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          await Clipboard.setData(
                                            ClipboardData(text: _generatedSql!),
                                          );
                                          if (ctx.mounted) {
                                            ScaffoldMessenger.of(ctx).showSnackBar(
                                              const SnackBar(
                                                content: Text('SQL copiado!'),
                                              ),
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.copy_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Copiar'),
                                      ),
                                      const SizedBox(width: 6),
                                      IconButton(
                                        onPressed: () =>
                                            Navigator.of(ctx).pop(),
                                        icon: const Icon(Icons.close_rounded),
                                      ),
                                    ],
                                  ),
                                ),
                                const Divider(height: 1),
                                Expanded(
                                  child: SqlEditor(
                                    value: _generatedSql!,
                                    language: 'sql',
                                    readOnly: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.code_rounded, size: 16),
                    label: Text(AppLocalizations.tr('Ver SQL')),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppTokens.space8),
          SizedBox(
            height: viewerHeight,
            child: _previewArrowBytes == null
                ? Center(
                    child: Text(
                      AppLocalizations.tr(
                        'Configure os parâmetros acima e clique em "Gerar Materialized View" para visualizar o resultado.',
                      ),
                    ),
                  )
                : Card(
                    clipBehavior: Clip.antiAlias,
                    child: PerspectiveViewerWidget(
                      key: ValueKey('inflation-$_createdMvName'),
                      data: _previewArrowBytes!,
                    ),
                  ),
          ),
        ],
      ),
        );
      },
    );
  }
}
