import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/media_channel_icons.dart';
import '../../dashboard/widgets/server_paginated_filter_dropdown.dart';

/// Modular 5-step wizard (`Stepper`) for creating/editing a Media Channel
/// **or** a Client ↔ MediaChannel link (reusing the exact same DuckDB tables,
/// KPIs, filter columns, inflation pairs, and Pivot Flat steps):
/// 1. Identificação (name/code/icon OR client/channel selector in link mode)
/// 2. Tabelas (multi-select DuckDB tables)
/// 3. KPIs & Filtros (dynamic KPI definitions + selectable filter columns)
/// 4. Inflação (column pairs for YTD, YoY, and MoM)
/// 5. Pivot Flat (Explorador)
class MediaChannelStepperDialog extends StatefulWidget {
  const MediaChannelStepperDialog({
    super.key,
    required this.client,
    required this.availableTables,
    this.existing,
    this.isClientLinkMode = false,
    this.clients = const [],
    this.channels = const [],
    this.initialClientId,
  });

  final CoreDjangoClient client;
  final List<String> availableTables;
  final Map<String, Object?>? existing;
  final bool isClientLinkMode;
  final List<Map<String, Object?>> clients;
  final List<Map<String, Object?>> channels;
  final int? initialClientId;

  static Future<bool> show(
    BuildContext context, {
    required CoreDjangoClient client,
    required List<String> availableTables,
    Map<String, Object?>? existing,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MediaChannelStepperDialog(
        client: client,
        availableTables: availableTables,
        existing: existing,
      ),
    );
    return result == true;
  }

  static Future<bool> showClientLink(
    BuildContext context, {
    required CoreDjangoClient client,
    required List<String> availableTables,
    required List<Map<String, Object?>> clients,
    required List<Map<String, Object?>> channels,
    int? initialClientId,
    Map<String, Object?>? existing,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MediaChannelStepperDialog(
        client: client,
        availableTables: availableTables,
        existing: existing,
        isClientLinkMode: true,
        clients: clients,
        channels: channels,
        initialClientId: initialClientId,
      ),
    );
    return result == true;
  }

  @override
  State<MediaChannelStepperDialog> createState() =>
      _MediaChannelStepperDialogState();
}

class _KpiDraft {
  _KpiDraft({
    required this.title,
    required this.table,
    required this.column,
    this.aggregation = 'SUM',
    this.format = 'currency',
  });

  String title;
  String table;
  String column;
  String aggregation;
  String format;

  Map<String, Object?> toJson() => {
        'title': title.trim(),
        'table': table,
        'column': column,
        'aggregation': aggregation,
        'format': format,
      };
}

class _InflationPairDraft {
  _InflationPairDraft({
    this.table = '',
  });

  String title = '';
  String table;
  String dateColumn = '';
  String valueColumn = '';

  Map<String, Object?> toJson() => {
        if (title.trim().isNotEmpty) 'title': title.trim(),
        'table': table,
        'date_column': dateColumn,
        'value_column': valueColumn,
      };
}

class _PivotValueDraft {
  _PivotValueDraft({
    required this.column,
    this.aggregation = 'SUM',
    this.format = 'float',
  });

  String column;
  String aggregation;
  String format;

  Map<String, Object?> toJson() => {
        'column': column,
        'aggregation': aggregation,
        'format': format,
      };
}

class _SummaryChartPairDraft {
  _SummaryChartPairDraft({
    required this.title,
    this.table = '',
    this.dateColumn = '',
    this.metricColumn = '',
    this.aggregation = 'SUM',
    this.format = 'float',
    this.shareColumn = '',
    this.secondaryChartType = 'share',
    this.topN = 6,
  });

  String title;
  String table;
  String dateColumn;
  String metricColumn;
  String aggregation;
  String format;
  String shareColumn;
  String secondaryChartType;
  int topN;

  Map<String, Object?> toJson() => {
        'title': title.trim(),
        'table': table,
        'date_column': dateColumn,
        'metric_column': metricColumn,
        'aggregation': aggregation,
        'format': format,
        'share_column': shareColumn,
        'secondary_chart_type': secondaryChartType,
        'top_n': topN,
      };
}

class _MediaChannelStepperDialogState extends State<MediaChannelStepperDialog> {
  static const List<String> _presetColors = [
    '#6366F1',
    '#0EA5E9',
    '#10B981',
    '#F59E0B',
    '#EF4444',
    '#EC4899',
    '#8B5CF6',
    '#14B8A6',
  ];
  static const List<({String value, String label})> _aggOptions = [
    (value: 'SUM', label: 'SUM (Soma)'),
    (value: 'AVG', label: 'AVG (Média)'),
    (value: 'COUNT', label: 'COUNT (Contagem)'),
    (value: 'MIN', label: 'MIN (Mínimo)'),
    (value: 'MAX', label: 'MAX (Máximo)'),
    (value: 'LAST', label: 'LAST (Mais recente)'),
  ];
  static const List<({String value, String label})> _fmtOptions = [
    (value: 'currency', label: 'Moeda (R\$)'),
    (value: 'percent', label: 'Percentual (%)'),
    (value: 'integer', label: 'Inteiro'),
    (value: 'float', label: 'Decimal (Float)'),
  ];

  int _step = 0;
  bool _saving = false;
  bool _loadingSchema = false;
  bool _codeEditedManually = false;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _codeCtrl;
  late final TextEditingController _descCtrl;
  final TextEditingController _tableFilterCtrl = TextEditingController();
  final TextEditingController _filterColSearchCtrl = TextEditingController();
  final TextEditingController _pivotRowSearchCtrl = TextEditingController();
  final TextEditingController _pivotColSearchCtrl = TextEditingController();

  late String _selectedColor;
  late String _selectedIcon;
  late bool _isActive;
  final Set<String> _selectedTables = {};

  // Discovered DuckDB columns per table name
  final Map<String, List<String>> _columnsByTable = {};
  final List<_KpiDraft> _kpis = [];
  final Set<String> _filterColumns = {};
  final Map<String, String> _defaultFilters = {};
  late final _InflationPairDraft _ytdPair;
  late final _InflationPairDraft _yoyPair;
  late final _InflationPairDraft _momPair;

  // Pivot flat explorer config (ordered lists!)
  String _pivotTable = '';
  final List<String> _pivotRowFields = [];
  final List<String> _pivotColumnFields = [];
  final List<_PivotValueDraft> _pivotValues = [];

  // Summary 2x2 chart pairs (up to 2 pairs: evolution + share over time)
  final List<_SummaryChartPairDraft> _summaryChartPairs = [];

  // Complementary charts (up to 2 per tab) for YTD / YoY / MoM
  final Map<String, List<_SummaryChartPairDraft>> _inflationExtraCharts = {
    'ytd': [],
    'yoy': [],
    'mom': [],
  };

  // Client-only Volume tab grid (up to 6 items: evolution / share / top / perspective)
  final List<_SummaryChartPairDraft> _volumeGrid = [];

  // Client ↔ MediaChannel link mode fields
  int? _selectedClientId;
  int? _selectedChannelId;

  bool get _isEdit => widget.existing != null;
  bool get _isLink => widget.isClientLinkMode;

