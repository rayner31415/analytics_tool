import 'dart:js_interop';

import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/widgets/markdown_editor_widget.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/sql_editor.dart';
import '../data/builtin_methodologies.dart';
import '../models/methodology_input_schema.dart';
import '../widgets/dynamic_methodology_inputs.dart';
import '../widgets/methodology_catalog_sidebar.dart';
import '../widgets/methodology_schema_builder.dart';
import '../../../core/messaging/app_messaging.dart';

/// MetricGate-style Statistical Lab with a categorized Methodology Catalog,
/// dynamic schema-driven input & column widgets, Markdown + LaTeX docs,
/// CodeMirror 6 (Python / R / SQL), CSV upload, and [PerspectiveViewerWidget].
class StatisticalLabView extends StatefulWidget {
  const StatisticalLabView({super.key, required this.authClient});

  final CoreDjangoClient authClient;

  @override
  State<StatisticalLabView> createState() => _StatisticalLabViewState();
}

class _StatisticalLabViewState extends State<StatisticalLabView> {
  late final AnalyticsFastApiClient _apiClient;

  // Catalog state
  List<StatisticalMethodologyItem> _customMethodologies = const [];
  StatisticalMethodologyItem _activeMethodology = builtinMethodologies.first;
  String _catalogCategory = 'all';
  String _catalogSearch = '';
  bool _showCatalog = true;
  int _workspaceTab = 0; // 0 = Execute, 1 = Docs (MD), 2 = Code & Inputs

  // Active methodology editable state
  final TextEditingController _docController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _methNameController = TextEditingController();
  final TextEditingController _methSummaryController = TextEditingController();
  String _methCategory = 'custom';
  String _methEngine = 'python';
  List<MethodologyInputField> _activeInputFields = const [];
  bool _savingMethodology = false;

  // Data & dynamic input values
  List<Map<String, Object?>> _tables = const [];
  String? _selectedTable;
  List<String> _columns = const [];
  String _analysisType = 'sarimax';
  final Map<String, Object?> _inputValues = {};

  bool _saveToDatabase = true;
  final TextEditingController _analysisNameCtrl =
      TextEditingController(text: 'Análise Estatística');
  final TextEditingController _outputTableCtrl =
      TextEditingController(text: 'stat_sarimax_analise');

  List<Map<String, Object?>> _savedAnalyses = const [];
  bool _loadingTables = true;
  bool _uploadingCsv = false;
  bool _running = false;
  String? _error;

  Object? _viewerData;
  int _viewerRevision = 0;
  Map<String, Object?> _summary = const {};
  String? _savedTableName;
  int? _resultRowCount;

  List<StatisticalMethodologyItem> get _allMethodologies => [
    ...builtinMethodologies,
    ..._customMethodologies,
  ];

  String get _activeSchemaKey => _activeMethodology.isBuiltin
      ? 'builtin_${_activeMethodology.builtinType}'
      : 'custom_${_activeMethodology.id ?? 0}';

  @override
  void initState() {
    super.initState();
    _apiClient = AnalyticsFastApiClient(authClient: widget.authClient);
    _syncEditorsFromMethodology(_activeMethodology);
    _loadTables();
    _loadSavedAnalyses();
    _loadMethodologies();
  }

  @override
  void dispose() {
    _docController.dispose();
    _codeController.dispose();
    _methNameController.dispose();
    _methSummaryController.dispose();
    _analysisNameCtrl.dispose();
    _outputTableCtrl.dispose();
    super.dispose();
  }