  void _hydrateAnalyticsConfig(Map<String, Object?> cfg) {
    final firstTable = _selectedTables.isNotEmpty ? _selectedTables.first : '';
    _kpis.clear();
    final rawKpis = (cfg['kpis'] as List?) ?? const [];
    for (final k in rawKpis.whereType<Map>()) {
      _kpis.add(
        _KpiDraft(
          title: '${k['title'] ?? ''}',
          table: '${k['table'] ?? firstTable}',
          column: '${k['column'] ?? ''}',
          aggregation: '${k['aggregation'] ?? 'SUM'}',
          format: '${k['format'] ?? 'currency'}',
        ),
      );
    }

    _filterColumns
      ..clear()
      ..addAll(
        ((cfg['filter_columns'] as List?) ?? const []).map((e) => e.toString()),
      );

    _defaultFilters.clear();
    final rawDefaults = cfg['default_filters'];
    if (rawDefaults is Map) {
      rawDefaults.forEach((k, v) {
        final key = k.toString().trim();
        final val = v?.toString() ?? '';
        if (key.isNotEmpty && val.isNotEmpty) {
          _defaultFilters[key] = val;
        }
      });
    }

    final pairs = (cfg['inflation_pairs'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    void applyPair(_InflationPairDraft target, String key) {
      final p = (pairs[key] as Map?)?.cast<String, Object?>();
      target
        ..title = '${p?['title'] ?? ''}'
        ..table = '${p?['table'] ?? firstTable}'
        ..dateColumn = '${p?['date_column'] ?? ''}'
        ..valueColumn = '${p?['value_column'] ?? ''}';
    }

    applyPair(_ytdPair, 'ytd');
    applyPair(_yoyPair, 'yoy');
    applyPair(_momPair, 'mom');

    final pivotCfg = (cfg['pivot'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    _pivotTable = '${pivotCfg['table'] ?? firstTable}';

    _pivotRowFields.clear();
    for (final r in ((pivotCfg['row_fields'] as List?) ?? const [])) {
      final s = r.toString().trim();
      if (s.isNotEmpty && !_pivotRowFields.contains(s)) {
        _pivotRowFields.add(s);
      }
    }

    _pivotColumnFields.clear();
    final rawColFields = pivotCfg['column_fields'];
    if (rawColFields is List && rawColFields.isNotEmpty) {
      for (final c in rawColFields) {
        final s = c.toString().trim();
        if (s.isNotEmpty && !_pivotColumnFields.contains(s)) {
          _pivotColumnFields.add(s);
        }
      }
    } else {
      final legacyCol = '${pivotCfg['column_field'] ?? ''}'.trim();
      if (legacyCol.isNotEmpty) _pivotColumnFields.add(legacyCol);
    }

    _pivotValues.clear();
    final rawValFields = pivotCfg['value_fields'];
    if (rawValFields is List && rawValFields.isNotEmpty) {
      for (final item in rawValFields.whereType<Map>()) {
        final col = '${item['column'] ?? ''}'.trim();
        var agg = '${item['aggregation'] ?? 'SUM'}'.trim().toUpperCase();
        if (agg == 'LAST' || agg.isEmpty) agg = 'SUM';
        final fmt = '${item['format'] ?? 'float'}'.trim().toLowerCase();
        if (col.isNotEmpty) {
          _pivotValues.add(
            _PivotValueDraft(column: col, aggregation: agg, format: fmt),
          );
        }
      }
    } else {
      final legacyVal = '${pivotCfg['value_field'] ?? ''}'.trim();
      var legacyAgg =
          '${pivotCfg['aggregation'] ?? 'SUM'}'.trim().toUpperCase();
      if (legacyAgg == 'LAST' || legacyAgg.isEmpty) legacyAgg = 'SUM';
      if (legacyVal.isNotEmpty) {
        _pivotValues.add(
          _PivotValueDraft(column: legacyVal, aggregation: legacyAgg),
        );
      }
    }

    _summaryChartPairs.clear();
    final rawSummaryCharts = cfg['summary_charts'];
    if (rawSummaryCharts is List) {
      for (final item in rawSummaryCharts.whereType<Map>().take(2)) {
        var agg = '${item['aggregation'] ?? 'SUM'}'.trim().toUpperCase();
        if (agg == 'LAST' || agg.isEmpty) agg = 'SUM';
        final topN = int.tryParse('${item['top_n'] ?? 6}') ?? 6;
        final rawType =
            '${item['secondary_chart_type'] ?? 'share'}'.trim().toLowerCase();
        final secType = rawType == 'top' ? 'top' : 'share';
        final fmt = '${item['format'] ?? 'float'}'.trim().toLowerCase();
        _summaryChartPairs.add(
          _SummaryChartPairDraft(
            title: '${item['title'] ?? 'Métrica ${_summaryChartPairs.length + 1}'}',
            table: '${item['table'] ?? firstTable}',
            dateColumn: '${item['date_column'] ?? ''}',
            metricColumn: '${item['metric_column'] ?? ''}',
            aggregation: agg,
            format: fmt,
            shareColumn: '${item['share_column'] ?? ''}',
            secondaryChartType: secType,
            topN: topN.clamp(2, 15),
          ),
        );
      }
    }
    while (_summaryChartPairs.length < 2) {
      final idx = _summaryChartPairs.length + 1;
      _summaryChartPairs.add(
        _SummaryChartPairDraft(
          title: 'Métrica $idx',
          table: firstTable,
        ),
      );
    }

    final rawInfExtra = cfg['inflation_extra_charts'];
    for (final mode in const ['ytd', 'yoy', 'mom']) {
      final list = _inflationExtraCharts[mode]!;
      list.clear();
      if (rawInfExtra is Map && rawInfExtra[mode] is List) {
        for (final item in (rawInfExtra[mode] as List).whereType<Map>().take(2)) {
          var agg = '${item['aggregation'] ?? 'SUM'}'.trim().toUpperCase();
          if (agg == 'LAST' || agg.isEmpty) agg = 'SUM';
          final topN = int.tryParse('${item['top_n'] ?? 6}') ?? 6;
          final rawType =
              '${item['chart_type'] ?? item['secondary_chart_type'] ?? 'evolution'}'
                  .trim()
                  .toLowerCase();
          final chartType = (rawType == 'share' || rawType == 'top')
              ? rawType
              : 'evolution';
          final fmt = '${item['format'] ?? 'float'}'.trim().toLowerCase();
          list.add(
            _SummaryChartPairDraft(
              title: '${item['title'] ?? '${mode.toUpperCase()} Extra ${list.length + 1}'}',
              table: '${item['table'] ?? firstTable}',
              dateColumn: '${item['date_column'] ?? ''}',
              metricColumn: '${item['metric_column'] ?? ''}',
              aggregation: agg,
              format: fmt,
              shareColumn: '${item['share_column'] ?? ''}',
              secondaryChartType: chartType,
              topN: topN.clamp(2, 15),
            ),
          );
        }
      }
      while (list.length < 2) {
        list.add(
          _SummaryChartPairDraft(
            title: '${mode.toUpperCase()} Extra ${list.length + 1}',
            table: firstTable,
            secondaryChartType: list.isEmpty ? 'evolution' : 'top',
          ),
        );
      }
    }

    _volumeGrid.clear();
    final rawVol = cfg['volume_grid'];
    if (rawVol is List) {
      for (final item in rawVol.whereType<Map>().take(6)) {
        var agg = '${item['aggregation'] ?? 'SUM'}'.trim().toUpperCase();
        if (agg == 'LAST' || agg.isEmpty) agg = 'SUM';
        final topN = int.tryParse('${item['top_n'] ?? 6}') ?? 6;
        final rawType = '${item['type'] ?? item['chart_type'] ?? 'evolution'}'
            .trim()
            .toLowerCase();
        final volType = const ['evolution', 'share', 'top', 'perspective']
                .contains(rawType)
            ? rawType
            : 'evolution';
        final fmt = '${item['format'] ?? 'float'}'.trim().toLowerCase();
        _volumeGrid.add(
          _SummaryChartPairDraft(
            title: '${item['title'] ?? 'Volume ${_volumeGrid.length + 1}'}',
            table: '${item['table'] ?? firstTable}',
            dateColumn: '${item['date_column'] ?? ''}',
            metricColumn: '${item['metric_column'] ?? ''}',
            aggregation: agg,
            format: fmt,
            shareColumn: '${item['share_column'] ?? ''}',
            secondaryChartType: volType,
            topN: topN.clamp(2, 15),
          ),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _codeEditedManually = _isEdit;
    _nameCtrl = TextEditingController(text: (ex?['name'] as String?) ?? '');
    _codeCtrl = TextEditingController(text: (ex?['code'] as String?) ?? '');
    _descCtrl =
        TextEditingController(text: (ex?['description'] as String?) ?? '');
    _selectedColor = (ex?['color_hex'] as String?) ?? _presetColors.first;
    _selectedIcon = (ex?['icon_name'] as String?) ?? 'campaign';
    _isActive = (ex?['is_active'] as bool?) ?? true;

    _selectedClientId = (ex?['client'] as int?) ??
        widget.initialClientId ??
        (widget.clients.isNotEmpty ? widget.clients.first['id'] as int? : null);
    _selectedChannelId = (ex?['media_channel'] as int?) ??
        (widget.channels.isNotEmpty
            ? widget.channels.first['id'] as int?
            : null);

    final existingTables = ((ex?['source_tables'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty);
    _selectedTables.addAll(existingTables);
    if (_isLink && _selectedTables.isEmpty && _selectedChannelId != null) {
      final ch = widget.channels.firstWhere(
        (c) => c['id'] == _selectedChannelId,
        orElse: () => const {},
      );
      _selectedTables.addAll(
        ((ch['source_tables'] as List?) ?? const [])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty),
      );
    }
    final firstTable = _selectedTables.isNotEmpty ? _selectedTables.first : '';
    _ytdPair = _InflationPairDraft(table: firstTable);
    _yoyPair = _InflationPairDraft(table: firstTable);
    _momPair = _InflationPairDraft(table: firstTable);

    // Hydrate analytics_config (own config, or inherit from media channel in link mode)
    final ownCfg = (ex?['analytics_config'] as Map?)?.cast<String, Object?>();
    Map<String, Object?> cfg = ownCfg != null && ownCfg.isNotEmpty
        ? ownCfg
        : const <String, Object?>{};
    if (_isLink && cfg.isEmpty) {
      final eff =
          (ex?['effective_analytics_config'] as Map?)?.cast<String, Object?>();
      if (eff != null && eff.isNotEmpty) {
        cfg = eff;
      } else if (_selectedChannelId != null) {
        final ch = widget.channels.firstWhere(
          (c) => c['id'] == _selectedChannelId,
          orElse: () => const {},
        );
        final chCfg =
            (ch['analytics_config'] as Map?)?.cast<String, Object?>();
        if (chCfg != null) cfg = chCfg;
      }
    }
    _hydrateAnalyticsConfig(cfg);

    _loadTableColumns();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _descCtrl.dispose();
    _tableFilterCtrl.dispose();
    _filterColSearchCtrl.dispose();
    _pivotRowSearchCtrl.dispose();
    _pivotColSearchCtrl.dispose();
    super.dispose();
  }

  Color _parseColor(String? hex) {
    final raw = (hex ?? '#6366F1').replaceAll('#', '').trim();
    if (raw.length == 6) {
      final v = int.tryParse('FF$raw', radix: 16);
      if (v != null) return Color(v);
    }
    return const Color(0xFF6366F1);
  }

  String _slugify(String text) {
    return text
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[áàâãä]'), 'a')
        .replaceAll(RegExp(r'[éèêë]'), 'e')
        .replaceAll(RegExp(r'[íìîï]'), 'i')
        .replaceAll(RegExp(r'[óòôõö]'), 'o')
        .replaceAll(RegExp(r'[úùûü]'), 'u')
        .replaceAll(RegExp(r'ç'), 'c')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
  }

  Future<void> _loadTableColumns() async {
    setState(() => _loadingSchema = true);
    try {
      final tables = await AnalyticsFastApiClient(authClient: widget.client)
          .getTables();
      if (!mounted) return;
      final map = <String, List<String>>{};
      for (final t in tables) {
        final name = '${t['table'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        final cols = ((t['columns'] as List?) ?? const [])
            .whereType<Map>()
            .map((c) => '${c['name'] ?? ''}'.trim())
            .where((c) => c.isNotEmpty)
            .toList();
        map[name] = cols;
      }
      setState(() {
        _columnsByTable
          ..clear()
          ..addAll(map);
        _ensureInflationDefaults();
      });
    } catch (_) {
      // Non-fatal: admin can still finish the wizard
    } finally {
      if (mounted) setState(() => _loadingSchema = false);
    }
  }

  void _ensureInflationDefaults() {
    if (_selectedTables.isEmpty) return;
    final defaultTbl = _selectedTables.first;
    final cols = _columnsByTable[defaultTbl] ?? const [];
    final guessedDate = cols.firstWhere(
      (c) => RegExp(r'date|data|month|mes|period|ano', caseSensitive: false)
          .hasMatch(c),
      orElse: () => cols.isNotEmpty ? cols.first : '',
    );
    final guessedVal = cols.firstWhere(
      (c) => RegExp(r'price|preco|valor|total|index|indice', caseSensitive: false)
          .hasMatch(c),
      orElse: () => cols.isNotEmpty ? cols.first : '',
    );
    for (final p in [_ytdPair, _yoyPair, _momPair]) {
      if (p.table.isEmpty || !_selectedTables.contains(p.table)) {
        p.table = defaultTbl;
      }
      if (p.dateColumn.isEmpty && guessedDate.isNotEmpty) {
        p.dateColumn = guessedDate;
      }
      if (p.valueColumn.isEmpty && guessedVal.isNotEmpty) {
        p.valueColumn = guessedVal;
      }
    }
    if (_pivotTable.isEmpty || !_selectedTables.contains(_pivotTable)) {
      _pivotTable = defaultTbl;
    }
    final pCols = _columnsByTable[_pivotTable] ?? const [];
    if (_pivotColumnFields.isEmpty && guessedDate.isNotEmpty) {
      _pivotColumnFields.add(guessedDate);
    }
    if (_pivotValues.isEmpty && guessedVal.isNotEmpty) {
      _pivotValues.add(_PivotValueDraft(column: guessedVal, aggregation: 'SUM'));
    }
    if (_pivotRowFields.isEmpty && pCols.isNotEmpty) {
      final catGuess = pCols.firstWhere(
        (c) => RegExp(r'category|categoria|product|segment', caseSensitive: false)
            .hasMatch(c),
        orElse: () => pCols.first,
      );
      _pivotRowFields.add(catGuess);
    }
  }

  List<String> _allSelectedColumns() {
    final set = <String>{};
    for (final t in _selectedTables) {
      set.addAll(_columnsByTable[t] ?? const []);
    }
    return set.toList()..sort();
  }

  void _addKpi() {
    final tbl = _selectedTables.isNotEmpty ? _selectedTables.first : '';
    final cols = _columnsByTable[tbl] ?? const [];
    setState(() {
      _kpis.add(
        _KpiDraft(
          title: 'Novo KPI ${_kpis.length + 1}',
          table: tbl,
          column: cols.isNotEmpty ? cols.first : '',
        ),
      );
    });
  }

  Map<String, Object?> _buildAnalyticsConfigPayload() => {
        'primary_table': _selectedTables.first,
        'kpis': _kpis.map((k) => k.toJson()).toList(),
        'filter_columns': _filterColumns.toList()..sort(),
        'default_filters': {
          for (final entry in _defaultFilters.entries)
            if (_filterColumns.contains(entry.key) && entry.value.isNotEmpty)
              entry.key: entry.value,
        },
        'inflation_pairs': {
          'ytd': _ytdPair.toJson(),
          'yoy': _yoyPair.toJson(),
          'mom': _momPair.toJson(),
        },
        'pivot': {
          'table': _pivotTable,
          'row_fields': _pivotRowFields.toList(),
          'column_fields': _pivotColumnFields.toList(),
          'value_fields': _pivotValues.map((v) => v.toJson()).toList(),
          // Backward-compatible singular keys
          'column_field':
              _pivotColumnFields.isNotEmpty ? _pivotColumnFields.first : '',
          'value_field':
              _pivotValues.isNotEmpty ? _pivotValues.first.column : '',
          'aggregation':
              _pivotValues.isNotEmpty ? _pivotValues.first.aggregation : 'SUM',
        },
        'summary_charts': _summaryChartPairs
            .where((p) => p.metricColumn.trim().isNotEmpty)
            .map((p) => p.toJson())
            .toList(),
        'inflation_extra_charts': {
          for (final mode in const ['ytd', 'yoy', 'mom'])
            mode: (_inflationExtraCharts[mode] ?? const [])
                .where((p) => p.metricColumn.trim().isNotEmpty)
                .map((p) => {
                      ...p.toJson(),
                      'chart_type': p.secondaryChartType,
                    })
                .toList(),
        },
        if (_isLink)
          'volume_grid': _volumeGrid
              .where(
                (p) =>
                    p.secondaryChartType == 'perspective' ||
                    p.metricColumn.trim().isNotEmpty,
              )
              .map((p) => {
                    ...p.toJson(),
                    'type': p.secondaryChartType,
                    'chart_type': p.secondaryChartType,
                  })
              .toList(),
      };

  Future<void> _save() async {
    if (_selectedTables.isEmpty) {
      AppMessaging.show(
        context,
        'Selecione ao menos uma tabela no passo Tabelas.',
        severity: AppMessageSeverity.warning,
      );
      setState(() => _step = 1);
      return;
    }

    if (_isLink) {
      if (_selectedClientId == null || _selectedChannelId == null) {
        AppMessaging.show(
          context,
          'Selecione o cliente e o meio de mídia no passo Identificação.',
          severity: AppMessageSeverity.warning,
        );
        setState(() => _step = 0);
        return;
      }
      setState(() => _saving = true);
      final payload = <String, Object?>{
        'client': _selectedClientId,
        'media_channel': _selectedChannelId,
        'is_active': _isActive,
        'source_tables': _selectedTables.toList(),
        'analytics_config': _buildAnalyticsConfigPayload(),
      };
      try {
        if (_isEdit) {
          await widget.client.updateClientMediaLink(
            widget.existing!['id'] as int,
            payload,
          );
        } else {
          await widget.client.createClientMediaLink(payload);
        }
        if (mounted) Navigator.of(context).pop(true);
      } catch (e) {
        if (mounted) AppMessaging.showError(context, e);
      } finally {
        if (mounted) setState(() => _saving = false);
      }
      return;
    }

    final name = _nameCtrl.text.trim();
    final code = _codeCtrl.text.trim().toLowerCase();
    if (name.isEmpty || code.isEmpty) {
      AppMessaging.show(
        context,
        'Informe nome e código no passo Identificação.',
        severity: AppMessageSeverity.warning,
      );
      setState(() => _step = 0);
      return;
    }

    setState(() => _saving = true);
    final payload = <String, Object?>{
      'name': name,
      'code': code,
      'description': _descCtrl.text.trim(),
      'color_hex': _selectedColor,
      'icon_name': _selectedIcon,
      'is_active': _isActive,
      'source_tables': _selectedTables.toList(),
      'analytics_config': _buildAnalyticsConfigPayload(),
    };
    try {
      if (_isEdit) {
        await widget.client.updateMediaChannel(
          widget.existing!['id'] as int,
          payload,
        );
      } else {
        await widget.client.createMediaChannel(payload);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) AppMessaging.showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildStepClientLinkIdentification(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<int?>(
          initialValue: _selectedClientId,
          decoration: const InputDecoration(labelText: 'Cliente *'),
          items: [
            for (final c in widget.clients)
              DropdownMenuItem<int?>(
                value: c['id'] as int?,
                child: Text('${c['name']} (${c['code']})'),
              ),
          ],
          onChanged: _isEdit
              ? null
              : (v) => setState(() => _selectedClientId = v),
        ),
        const SizedBox(height: AppTokens.space12),
        DropdownButtonFormField<int?>(
          initialValue: _selectedChannelId,
          decoration: const InputDecoration(labelText: 'Meio de Mídia *'),
          items: [
            for (final ch in widget.channels)
              DropdownMenuItem<int?>(
                value: ch['id'] as int?,
                child: Row(
                  children: [
                    Icon(
                      resolveMediaChannelIcon(ch['icon_name'] as String?),
                      size: 18,
                      color: _parseColor(ch['color_hex'] as String?),
                    ),
                    const SizedBox(width: 8),
                    Text('${ch['name']}'),
                  ],
                ),
              ),
          ],
          onChanged: _isEdit
              ? null
              : (v) {
                  setState(() {
                    _selectedChannelId = v;
                    if (v != null) {
                      final ch = widget.channels.firstWhere(
                        (c) => c['id'] == v,
                        orElse: () => const {},
                      );
                      final defs = ((ch['source_tables'] as List?) ?? const [])
                          .map((e) => e.toString())
                          .where((e) => e.isNotEmpty)
                          .toList();
                      if (defs.isNotEmpty) {
                        _selectedTables
                          ..clear()
                          ..addAll(defs);
                      }
                      final chCfg = (ch['analytics_config'] as Map?)
                          ?.cast<String, Object?>();
                      if (chCfg != null && chCfg.isNotEmpty) {
                        _hydrateAnalyticsConfig(chCfg);
                      }
                    }
                  });
                  _loadTableColumns();
                },
        ),
        const SizedBox(height: AppTokens.space8),
        Text(
          'Os passos seguintes pré-carregam a configuração do meio selecionado. Você pode personalizá-los exclusivamente para este cliente.',
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: AppTokens.space8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Vínculo ativo para análises do cliente'),
          value: _isActive,
          onChanged: (v) => setState(() => _isActive = v),
        ),
      ],
    );
  }

  Widget _buildStepIdentification(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _nameCtrl,
          decoration: const InputDecoration(
            labelText: 'Nome do meio *',
            hintText: 'Ex.: TV Aberta, Digital, OOH',
          ),
          onChanged: (v) {
            if (!_codeEditedManually) {
              _codeCtrl.text = _slugify(v);
            }
          },
        ),
        const SizedBox(height: AppTokens.space12),
        TextField(
          controller: _codeCtrl,
          decoration: const InputDecoration(
            labelText: 'Código único *',
            hintText: 'Ex.: tv_aberta',
          ),
          onChanged: (_) => _codeEditedManually = true,
        ),
        const SizedBox(height: AppTokens.space12),
        TextField(
          controller: _descCtrl,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Descrição'),
        ),
        const SizedBox(height: AppTokens.space12),
        const Text(
          'Cor de destaque',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hex in _presetColors)
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => setState(() => _selectedColor = hex),
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: _parseColor(hex),
                    shape: BoxShape.circle,
                    border: _selectedColor.toUpperCase() == hex.toUpperCase()
                        ? Border.all(color: cs.onSurface, width: 2.5)
                        : null,
                  ),
                  child: _selectedColor.toUpperCase() == hex.toUpperCase()
                      ? const Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: Colors.white,
                        )
                      : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: AppTokens.space12),
        const Text(
          'Ícone do meio (Material Symbols)',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Container(
          constraints: const BoxConstraints(maxHeight: 150),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.6),
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final opt in mediaChannelIconOptions)
                  Tooltip(
                    message: opt.label,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _selectedIcon = opt.name),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: _selectedIcon == opt.name
                              ? _parseColor(_selectedColor)
                                  .withValues(alpha: 0.2)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _selectedIcon == opt.name
                                ? _parseColor(_selectedColor)
                                : cs.outlineVariant.withValues(alpha: 0.4),
                            width: _selectedIcon == opt.name ? 1.8 : 1,
                          ),
                        ),
                        child: Icon(
                          opt.icon,
                          size: 19,
                          color: _selectedIcon == opt.name
                              ? _parseColor(_selectedColor)
                              : cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppTokens.space8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Meio ativo no dashboard'),
          value: _isActive,
          onChanged: (v) => setState(() => _isActive = v),
        ),
      ],
    );
  }