  void _initInputValuesFromSchema(List<MethodologyInputField> fields) {
    final prev = Map<String, Object?>.from(_inputValues);
    _inputValues.clear();
    for (final field in fields) {
      if (prev.containsKey(field.key) && prev[field.key] != null) {
        final v = prev[field.key];
        if (field.type == MethodologyInputType.column) {
          _inputValues[field.key] = _columns.contains(v?.toString())
              ? v
              : (field.required && _columns.isNotEmpty ? _columns.first : null);
        } else if (field.type == MethodologyInputType.multiColumn) {
          final valid = (v is Iterable)
              ? v.map((e) => e.toString()).where(_columns.contains).toList()
              : <String>[];
          _inputValues[field.key] = valid;
        } else {
          _inputValues[field.key] = v;
        }
      } else if (field.type == MethodologyInputType.column) {
        _inputValues[field.key] =
            (field.required && _columns.isNotEmpty) ? _columns.first : null;
      } else if (field.type == MethodologyInputType.multiColumn) {
        _inputValues[field.key] =
            field.key == 'feature_columns' ? _columns.take(3).toList() : <String>[];
      } else if (field.type == MethodologyInputType.select) {
        _inputValues[field.key] = field.defaultValue ??
            (field.options.isNotEmpty ? field.options.first : null);
      } else {
        _inputValues[field.key] = field.defaultValue;
      }
    }
  }

  void _syncEditorsFromMethodology(StatisticalMethodologyItem item) {
    _activeMethodology = item;
    _docController.text = item.documentationMd;
    _codeController.text = item.codeTemplate;
    _methNameController.text = item.name;
    _methSummaryController.text = item.summary;
    _methCategory = item.category;
    _methEngine = item.isBuiltin ? 'builtin' : item.engine;
    _activeInputFields = List<MethodologyInputField>.from(item.inputFields);
    if (item.isBuiltin && item.builtinType.isNotEmpty) {
      _analysisType = item.builtinType;
    } else {
      _analysisType = 'custom';
    }
    _initInputValuesFromSchema(_activeInputFields);
    _updateDefaultOutputTable();
  }