  Widget _buildStepTables(BuildContext context) {
    final tableOptions = <String>{
      ...widget.availableTables,
      ..._columnsByTable.keys,
      ..._selectedTables,
    }.toList()
      ..sort();
    final q = _tableFilterCtrl.text.trim().toLowerCase();
    final visible = q.isEmpty
        ? tableOptions
        : tableOptions.where((t) => t.toLowerCase().contains(q)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _tableFilterCtrl,
          decoration: const InputDecoration(
            isDense: true,
            prefixIcon: Icon(Icons.search_rounded, size: 18),
            hintText: 'Filtrar tabelas do DuckDB...',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Container(
          constraints: const BoxConstraints(maxHeight: 240),
          decoration: BoxDecoration(
            border: Border.all(
              color: Theme.of(context)
                  .colorScheme
                  .outlineVariant
                  .withValues(alpha: 0.6),
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final t in visible)
                CheckboxListTile(
                  dense: true,
                  title: Text(
                    t,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                    ),
                  ),
                  subtitle: _columnsByTable[t] != null
                      ? Text('${_columnsByTable[t]!.length} colunas')
                      : null,
                  value: _selectedTables.contains(t),
                  onChanged: (checked) {
                    setState(() {
                      if (checked == true) {
                        _selectedTables.add(t);
                      } else {
                        _selectedTables.remove(t);
                      }
                      _ensureInflationDefaults();
                    });
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStepKpisAndFilters(BuildContext context) {
    final theme = Theme.of(context);
    final tables = _selectedTables.toList();
    final allCols = _allSelectedColumns();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loadingSchema) const LinearProgressIndicator(),
        Row(
          children: [
            Text(
              'KPIs do Sumário (${_kpis.length})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            FilledButton.tonalIcon(
              onPressed: tables.isEmpty ? null : _addKpi,
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Adicionar KPI'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_kpis.isEmpty)
          Text(
            'Nenhum KPI customizado (o dashboard usará os KPIs padrão da tabela).',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          for (var i = 0; i < _kpis.length; i++)
            _buildKpiCard(i, tables),
        const Divider(height: 24),
        Text(
          'Colunas para Filtros (${_filterColumns.length})',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        if (allCols.isEmpty)
          Text(
            'Nenhuma coluna carregada para as tabelas selecionadas.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else ...[
          TextField(
            controller: _filterColSearchCtrl,
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search_rounded, size: 18),
              hintText: 'Filtrar colunas...',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final col in allCols.where((c) {
                final q = _filterColSearchCtrl.text.trim().toLowerCase();
                return q.isEmpty || c.toLowerCase().contains(q);
              }))
                FilterChip(
                  label: Text(
                    col,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                    ),
                  ),
                  selected: _filterColumns.contains(col),
                  onSelected: (checked) {
                    setState(() {
                      if (checked) {
                        _filterColumns.add(col);
                      } else {
                        _filterColumns.remove(col);
                        _defaultFilters.remove(col);
                      }
                    });
                  },
                ),
            ],
          ),
          if (_filterColumns.isNotEmpty) _buildDefaultFiltersSection(context),
        ],
      ],
    );
  }

  Widget _buildDefaultFiltersSection(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sorted = _filterColumns.toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(
          'Valores padrão dos filtros (opcional)',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: 4),
        Text(
          'Esses valores serão pré-selecionados automaticamente ao abrir o dashboard.',
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        for (final col in sorted) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _buildDefaultFilterDropdown(col),
          ),
        ],
      ],
    );
  }

  Widget _buildDefaultFilterDropdown(String col) {
    final tables = _selectedTables.toList();
    final current = _defaultFilters[col];
    final api = AnalyticsFastApiClient(authClient: widget.client);

    return ServerPaginatedFilterDropdown(
      key: ValueKey('def-flt-$col'),
      column: col,
      selectedValue: current,
      menuHeight: 300,
      loader: ({
        required String column,
        required String search,
        required int offset,
        required int limit,
      }) =>
          api.getMediaFilterOptions(
        tables: tables,
        column: column,
        search: search,
        offset: offset,
        limit: limit,
        analyticsConfig: {
          if (tables.isNotEmpty) 'primary_table': tables.first,
        },
      ),
      onChanged: (v) {
        setState(() {
          if (v == null || v.isEmpty) {
            _defaultFilters.remove(col);
          } else {
            _defaultFilters[col] = v;
          }
        });
      },
    );
  }

  Widget _buildKpiCard(int idx, List<String> tables) {
    final kpi = _kpis[idx];
    final cols = _columnsByTable[kpi.table] ?? const <String>[];
    if (cols.isNotEmpty && !cols.contains(kpi.column)) {
      kpi.column = cols.first;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: kpi.title,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Título do KPI',
                    ),
                    onChanged: (v) => kpi.title = v,
                  ),
                ),
                IconButton(
                  tooltip: 'Remover KPI',
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  onPressed: () => setState(() => _kpis.removeAt(idx)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('kpi-tbl-$idx-${kpi.table}'),
                    initialSelection:
                        tables.contains(kpi.table) ? kpi.table : tables.first,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Tabela'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final t in tables)
                        DropdownMenuEntry(value: t, label: t),
                    ],
                    onSelected: (v) {
                      if (v == null) return;
                      setState(() {
                        kpi.table = v;
                        final nextCols = _columnsByTable[v] ?? const [];
                        kpi.column = nextCols.isNotEmpty ? nextCols.first : '';
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('kpi-col-$idx-${kpi.table}-${kpi.column}'),
                    initialSelection: cols.contains(kpi.column) ? kpi.column : null,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Coluna'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final c in cols)
                        DropdownMenuEntry(value: c, label: c),
                    ],
                    onSelected: (v) => setState(() => kpi.column = v ?? ''),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('kpi-agg-$idx-${kpi.aggregation}'),
                    initialSelection: kpi.aggregation,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Agregação'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final a in _aggOptions)
                        DropdownMenuEntry(value: a.value, label: a.label),
                    ],
                    onSelected: (v) =>
                        setState(() => kpi.aggregation = v ?? 'SUM'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('kpi-fmt-$idx-${kpi.format}'),
                    initialSelection: kpi.format,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Formatação'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final f in _fmtOptions)
                        DropdownMenuEntry(value: f.value, label: f.label),
                    ],
                    onSelected: (v) =>
                        setState(() => kpi.format = v ?? 'currency'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInflationPairCard(
    String title,
    String subtitle,
    _InflationPairDraft pair,
    List<String> tables,
  ) {
    final safeTbl = tables.contains(pair.table)
        ? pair.table
        : (tables.isNotEmpty ? tables.first : '');
    final cols = _columnsByTable[safeTbl] ?? const <String>[];

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('inf-title-$title-${pair.title}'),
              initialValue: pair.title,
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Título do gráfico (opcional)',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => pair.title = v,
            ),
            const SizedBox(height: 8),
            if (tables.isNotEmpty)
              DropdownMenu<String>(
                key: ValueKey('inf-tbl-$title-$safeTbl'),
                initialSelection: safeTbl,
                expandedInsets: EdgeInsets.zero,
                enableSearch: true,
                enableFilter: true,
                requestFocusOnTap: true,
                label: const Text('Tabela'),
                inputDecorationTheme: const InputDecorationTheme(
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                dropdownMenuEntries: [
                  for (final t in tables)
                    DropdownMenuEntry(value: t, label: t),
                ],
                onSelected: (v) {
                  if (v == null) return;
                  setState(() {
                    pair.table = v;
                    final nextCols = _columnsByTable[v] ?? const [];
                    pair.dateColumn =
                        nextCols.isNotEmpty ? nextCols.first : '';
                    pair.valueColumn =
                        nextCols.isNotEmpty ? nextCols.first : '';
                  });
                },
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('inf-dt-$title-$safeTbl-${pair.dateColumn}'),
                    initialSelection:
                        cols.contains(pair.dateColumn) ? pair.dateColumn : null,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Coluna Data / Período'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final c in cols)
                        DropdownMenuEntry(value: c, label: c),
                    ],
                    onSelected: (v) =>
                        setState(() => pair.dateColumn = v ?? ''),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('inf-val-$title-$safeTbl-${pair.valueColumn}'),
                    initialSelection: cols.contains(pair.valueColumn)
                        ? pair.valueColumn
                        : null,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Coluna Valor / Preço'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final c in cols)
                        DropdownMenuEntry(value: c, label: c),
                    ],
                    onSelected: (v) =>
                        setState(() => pair.valueColumn = v ?? ''),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInflationExtraExpansion(
    String mode,
    String label,
    List<String> tables,
  ) {
    final extras = _inflationExtraCharts[mode] ?? const [];
    final pivotAggs = _aggOptions.where((a) => a.value != 'LAST').toList();

    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 8),
      childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      title: Text(
        'Gráficos complementares — $label (2)',
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      children: [
        for (var i = 0; i < extras.length; i++) ...[
          _buildSingleExtraInflationCard(mode, i, extras[i], tables, pivotAggs),
          if (i == 0) const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildSingleExtraInflationCard(
    String mode,
    int idx,
    _SummaryChartPairDraft item,
    List<String> tables,
    List<({String value, String label})> aggs,
  ) {
    final safeTbl = tables.contains(item.table)
        ? item.table
        : (tables.isNotEmpty ? tables.first : '');
    final cols = _columnsByTable[safeTbl] ?? const <String>[];
    final needsGroupCol =
        item.secondaryChartType == 'share' || item.secondaryChartType == 'top';

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: item.title,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Título',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => item.title = v,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('inf-ext-type-$mode-$idx-${item.secondaryChartType}'),
                    initialSelection: item.secondaryChartType,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: false,
                    enableFilter: false,
                    requestFocusOnTap: true,
                    label: const Text('Tipo'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: const [
                      DropdownMenuEntry(value: 'evolution', label: 'Evolução da métrica'),
                      DropdownMenuEntry(value: 'share', label: 'Share (%)'),
                      DropdownMenuEntry(value: 'top', label: 'Top N itens'),
                    ],
                    onSelected: (v) =>
                        setState(() => item.secondaryChartType = v ?? 'evolution'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (tables.isNotEmpty)
                  Expanded(
                    child: DropdownMenu<String>(
                      key: ValueKey('inf-ext-tbl-$mode-$idx-$safeTbl'),
                      initialSelection: safeTbl,
                      expandedInsets: EdgeInsets.zero,
                      enableSearch: true,
                      enableFilter: true,
                      requestFocusOnTap: true,
                      label: const Text('Tabela'),
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      dropdownMenuEntries: [
                        for (final t in tables)
                          DropdownMenuEntry(value: t, label: t),
                      ],
                      onSelected: (v) {
                        if (v == null) return;
                        setState(() {
                          item.table = v;
                          item.dateColumn = '';
                          item.metricColumn = '';
                          item.shareColumn = '';
                        });
                      },
                    ),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('inf-ext-date-$mode-$idx-$safeTbl-${item.dateColumn}'),
                    initialSelection:
                        cols.contains(item.dateColumn) ? item.dateColumn : null,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Data'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final c in cols)
                        DropdownMenuEntry(value: c, label: c),
                    ],
                    onSelected: (v) =>
                        setState(() => item.dateColumn = v ?? ''),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('inf-ext-met-$mode-$idx-$safeTbl-${item.metricColumn}'),
                    initialSelection: cols.contains(item.metricColumn)
                        ? item.metricColumn
                        : null,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Métrica'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final c in cols)
                        DropdownMenuEntry(value: c, label: c),
                    ],
                    onSelected: (v) =>
                        setState(() => item.metricColumn = v ?? ''),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('inf-ext-agg-$mode-$idx-${item.aggregation}'),
                    initialSelection: item.aggregation,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: false,
                    enableFilter: false,
                    requestFocusOnTap: true,
                    label: const Text('Agregação'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final a in aggs)
                        DropdownMenuEntry(value: a.value, label: a.label),
                    ],
                    onSelected: (v) =>
                        setState(() => item.aggregation = v ?? 'SUM'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('inf-ext-fmt-$mode-$idx-${item.format}'),
                    initialSelection: item.format,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: false,
                    enableFilter: false,
                    requestFocusOnTap: true,
                    label: const Text('Formato'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final f in _fmtOptions)
                        DropdownMenuEntry(value: f.value, label: f.label),
                    ],
                    onSelected: (v) =>
                        setState(() => item.format = v ?? 'float'),
                  ),
                ),
              ],
            ),
            if (needsGroupCol) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: DropdownMenu<String>(
                      key: ValueKey('inf-ext-grp-$mode-$idx-$safeTbl-${item.shareColumn}'),
                      initialSelection: cols.contains(item.shareColumn)
                          ? item.shareColumn
                          : null,
                      expandedInsets: EdgeInsets.zero,
                      enableSearch: true,
                      enableFilter: true,
                      requestFocusOnTap: true,
                      label: const Text('Coluna de Agrupamento'),
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      dropdownMenuEntries: [
                        for (final c in cols)
                          DropdownMenuEntry(value: c, label: c),
                      ],
                      onSelected: (v) =>
                          setState(() => item.shareColumn = v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 1,
                    child: DropdownMenu<int>(
                      key: ValueKey('inf-ext-topn-$mode-$idx-${item.topN}'),
                      initialSelection: item.topN,
                      expandedInsets: EdgeInsets.zero,
                      enableSearch: false,
                      enableFilter: false,
                      requestFocusOnTap: true,
                      label: const Text('Top N'),
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      dropdownMenuEntries: const [
                        DropdownMenuEntry(value: 5, label: 'Top 5'),
                        DropdownMenuEntry(value: 6, label: 'Top 6'),
                        DropdownMenuEntry(value: 8, label: 'Top 8'),
                        DropdownMenuEntry(value: 10, label: 'Top 10'),
                        DropdownMenuEntry(value: 12, label: 'Top 12'),
                        DropdownMenuEntry(value: 15, label: 'Top 15'),
                      ],
                      onSelected: (v) => setState(() => item.topN = v ?? 6),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStepInflation() {
    final tables = _selectedTables.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInflationPairCard(
          'Inflação YTD (Year-to-Date)',
          'Par de colunas usado no cálculo acumulado no ano.',
          _ytdPair,
          tables,
        ),
        _buildInflationExtraExpansion('ytd', 'YTD', tables),
        const SizedBox(height: 8),
        _buildInflationPairCard(
          'Inflação YoY (Year-over-Year)',
          'Par de colunas usado na comparação com o mesmo período do ano anterior.',
          _yoyPair,
          tables,
        ),
        _buildInflationExtraExpansion('yoy', 'YoY', tables),
        const SizedBox(height: 8),
        _buildInflationPairCard(
          'Inflação MoM (Month-over-Month)',
          'Par de colunas usado na variação mês contra mês.',
          _momPair,
          tables,
        ),
        _buildInflationExtraExpansion('mom', 'MoM', tables),
      ],
    );
  }

  void _moveItem<T>(List<T> list, int from, int to) {
    if (to < 0 || to >= list.length || from == to) return;
    final item = list.removeAt(from);
    list.insert(to, item);
  }

  Widget _buildOrderedFieldSelector({
    required String title,
    required String searchHint,
    required TextEditingController searchController,
    required List<String> allColumns,
    required List<String> selectedOrder,
  }) {
    final cs = Theme.of(context).colorScheme;
    final q = searchController.text.trim().toLowerCase();
    final filtered = allColumns.where(
      (c) => q.isEmpty || c.toLowerCase().contains(q),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$title (${selectedOrder.length})',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        if (selectedOrder.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.6),
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                for (var i = 0; i < selectedOrder.length; i++)
                  Row(
                    key: ValueKey('ord-$title-${selectedOrder[i]}'),
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '${i + 1}.',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: cs.primary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          selectedOrder[i],
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Mover para cima',
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        onPressed: i == 0
                            ? null
                            : () => setState(
                                  () => _moveItem(selectedOrder, i, i - 1),
                                ),
                        icon: const Icon(Icons.arrow_upward_rounded),
                      ),
                      IconButton(
                        tooltip: 'Mover para baixo',
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        onPressed: i == selectedOrder.length - 1
                            ? null
                            : () => setState(
                                  () => _moveItem(selectedOrder, i, i + 1),
                                ),
                        icon: const Icon(Icons.arrow_downward_rounded),
                      ),
                      IconButton(
                        tooltip: 'Remover',
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        onPressed: () =>
                            setState(() => selectedOrder.removeAt(i)),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
        TextField(
          controller: searchController,
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded, size: 18),
            hintText: searchHint,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final c in filtered)
              FilterChip(
                label: Text(
                  c,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                ),
                selected: selectedOrder.contains(c),
                onSelected: (checked) {
                  setState(() {
                    if (checked) {
                      if (!selectedOrder.contains(c)) selectedOrder.add(c);
                    } else {
                      selectedOrder.remove(c);
                    }
                  });
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildStepSummaryCharts() {
    final tables = _selectedTables.toList();
    final pivotAggs = _aggOptions.where((a) => a.value != 'LAST').toList();
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Configure até 2 pares de gráficos para a aba Sumário (grade 2×2): cada par exibe a evolução temporal da métrica e o share (%) pelos itens da coluna escolhida.',
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < _summaryChartPairs.length; i++) ...[
          _buildSummaryPairCard(i, tables, pivotAggs),
          if (i == 0) const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildSummaryPairCard(
    int idx,
    List<String> tables,
    List<({String value, String label})> aggs,
  ) {
    final pair = _summaryChartPairs[idx];
    final safeTbl = tables.contains(pair.table)
        ? pair.table
        : (tables.isNotEmpty ? tables.first : '');
    final cols = _columnsByTable[safeTbl] ?? const <String>[];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Par ${idx + 1} (Evolução + Share %)',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: pair.title,
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Título do par',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => pair.title = v,
            ),
            const SizedBox(height: 8),
            if (tables.isNotEmpty)
              DropdownMenu<String>(
                key: ValueKey('sum-tbl-$idx-$safeTbl'),
                initialSelection: safeTbl,
                expandedInsets: EdgeInsets.zero,
                enableSearch: true,
                enableFilter: true,
                requestFocusOnTap: true,
                label: const Text('Tabela'),
                inputDecorationTheme: const InputDecorationTheme(
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                dropdownMenuEntries: [
                  for (final t in tables) DropdownMenuEntry(value: t, label: t),
                ],
                onSelected: (v) {
                  if (v == null) return;
                  setState(() {
                    pair.table = v;
                    pair.dateColumn = '';
                    pair.metricColumn = '';
                    pair.shareColumn = '';
                  });
                },
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('sum-date-$idx-$safeTbl-${pair.dateColumn}'),
                    initialSelection: cols.contains(pair.dateColumn)
                        ? pair.dateColumn
                        : null,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Coluna de Data'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final c in cols)
                        DropdownMenuEntry(value: c, label: c),
                    ],
                    onSelected: (v) =>
                        setState(() => pair.dateColumn = v ?? ''),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('sum-met-$idx-$safeTbl-${pair.metricColumn}'),
                    initialSelection: cols.contains(pair.metricColumn)
                        ? pair.metricColumn
                        : null,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Métrica'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final c in cols)
                        DropdownMenuEntry(value: c, label: c),
                    ],
                    onSelected: (v) =>
                        setState(() => pair.metricColumn = v ?? ''),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('sum-agg-$idx-${pair.aggregation}'),
                    initialSelection: pair.aggregation,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Agregação'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final a in aggs)
                        DropdownMenuEntry(value: a.value, label: a.label),
                    ],
                    onSelected: (v) =>
                        setState(() => pair.aggregation = v ?? 'SUM'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('sum-fmt-$idx-${pair.format}'),
                    initialSelection: pair.format,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: false,
                    enableFilter: false,
                    requestFocusOnTap: true,
                    label: const Text('Formato'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final f in _fmtOptions)
                        DropdownMenuEntry(value: f.value, label: f.label),
                    ],
                    onSelected: (v) =>
                        setState(() => pair.format = v ?? 'float'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('sum-shr-$idx-$safeTbl-${pair.shareColumn}'),
                    initialSelection: cols.contains(pair.shareColumn)
                        ? pair.shareColumn
                        : null,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: true,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Coluna de Agrupamento'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: [
                      for (final c in cols)
                        DropdownMenuEntry(value: c, label: c),
                    ],
                    onSelected: (v) =>
                        setState(() => pair.shareColumn = v ?? ''),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: DropdownMenu<String>(
                    key: ValueKey('sum-type-$idx-${pair.secondaryChartType}'),
                    initialSelection: pair.secondaryChartType,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: false,
                    enableFilter: false,
                    requestFocusOnTap: true,
                    label: const Text('Tipo do 2º gráfico'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: const [
                      DropdownMenuEntry(
                        value: 'share',
                        label: 'Share ao longo do tempo (%)',
                      ),
                      DropdownMenuEntry(
                        value: 'top',
                        label: 'Top itens pela métrica',
                      ),
                    ],
                    onSelected: (v) => setState(
                      () => pair.secondaryChartType = v ?? 'share',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 1,
                  child: DropdownMenu<int>(
                    key: ValueKey('sum-topn-$idx-${pair.topN}'),
                    initialSelection: pair.topN,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: false,
                    enableFilter: false,
                    requestFocusOnTap: true,
                    label: const Text('Top N'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: const [
                      DropdownMenuEntry(value: 5, label: 'Top 5'),
                      DropdownMenuEntry(value: 6, label: 'Top 6'),
                      DropdownMenuEntry(value: 8, label: 'Top 8'),
                      DropdownMenuEntry(value: 10, label: 'Top 10'),
                      DropdownMenuEntry(value: 12, label: 'Top 12'),
                      DropdownMenuEntry(value: 15, label: 'Top 15'),
                    ],
                    onSelected: (v) =>
                        setState(() => pair.topN = v ?? 6),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepVolumeGrid() {
    final tables = _selectedTables.toList();
    final pivotAggs = _aggOptions.where((a) => a.value != 'LAST').toList();
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Configure até 6 itens para a aba Volume (exclusiva do cliente): evolução, share, top ou Perspective Viewer.',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: _volumeGrid.length >= 6
                  ? null
                  : () {
                      setState(() {
                        _volumeGrid.add(
                          _SummaryChartPairDraft(
                            title: 'Volume ${_volumeGrid.length + 1}',
                            table: tables.isNotEmpty ? tables.first : '',
                            secondaryChartType: 'evolution',
                          ),
                        );
                      });
                    },
              icon: const Icon(Icons.add_rounded, size: 16),
              label: Text('Adicionar (${_volumeGrid.length}/6)'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_volumeGrid.isEmpty)
          Text(
            'Nenhum item adicionado.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          )
        else
          for (var i = 0; i < _volumeGrid.length; i++) ...[
            _buildVolumeGridCard(i, _volumeGrid[i], tables, pivotAggs),
            if (i < _volumeGrid.length - 1) const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _buildVolumeGridCard(
    int idx,
    _SummaryChartPairDraft item,
    List<String> tables,
    List<({String value, String label})> aggs,
  ) {
    final safeTbl = tables.contains(item.table)
        ? item.table
        : (tables.isNotEmpty ? tables.first : '');
    final cols = _columnsByTable[safeTbl] ?? const <String>[];
    final isPerspective = item.secondaryChartType == 'perspective';
    final needsGroup =
        item.secondaryChartType == 'share' || item.secondaryChartType == 'top';

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Slot ${idx + 1}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Remover slot',
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  onPressed: () => setState(() => _volumeGrid.removeAt(idx)),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('vol-title-$idx-${item.title}'),
                    initialValue: item.title,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Título',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => item.title = v,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<String>(
                    key: ValueKey('vol-type-$idx-${item.secondaryChartType}'),
                    initialSelection: item.secondaryChartType,
                    expandedInsets: EdgeInsets.zero,
                    enableSearch: false,
                    enableFilter: false,
                    requestFocusOnTap: true,
                    label: const Text('Tipo'),
                    inputDecorationTheme: const InputDecorationTheme(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    dropdownMenuEntries: const [
                      DropdownMenuEntry(
                        value: 'evolution',
                        label: 'Evolução da métrica',
                      ),
                      DropdownMenuEntry(value: 'share', label: 'Share (%)'),
                      DropdownMenuEntry(value: 'top', label: 'Top N itens'),
                      DropdownMenuEntry(
                        value: 'perspective',
                        label: 'Perspective Viewer',
                      ),
                    ],
                    onSelected: (v) => setState(
                      () => item.secondaryChartType = v ?? 'evolution',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (tables.isNotEmpty)
              DropdownMenu<String>(
                key: ValueKey('vol-tbl-$idx-$safeTbl'),
                initialSelection: safeTbl,
                expandedInsets: EdgeInsets.zero,
                enableSearch: true,
                enableFilter: true,
                requestFocusOnTap: true,
                label: const Text('Tabela'),
                inputDecorationTheme: const InputDecorationTheme(
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                dropdownMenuEntries: [
                  for (final t in tables) DropdownMenuEntry(value: t, label: t),
                ],
                onSelected: (v) {
                  if (v == null) return;
                  setState(() {
                    item.table = v;
                    item.dateColumn = '';
                    item.metricColumn = '';
                    item.shareColumn = '';
                  });
                },
              ),
            if (!isPerspective) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownMenu<String>(
                      key: ValueKey('vol-date-$idx-$safeTbl-${item.dateColumn}'),
                      initialSelection:
                          cols.contains(item.dateColumn) ? item.dateColumn : null,
                      expandedInsets: EdgeInsets.zero,
                      enableSearch: true,
                      enableFilter: true,
                      requestFocusOnTap: true,
                      label: const Text('Data'),
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      dropdownMenuEntries: [
                        for (final c in cols)
                          DropdownMenuEntry(value: c, label: c),
                      ],
                      onSelected: (v) =>
                          setState(() => item.dateColumn = v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownMenu<String>(
                      key: ValueKey('vol-met-$idx-$safeTbl-${item.metricColumn}'),
                      initialSelection: cols.contains(item.metricColumn)
                          ? item.metricColumn
                          : null,
                      expandedInsets: EdgeInsets.zero,
                      enableSearch: true,
                      enableFilter: true,
                      requestFocusOnTap: true,
                      label: const Text('Métrica'),
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      dropdownMenuEntries: [
                        for (final c in cols)
                          DropdownMenuEntry(value: c, label: c),
                      ],
                      onSelected: (v) =>
                          setState(() => item.metricColumn = v ?? ''),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownMenu<String>(
                      key: ValueKey('vol-agg-$idx-${item.aggregation}'),
                      initialSelection: item.aggregation,
                      expandedInsets: EdgeInsets.zero,
                      enableSearch: false,
                      enableFilter: false,
                      requestFocusOnTap: true,
                      label: const Text('Agregação'),
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      dropdownMenuEntries: [
                        for (final a in aggs)
                          DropdownMenuEntry(value: a.value, label: a.label),
                      ],
                      onSelected: (v) =>
                          setState(() => item.aggregation = v ?? 'SUM'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownMenu<String>(
                      key: ValueKey('vol-fmt-$idx-${item.format}'),
                      initialSelection: item.format,
                      expandedInsets: EdgeInsets.zero,
                      enableSearch: false,
                      enableFilter: false,
                      requestFocusOnTap: true,
                      label: const Text('Formato'),
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      dropdownMenuEntries: [
                        for (final f in _fmtOptions)
                          DropdownMenuEntry(value: f.value, label: f.label),
                      ],
                      onSelected: (v) =>
                          setState(() => item.format = v ?? 'float'),
                    ),
                  ),
                  if (needsGroup) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownMenu<String>(
                        key: ValueKey('vol-grp-$idx-$safeTbl-${item.shareColumn}'),
                        initialSelection: cols.contains(item.shareColumn)
                            ? item.shareColumn
                            : null,
                        expandedInsets: EdgeInsets.zero,
                        enableSearch: true,
                        enableFilter: true,
                        requestFocusOnTap: true,
                        label: const Text('Agrupamento'),
                        inputDecorationTheme: const InputDecorationTheme(
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        dropdownMenuEntries: [
                          for (final c in cols)
                            DropdownMenuEntry(value: c, label: c),
                        ],
                        onSelected: (v) =>
                            setState(() => item.shareColumn = v ?? ''),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStepPivot() {
    final tables = _selectedTables.toList();
    final safeTbl = tables.contains(_pivotTable)
        ? _pivotTable
        : (tables.isNotEmpty ? tables.first : '');
    final cols = _columnsByTable[safeTbl] ?? const <String>[];
    final pivotAggs = _aggOptions.where((a) => a.value != 'LAST').toList();
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tables.isNotEmpty)
          DropdownMenu<String>(
            key: ValueKey('piv-tbl-$safeTbl'),
            initialSelection: safeTbl,
            expandedInsets: EdgeInsets.zero,
            enableSearch: true,
            enableFilter: true,
            requestFocusOnTap: true,
            label: const Text('Tabela da Pivot'),
            inputDecorationTheme: const InputDecorationTheme(
              isDense: true,
              border: OutlineInputBorder(),
            ),
            dropdownMenuEntries: [
              for (final t in tables) DropdownMenuEntry(value: t, label: t),
            ],
            onSelected: (v) {
              if (v == null) return;
              setState(() {
                _pivotTable = v;
                _pivotRowFields.clear();
                _pivotColumnFields.clear();
                _pivotValues.clear();
                final nextCols = _columnsByTable[v] ?? const [];
                if (nextCols.isNotEmpty) {
                  _pivotValues.add(
                    _PivotValueDraft(column: nextCols.first, aggregation: 'SUM'),
                  );
                }
              });
            },
          ),
        const SizedBox(height: 12),
        _buildOrderedFieldSelector(
          title: 'Linhas da Pivot (group_by • ordem importa)',
          searchHint: 'Filtrar colunas para linhas...',
          searchController: _pivotRowSearchCtrl,
          allColumns: cols,
          selectedOrder: _pivotRowFields,
        ),
        const SizedBox(height: 14),
        const Divider(),
        const SizedBox(height: 8),
        _buildOrderedFieldSelector(
          title: 'Colunas da Pivot (split_by • ordem importa)',
          searchHint: 'Filtrar colunas para split...',
          searchController: _pivotColSearchCtrl,
          allColumns: cols,
          selectedOrder: _pivotColumnFields,
        ),
        const SizedBox(height: 14),
        const Divider(),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                'Valores / Métricas (${_pivotValues.length})',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: cols.isEmpty
                  ? null
                  : () {
                      final nextCol = cols.firstWhere(
                        (c) => !_pivotValues.any((v) => v.column == c),
                        orElse: () => cols.first,
                      );
                      setState(
                        () => _pivotValues.add(
                          _PivotValueDraft(column: nextCol, aggregation: 'SUM'),
                        ),
                      );
                    },
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Adicionar valor'),
            ),
          ],
        ),
        if (_pivotValues.isEmpty)
          Text(
            'Nenhum valor selecionado. Adicione pelo menos uma métrica.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          )
        else
          for (var i = 0; i < _pivotValues.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                key: ValueKey('piv-val-row-$safeTbl-$i-${_pivotValues[i].column}'),
                children: [
                  SizedBox(
                    width: 22,
                    child: Text(
                      '${i + 1}.',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: cs.primary,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: DropdownMenu<String>(
                      key: ValueKey(
                        'piv-val-$safeTbl-$i-${_pivotValues[i].column}',
                      ),
                      initialSelection: cols.contains(_pivotValues[i].column)
                          ? _pivotValues[i].column
                          : null,
                      expandedInsets: EdgeInsets.zero,
                      enableSearch: true,
                      enableFilter: true,
                      requestFocusOnTap: true,
                      label: const Text('Coluna'),
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      dropdownMenuEntries: [
                        for (final c in cols)
                          DropdownMenuEntry(value: c, label: c),
                      ],
                      onSelected: (v) => setState(
                        () => _pivotValues[i].column = v ?? '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: DropdownMenu<String>(
                      key: ValueKey(
                        'piv-agg-$i-${_pivotValues[i].aggregation}',
                      ),
                      initialSelection: _pivotValues[i].aggregation,
                      expandedInsets: EdgeInsets.zero,
                      enableSearch: true,
                      enableFilter: true,
                      requestFocusOnTap: true,
                      label: const Text('Agregação'),
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      dropdownMenuEntries: [
                        for (final a in pivotAggs)
                          DropdownMenuEntry(value: a.value, label: a.label),
                      ],
                      onSelected: (v) => setState(
                        () => _pivotValues[i].aggregation = v ?? 'SUM',
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: DropdownMenu<String>(
                      key: ValueKey(
                        'piv-fmt-$i-${_pivotValues[i].format}',
                      ),
                      initialSelection: _pivotValues[i].format,
                      expandedInsets: EdgeInsets.zero,
                      enableSearch: false,
                      enableFilter: false,
                      requestFocusOnTap: true,
                      label: const Text('Formato'),
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      dropdownMenuEntries: [
                        for (final f in _fmtOptions)
                          DropdownMenuEntry(value: f.value, label: f.label),
                      ],
                      onSelected: (v) => setState(
                        () => _pivotValues[i].format = v ?? 'float',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Mover para cima',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    onPressed: i == 0
                        ? null
                        : () => setState(
                              () => _moveItem(_pivotValues, i, i - 1),
                            ),
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                  IconButton(
                    tooltip: 'Mover para baixo',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    onPressed: i == _pivotValues.length - 1
                        ? null
                        : () => setState(
                              () => _moveItem(_pivotValues, i, i + 1),
                            ),
                    icon: const Icon(Icons.arrow_downward_rounded),
                  ),
                  IconButton(
                    tooltip: 'Remover valor',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    onPressed: () =>
                        setState(() => _pivotValues.removeAt(i)),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final steps = [
      Step(
        title: const Text('Identificação'),
        isActive: _step >= 0,
        state: _step > 0 ? StepState.complete : StepState.indexed,
        content: _isLink
            ? _buildStepClientLinkIdentification(context)
            : _buildStepIdentification(context),
      ),
      Step(
        title: const Text('Tabelas DuckDB'),
        isActive: _step >= 1,
        state: _step > 1 ? StepState.complete : StepState.indexed,
        content: _buildStepTables(context),
      ),
      Step(
        title: const Text('KPIs & Filtros'),
        isActive: _step >= 2,
        state: _step > 2 ? StepState.complete : StepState.indexed,
        content: _buildStepKpisAndFilters(context),
      ),
      Step(
        title: const Text('Pares de Inflação (YTD / YoY / MoM)'),
        isActive: _step >= 3,
        state: _step > 3 ? StepState.complete : StepState.indexed,
        content: _buildStepInflation(),
      ),
      Step(
        title: const Text('Gráficos do Sumário (2×2)'),
        isActive: _step >= 4,
        state: _step > 4 ? StepState.complete : StepState.indexed,
        content: _buildStepSummaryCharts(),
      ),
      if (_isLink)
        Step(
          title: const Text('Aba Volume (até 6 itens)'),
          isActive: _step >= 5,
          state: _step > 5 ? StepState.complete : StepState.indexed,
          content: _buildStepVolumeGrid(),
        ),
      Step(
        title: const Text('Pivot Flat (Explorador)'),
        isActive: _step >= (_isLink ? 6 : 5),
        content: _buildStepPivot(),
      ),
    ];

    return AlertDialog(
      title: Text(
        _isLink
            ? (_isEdit
                ? 'Editar Vínculo Cliente ↔ Mídia'
                : 'Novo Vínculo Cliente ↔ Mídia')
            : (_isEdit ? 'Editar Meio de Mídia' : 'Novo Meio de Mídia'),
      ),
      content: SizedBox(
        width: 680,
        height: 560,
        child: Stepper(
          type: StepperType.vertical,
          currentStep: _step,
          onStepTapped: (i) {
            setState(() => _step = i);
            if (i >= 2) _ensureInflationDefaults();
          },
          onStepContinue: () {
            if (_step < steps.length - 1) {
              setState(() {
                _step++;
                if (_step >= 2) _ensureInflationDefaults();
              });
            } else {
              _save();
            }
          },
          onStepCancel: () {
            if (_step > 0) {
              setState(() => _step--);
            } else {
              Navigator.of(context).pop(false);
            }
          },
          controlsBuilder: (ctx, details) {
            final isLast = _step == steps.length - 1;
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  FilledButton.icon(
                    onPressed: _saving ? null : details.onStepContinue,
                    icon: Icon(
                      isLast ? Icons.save_rounded : Icons.arrow_forward_rounded,
                      size: 16,
                    ),
                    label: Text(isLast ? 'Salvar' : 'Próximo'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _saving ? null : details.onStepCancel,
                    child: Text(_step == 0 ? 'Cancelar' : 'Voltar'),
                  ),
                ],
              ),
            );
          },
          steps: steps,
        ),
      ),
    );
  }
}