  Future<void> _loadMethodologies() async {
    try {
      final raw = await widget.authClient.listStatisticalMethodologies();
      if (!mounted) return;
      final parsed = raw.map(StatisticalMethodologyItem.fromJson).toList();
      setState(() {
        _customMethodologies = parsed;
        if (!_activeMethodology.isBuiltin && _activeMethodology.id != null) {
          final updated = parsed.where((m) => m.id == _activeMethodology.id);
          if (updated.isNotEmpty) {
            _syncEditorsFromMethodology(updated.first);
          }
        }
      });
    } catch (_) {}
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
      if (list.isNotEmpty &&
          (_selectedTable == null ||
              !list.any((t) => (t['table'] ?? '').toString() == _selectedTable))) {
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
        final tableName = (res['table'] ?? '').toString();
        final rowCount = res['row_count'] ?? 0;

        await _loadTables();
        if (!mounted) return;

        if (tableName.isNotEmpty) {
          _selectTable(tableName);
        }
        setState(() => _uploadingCsv = false);

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'CSV "${file.name}" carregado na tabela $tableName ($rowCount linhas).',
            ),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _error = 'Erro ao carregar CSV: ${AppMessaging.extractMessage(e)}';
          _uploadingCsv = false;
        });
      }
    });

    input.click();
  }

  void _selectTable(String tableName) {
    final found = _tables.firstWhere(
      (t) => (t['table'] ?? '').toString() == tableName,
      orElse: () => const {},
    );
    final rawCols = (found['columns'] as List? ?? const []);
    final cols = rawCols
        .map((c) => c is Map ? (c['name'] ?? '').toString() : c.toString())
        .where((c) => c.isNotEmpty)
        .toList();
    setState(() {
      _selectedTable = tableName;
      _columns = cols;
      // Re-initialize column-type inputs for the newly selected table
      for (final field in _activeInputFields) {
        if (field.type == MethodologyInputType.column) {
          _inputValues[field.key] =
              (field.required && cols.isNotEmpty) ? cols.first : null;
        } else if (field.type == MethodologyInputType.multiColumn) {
          _inputValues[field.key] =
              field.key == 'feature_columns' ? cols.take(3).toList() : <String>[];
        }
      }
      _updateDefaultOutputTable();
    });
  }

  void _updateDefaultOutputTable() {
    final tbl = (_selectedTable ?? 'dados')
        .replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    final slug = _activeMethodology.isBuiltin
        ? _activeMethodology.builtinType
        : _activeMethodology.name
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
            .replaceAll(RegExp(r'^_+|_+$'), '');
    final prefix = slug.isNotEmpty ? slug : 'custom';
    _outputTableCtrl.text = 'stat_${prefix}_$tbl';
  }

  Future<void> _loadSavedAnalyses() async {
    try {
      final items = await widget.authClient.listStatisticalAnalyses();
      if (mounted) setState(() => _savedAnalyses = items);
    } catch (_) {}
  }

  Future<void> _openCreateMethodologyDialog({
    StatisticalMethodologyItem? forkFrom,
  }) async {
    final nameCtrl = TextEditingController(
      text: forkFrom != null
          ? '${forkFrom.name} (Custom)'
          : 'Regressão Linear OLS',
    );
    final summaryCtrl = TextEditingController(
      text: forkFrom?.summary ??
          'Estima relação linear entre variável alvo e explicativas com R² e RMSE.',
    );
    var category = forkFrom?.category ?? 'regression';
    var engine = (forkFrom != null && !forkFrom.isBuiltin)
        ? forkFrom.engine
        : 'python';

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.science_outlined),
              const SizedBox(width: 8),
              Text(ctx.t('Nova Metodologia Estatística')),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: ctx.t('Nome da Metodologia'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: summaryCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: ctx.t('Resumo curto'),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: AppDropdownMenu<String>(
                        initialSelection: category,
                        labelText: ctx.t('Categoria'),
                        entries: methodologyCategories.entries
                            .where((e) => e.key != 'all')
                            .map(
                              (e) => DropdownMenuEntry(
                                value: e.key,
                                label: ctx.t(e.value),
                              ),
                            )
                            .toList(),
                        onSelected: (v) {
                          if (v != null) setDialogState(() => category = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppDropdownMenu<String>(
                        initialSelection: engine,
                        labelText: ctx.t('Motor de Execução'),
                        entries: const [
                          DropdownMenuEntry(
                            value: 'python',
                            label: 'Python (NumPy/Pandas)',
                          ),
                          DropdownMenuEntry(
                            value: 'r',
                            label: 'R (Rscript)',
                          ),
                          DropdownMenuEntry(
                            value: 'sql',
                            label: 'SQL (DuckDB)',
                          ),
                        ],
                        onSelected: (v) {
                          if (v != null) setDialogState(() => engine = v);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancelar')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(ctx.t('Criar Metodologia')),
            ),
          ],
        ),
      ),
    );

    if (created != true) {
      nameCtrl.dispose();
      summaryCtrl.dispose();
      return;
    }

    final name = nameCtrl.text.trim();
    final summary = summaryCtrl.text.trim();
    nameCtrl.dispose();
    summaryCtrl.dispose();
    if (name.isEmpty) return;

    try {
      final doc = forkFrom?.documentationMd ??
          (engine == 'r' ? defaultCustomRDoc : defaultCustomPythonDoc);
      final code = forkFrom != null && !forkFrom.isBuiltin
          ? forkFrom.codeTemplate
          : (engine == 'sql'
              ? defaultCustomSqlCode
              : (engine == 'r'
                  ? defaultCustomRCode
                  : defaultCustomPythonCode));
      final initialFields =
          forkFrom?.inputFields ?? defaultCustomInputFields;

      final saved = await widget.authClient.createStatisticalMethodology({
        'name': name,
        'category': category,
        'summary': summary,
        'engine': engine,
        'documentation_md': doc,
        'code_template': code,
        'input_fields': [
          for (var i = 0; i < initialFields.length; i++)
            {...initialFields[i].toJson(), 'order': i},
        ],
        'default_params': {},
        'is_public': true,
      });
      await _loadMethodologies();
      if (!mounted) return;
      final item = StatisticalMethodologyItem.fromJson(saved);
      setState(() {
        _syncEditorsFromMethodology(item);
        _workspaceTab = 2; // Open Code & Inputs builder right away
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Erro ao criar metodologia: ${AppMessaging.extractMessage(e)}');
      }
    }
  }

  Future<void> _saveActiveMethodology() async {
    if (_activeMethodology.isBuiltin || _activeMethodology.id == null) return;
    setState(() {
      _savingMethodology = true;
      _error = null;
    });
    try {
      final updated = await widget.authClient.updateStatisticalMethodology(
        _activeMethodology.id!,
        {
          'name': _methNameController.text.trim(),
          'category': _methCategory,
          'summary': _methSummaryController.text.trim(),
          'engine': _methEngine,
          'documentation_md': _docController.text,
          'code_template': _codeController.text,
          'input_fields': [
            for (var i = 0; i < _activeInputFields.length; i++)
              {..._activeInputFields[i].toJson(), 'order': i},
          ],
        },
      );
      await _loadMethodologies();
      if (!mounted) return;
      setState(() {
        _syncEditorsFromMethodology(
          StatisticalMethodologyItem.fromJson(updated),
        );
        _savingMethodology = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.t('Metodologia, inputs e documentação salvos!')),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erro ao salvar metodologia: ${AppMessaging.extractMessage(e)}';
        _savingMethodology = false;
      });
    }
  }

  Future<void> _deleteMethodology(StatisticalMethodologyItem item) async {
    if (item.isBuiltin || item.id == null) return;
    try {
      await widget.authClient.deleteStatisticalMethodology(item.id!);
      await _loadMethodologies();
      if (!mounted) return;
      if (!_activeMethodology.isBuiltin && _activeMethodology.id == item.id) {
        setState(() => _syncEditorsFromMethodology(builtinMethodologies.first));
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Erro ao excluir metodologia: ${AppMessaging.extractMessage(e)}');
    }
  }

  Future<void> _loadSavedItem(Map<String, Object?> item) async {
    final tableName = (item['table_name'] ?? '').toString();
    if (tableName.isNotEmpty) _selectTable(tableName);

    final params = (item['params'] is Map)
        ? (item['params'] as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final summary = (item['summary_metrics'] is Map)
        ? (item['summary_metrics'] as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final outTable = (item['output_table'] ?? '').toString();
    final type = (item['analysis_type'] ?? 'sarimax').toString();

    final builtinMatch = builtinMethodologies.where((m) => m.builtinType == type);
    setState(() {
      if (builtinMatch.isNotEmpty) {
        _syncEditorsFromMethodology(builtinMatch.first);
      }
      _analysisNameCtrl.text = (item['name'] ?? '').toString();
      _inputValues
        ..addAll(params)
        ..['target_column'] = (item['target_column'] ?? '').toString().isEmpty
            ? null
            : (item['target_column'] ?? '').toString()
        ..['feature_columns'] =
            (item['feature_columns'] as List? ?? const [])
                .map((e) => e.toString())
                .toList()
        ..['descriptive_columns'] =
            (item['descriptive_columns'] as List? ?? const [])
                .map((e) => e.toString())
                .toList();
      _outputTableCtrl.text = outTable;
      _savedTableName = outTable.isNotEmpty ? outTable : null;
      _summary = summary;
      _resultRowCount = (item['row_count'] as num?)?.toInt();
      _workspaceTab = 0;
      _error = null;
    });

    if (outTable.isNotEmpty) {
      setState(() => _running = true);
      try {
        final bytes = await _apiClient.executeQueryArrow(
          'SELECT * FROM $outTable LIMIT 100000',
        );
        if (!mounted) return;
        setState(() {
          _viewerData = bytes;
          _viewerRevision++;
          _running = false;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _error =
              'Tabela salva "$outTable" não pôde ser carregada: ${AppMessaging.extractMessage(e)}';
          _running = false;
        });
      }
    }
  }

  Future<void> _deleteSavedItem(int id) async {
    try {
      await widget.authClient.deleteStatisticalAnalysis(id);
      await _loadSavedAnalyses();
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Erro ao excluir análise salva: ${AppMessaging.extractMessage(e)}');
      }
    }
  }

  int _intParam(String key, int fallback) {
    final v = _inputValues[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
  }

  List<String> _listParam(String key) {
    final v = _inputValues[key];
    if (v is Iterable) {
      return v.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    return const [];
  }

  String? _strParam(String key) {
    final s = _inputValues[key]?.toString().trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  Future<void> _runAnalysis() async {
    if (_selectedTable == null || _selectedTable!.isEmpty) {
      setState(() => _error = 'Selecione uma tabela de origem.');
      return;
    }

    // Validate required fields declared by the methodology's input schema
    for (final field in _activeInputFields) {
      if (!field.required) continue;
      final v = _inputValues[field.key];
      final isEmpty = v == null ||
          (v is String && v.trim().isEmpty) ||
          (v is Iterable && v.isEmpty);
      if (isEmpty) {
        setState(() => _error = 'Preencha o campo obrigatório: ${field.label}.');
        return;
      }
    }

    final isBuiltin = _activeMethodology.isBuiltin;
    final targetColumn = _strParam('target_column');
    final yColumn = _strParam('y_column');
    final orderColumn = _strParam('order_column');
    final rawFeatures = _analysisType == 'kde_2d' && yColumn != null
        ? <String>[yColumn]
        : _listParam('feature_columns');
    final descCols = _listParam('descriptive_columns');

    if (isBuiltin && _analysisType == 'kde_2d' && targetColumn == yColumn) {
      setState(
        () => _error =
            'Selecione duas colunas numéricas distintas (Eixo X e Eixo Y) para KDE 2D.',
      );
      return;
    }

    if (isBuiltin &&
        (_analysisType == 'pca' || _analysisType == 'correlation') &&
        rawFeatures.length < 2) {
      setState(
        () => _error = 'Selecione pelo menos 2 colunas para $_analysisType.',
      );
      return;
    }

    final p = _intParam('p', 1);
    final d = _intParam('d', 1);
    final q = _intParam('q', 1);
    final seasonal = _intParam('seasonal_period', 12);
    final steps = _intParam('forecast_steps', 12);
    final nComponents = _intParam('n_components', 2);
    final gridPoints = _intParam('grid_points', 80);
    final saveTable = _saveToDatabase && _outputTableCtrl.text.trim().isNotEmpty
        ? _outputTableCtrl.text.trim()
        : null;

    final features = (_analysisType == 'sarimax' || !isBuiltin)
        ? rawFeatures.where((c) => c != targetColumn).toList()
        : rawFeatures;

    setState(() {
      _running = true;
      _error = null;
    });

    try {
      final Map<String, Object?> result;
      if (isBuiltin) {
        result = await _apiClient.runStatisticalAnalysis(
          analysisType: _analysisType,
          tableName: _selectedTable!,
          targetColumn: targetColumn,
          featureColumns: features,
          descriptiveColumns: descCols,
          orderColumn: orderColumn,
          p: p,
          d: d,
          q: q,
          seasonalPeriod: seasonal,
          forecastSteps: steps,
          nComponents: nComponents,
          gridPoints: gridPoints,
          saveAsTable: saveTable,
        );
      } else {
        result = await _apiClient.runCustomMethodology(
          engine: _methEngine,
          codeTemplate: _codeController.text,
          tableName: _selectedTable!,
          targetColumn: targetColumn,
          featureColumns: features,
          descriptiveColumns: descCols,
          orderColumn: orderColumn,
          params: Map<String, Object?>.from(_inputValues),
          saveAsTable: saveTable,
        );
      }

      final rawRows = (result['rows'] as List? ?? const []);
      final rows = rawRows
          .whereType<Map>()
          .map((r) => r.cast<String, Object?>())
          .toList();
      final summary = (result['summary'] is Map)
          ? (result['summary'] as Map).cast<String, Object?>()
          : const <String, Object?>{};
      final savedTable = (result['saved_table'] ?? '').toString();
      final rowCount = (result['row_count'] as num?)?.toInt() ?? rows.length;

      if (_saveToDatabase && isBuiltin) {
        try {
          final name = _analysisNameCtrl.text.trim().isNotEmpty
              ? _analysisNameCtrl.text.trim()
              : '${_activeMethodology.name} - $_selectedTable';
          await widget.authClient.createStatisticalAnalysis({
            'name': name,
            'analysis_type': _analysisType,
            'table_name': _selectedTable!,
            'target_column': targetColumn ?? '',
            'feature_columns': features,
            'descriptive_columns': descCols,
            'params': {
              'order_column': orderColumn,
              'p': p,
              'd': d,
              'q': q,
              'seasonal_period': seasonal,
              'forecast_steps': steps,
              'n_components': nComponents,
              'grid_points': gridPoints,
            },
            'output_table': savedTable,
            'summary_metrics': summary,
            'row_count': rowCount,
          });
          await _loadSavedAnalyses();
          if (savedTable.isNotEmpty) {
            await _loadTables();
          }
        } catch (_) {}
      } else if (savedTable.isNotEmpty) {
        await _loadTables();
      }

      if (!mounted) return;
      setState(() {
        _viewerData = rows;
        _viewerRevision++;
        _summary = summary;
        _savedTableName = savedTable.isNotEmpty ? savedTable : null;
        _resultRowCount = rowCount;
        _running = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erro ao executar análise: ${AppMessaging.extractMessage(e)}';
        _running = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SingleChildScrollView(
      padding: AppTokens.pagePaddingWide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: _showCatalog
                    ? context.t('Ocultar catálogo')
                    : context.t('Exibir catálogo'),
                onPressed: () => setState(() => _showCatalog = !_showCatalog),
                icon: Icon(
                  _showCatalog ? Icons.menu_open_rounded : Icons.menu_rounded,
                ),
              ),
              Icon(Icons.functions_rounded, size: 28, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t('Laboratório Estatístico'),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      context.t(
                        'Regressões SARIMA/SARIMAX, PCA, Correlação e KDE/PDF com persistência em tabela DuckDB e exploração no Perspective.',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _uploadingCsv ? null : _pickAndUploadCsv,
                icon: _uploadingCsv
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.upload_file_rounded, size: 18),
                label: Text(
                  _uploadingCsv
                      ? context.t('Carregando...')
                      : context.t('Carregar CSV'),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: () => _openCreateMethodologyDialog(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(context.t('Nova Metodologia')),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: context.t('Recarregar tabelas e análises'),
                onPressed: () {
                  _loadTables();
                  _loadSavedAnalyses();
                  _loadMethodologies();
                },
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_showCatalog) ...[
                MethodologyCatalogSidebar(
                  methodologies: _allMethodologies,
                  selected: _activeMethodology,
                  selectedCategory: _catalogCategory,
                  searchQuery: _catalogSearch,
                  onCategoryChanged: (c) =>
                      setState(() => _catalogCategory = c),
                  onSearchChanged: (q) => setState(() => _catalogSearch = q),
                  onSelect: (item) => setState(() {
                    _syncEditorsFromMethodology(item);
                    _error = null;
                  }),
                  onCreateNew: () => _openCreateMethodologyDialog(),
                  onDelete: _deleteMethodology,
                ),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: colors.outlineVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _activeMethodology.name,
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Chip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        context.t(
                                          methodologyCategories[
                                                  _activeMethodology.category] ??
                                              _activeMethodology.category,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_activeMethodology.summary.isNotEmpty)
                                  Text(
                                    _activeMethodology.summary,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                            SegmentedButton<int>(
                              showSelectedIcon: false,
                              segments: [
                                ButtonSegment(
                                  value: 0,
                                  icon: const Icon(Icons.play_circle_outline, size: 16),
                                  label: Text(context.t('Executar')),
                                ),
                                ButtonSegment(
                                  value: 1,
                                  icon: const Icon(Icons.menu_book_outlined, size: 16),
                                  label: Text(context.t('Documentação (MD)')),
                                ),
                                ButtonSegment(
                                  value: 2,
                                  icon: const Icon(Icons.code_rounded, size: 16),
                                  label: Text(context.t('Código & Inputs')),
                                ),
                              ],
                              selected: {_workspaceTab},
                              onSelectionChanged: (sel) =>
                                  setState(() => _workspaceTab = sel.first),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (_error != null) ...[
                      Material(
                        color: colors.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline,
                                color: colors.onErrorContainer,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _error!,
                                  style:
                                      TextStyle(color: colors.onErrorContainer),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    if (_workspaceTab == 0) _buildExecutionTab(theme, colors),
                    if (_workspaceTab == 1) _buildDocumentationTab(theme),
                    if (_workspaceTab == 2) _buildCodeTab(theme, colors),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentationTab(ThemeData theme) {
    final isBuiltin = _activeMethodology.isBuiltin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              isBuiltin
                  ? context.t('Documentação da Metodologia (Markdown + LaTeX)')
                  : context.t('Editar Documentação da Metodologia (Markdown + LaTeX)'),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (isBuiltin)
              OutlinedButton.icon(
                onPressed: () =>
                    _openCreateMethodologyDialog(forkFrom: _activeMethodology),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: Text(context.t('Duplicar para Customizar')),
              )
            else
              FilledButton.icon(
                onPressed: _savingMethodology ? null : _saveActiveMethodology,
                icon: _savingMethodology
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined, size: 16),
                label: Text(context.t('Salvar Documentação')),
              ),
          ],
        ),
        const SizedBox(height: 10),
        MarkdownEditorWidget(
          controller: _docController,
          readOnly: isBuiltin,
          initialMode:
              isBuiltin ? MarkdownViewMode.preview : MarkdownViewMode.split,
          minHeight: 520,
        ),
      ],
    );
  }

  Widget _buildCodeTab(ThemeData theme, ColorScheme colors) {
    final isBuiltin = _activeMethodology.isBuiltin;
    final validEngine =
        const {'python', 'r', 'sql'}.contains(_methEngine) ? _methEngine : 'python';

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  isBuiltin
                      ? context.t('Código Transparente & Schema de Inputs (Nativo)')
                      : '${context.t('Código Executável & Inputs')} (${validEngine.toUpperCase()})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: _codeController.text),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(context.t('Código copiado!'))),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(context.t('Copiar')),
                    ),
                    if (!isBuiltin)
                      FilledButton.icon(
                        onPressed:
                            _savingMethodology ? null : _saveActiveMethodology,
                        icon: const Icon(Icons.save_outlined, size: 16),
                        label: Text(context.t('Salvar Metodologia')),
                      ),
                  ],
                ),
              ],
            ),
            if (!isBuiltin) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: _methNameController,
                      decoration: InputDecoration(
                        labelText: context.t('Nome'),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: AppDropdownMenu<String>(
                      initialSelection: _methCategory,
                      labelText: context.t('Categoria'),
                      entries: methodologyCategories.entries
                          .where((e) => e.key != 'all')
                          .map(
                            (e) => DropdownMenuEntry(
                              value: e.key,
                              label: context.t(e.value),
                            ),
                          )
                          .toList(),
                      onSelected: (v) {
                        if (v != null) setState(() => _methCategory = v);
                      },
                    ),
                  ),
                  SizedBox(
                    width: 210,
                    child: AppDropdownMenu<String>(
                      key: ValueKey(
                        'engine_dd_${_activeMethodology.id}_$validEngine',
                      ),
                      initialSelection: validEngine,
                      labelText: context.t('Motor'),
                      entries: const [
                        DropdownMenuEntry(
                          value: 'python',
                          label: 'Python (NumPy/Pandas)',
                        ),
                        DropdownMenuEntry(
                          value: 'r',
                          label: 'R (Rscript)',
                        ),
                        DropdownMenuEntry(
                          value: 'sql',
                          label: 'SQL (DuckDB)',
                        ),
                      ],
                      onSelected: (v) {
                        if (v != null) setState(() => _methEngine = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _methSummaryController,
                decoration: InputDecoration(
                  labelText: context.t('Resumo curto'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            const Divider(height: 24),
            MethodologySchemaBuilder(
              fields: _activeInputFields,
              readOnly: isBuiltin,
              onChanged: (nextFields) {
                setState(() {
                  _activeInputFields = nextFields;
                  _initInputValuesFromSchema(nextFields);
                });
              },
            ),
            const Divider(height: 24),
            Container(
              height: 400,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colors.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: SqlEditor(
                key: ValueKey(
                  'stat_cm6_${_activeMethodology.isBuiltin ? _activeMethodology.builtinType : _activeMethodology.id}_$validEngine',
                ),
                value: _codeController.text,
                language: validEngine == 'sql'
                    ? 'sql'
                    : (validEngine == 'r' ? 'r' : 'python'),
                readOnly: isBuiltin,
                onChanged: (v) => _codeController.text = v,
                onExecute: (_) {
                  setState(() => _workspaceTab = 0);
                  _runAnalysis();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExecutionTab(ThemeData theme, ColorScheme colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_savedAnalyses.isNotEmpty) ...[
          Text(
            context.t('Análises Salvas'),
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _savedAnalyses.map((item) {
              final id = (item['id'] as num?)?.toInt();
              final name = (item['name'] ?? 'Análise').toString();
              final type =
                  (item['analysis_type'] ?? '').toString().toUpperCase();
              final outTable = (item['output_table'] ?? '').toString();
              return InputChip(
                avatar: const Icon(Icons.analytics_outlined, size: 16),
                label: Text(
                  outTable.isNotEmpty
                      ? '$name [$type • $outTable]'
                      : '$name [$type]',
                ),
                onPressed: () => _loadSavedItem(item),
                onDeleted: id != null ? () => _deleteSavedItem(id) : null,
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
        ],

        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: colors.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: _loadingTables
                ? const SizedBox(
                    height: 180,
                    child: TableSkeleton(rows: 3, columns: 4),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 320,
                            child: AppDropdownMenu<String>(
                              initialSelection: _selectedTable,
                              labelText: context.t('Tabela Base (DuckDB)'),
                              entries: _tables
                                  .map((t) => (t['table'] ?? '').toString())
                                  .where((t) => t.isNotEmpty)
                                  .map(
                                    (name) => DropdownMenuEntry(
                                      value: name,
                                      label: name,
                                    ),
                                  )
                                  .toList(),
                              onSelected: (val) {
                                if (val != null) _selectTable(val);
                              },
                            ),
                          ),
                          if (!_activeMethodology.isBuiltin)
                            TextButton.icon(
                              onPressed: () =>
                                  setState(() => _workspaceTab = 2),
                              icon: const Icon(Icons.tune_rounded, size: 16),
                              label: Text(context.t('Personalizar Inputs')),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Schema-driven modular inputs & column selectors
                      DynamicMethodologyInputs(
                        schemaKey: _activeSchemaKey,
                        fields: _activeInputFields,
                        availableColumns: _columns,
                        values: _inputValues,
                        onChanged: (key, val) =>
                            setState(() => _inputValues[key] = val),
                      ),

                      const Divider(height: 28),

                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: _saveToDatabase,
                                onChanged: (v) => setState(
                                  () => _saveToDatabase = v ?? false,
                                ),
                              ),
                              Text(context.t('Salvar resultado no banco')),
                            ],
                          ),
                          if (_saveToDatabase) ...[
                            SizedBox(
                              width: 220,
                              child: TextField(
                                controller: _analysisNameCtrl,
                                decoration: InputDecoration(
                                  labelText: context.t('Nome da Análise'),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 240,
                              child: TextField(
                                controller: _outputTableCtrl,
                                decoration: InputDecoration(
                                  labelText:
                                      context.t('Tabela DuckDB (stat_*)'),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                          FilledButton.icon(
                            onPressed: _running ? null : _runAnalysis,
                            icon: _running
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.play_arrow_rounded),
                            label: Text(
                              _running
                                  ? context.t('Calculando...')
                                  : context.t('Executar Análise'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),

        if (_summary.isNotEmpty || _savedTableName != null) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_savedTableName != null)
                Chip(
                  avatar: const Icon(Icons.table_chart_outlined, size: 16),
                  label: Text(
                    '${context.t('Tabela salva')}: $_savedTableName',
                  ),
                ),
              if (_resultRowCount != null)
                Chip(
                  avatar: const Icon(Icons.format_list_numbered, size: 16),
                  label: Text('${context.t('Linhas')}: $_resultRowCount'),
                ),
              ..._summary.entries.map(
                (e) => Chip(
                  label: Text('${e.key}: ${e.value}'),
                ),
              ),
            ],
          ),
        ],

        const SizedBox(height: 16),
        SizedBox(
          height: 540,
          child: Card(
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: _viewerData == null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.insights_outlined,
                          size: 48,
                          color: colors.onSurfaceVariant.withValues(alpha: 0.5),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          context.t(
                            'Configure os parâmetros acima e clique em "Executar Análise" para visualizar no Perspective.',
                          ),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  )
                : PerspectiveViewerWidget(
                    key: ValueKey('stat_lab_$_viewerRevision'),
                    data: _viewerData!,
                  ),
          ),
        ),
      ],
    );
  }
}
