import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';

/// Displays raw table data inside [PerspectiveViewerWidget] with the pivot
/// configuration from `analytics_config.pivot` applied directly in Perspective
/// (Datagrid `flat` mode) — no backend pivot calculation required.
class MediaFlatPivotView extends StatefulWidget {
  const MediaFlatPivotView({
    super.key,
    required this.apiClient,
    required this.channelCode,
    required this.tables,
    this.analyticsConfig,
    this.initialRows,
    this.rowLimit = 10000,
    this.startDate,
    this.endDate,
    this.search,
    this.category,
    this.dynamicFilters,
  });

  final AnalyticsFastApiClient apiClient;
  final String channelCode;
  final List<String> tables;
  final Map<String, Object?>? analyticsConfig;
  final List<Map<String, Object?>>? initialRows;
  final int rowLimit;
  final String? startDate;
  final String? endDate;
  final String? search;
  final String? category;
  final Map<String, Object?>? dynamicFilters;

  @override
  State<MediaFlatPivotView> createState() => _MediaFlatPivotViewState();
}

class _MediaFlatPivotViewState extends State<MediaFlatPivotView> {
  final PerspectiveController _controller = PerspectiveController();
  bool _loading = false;
  bool _exporting = false;
  String? _error;
  Uint8List? _arrowBytes;
  List<String> _availableColumns = const [];
  String _loadedTable = '';
  String _loadedFilterKey = '';

  static final RegExp _safeIdent = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  Map<String, Object?> get _pivotCfg {
    final raw = widget.analyticsConfig?['pivot'];
    if (raw is Map) return raw.cast<String, Object?>();
    return const {};
  }

  String _resolveTableName() {
    final configured = '${_pivotCfg['table'] ?? ''}'.trim();
    if (configured.isNotEmpty) return configured;
    for (final t in widget.tables) {
      final clean = t.trim();
      if (clean.isNotEmpty) return clean;
    }
    return '';
  }

  String _mapAgg(String? raw) {
    switch ((raw ?? 'SUM').trim().toUpperCase()) {
      case 'AVG':
      case 'MEAN':
        return 'avg';
      case 'COUNT':
        return 'count';
      case 'MIN':
        return 'min';
      case 'MAX':
        return 'max';
      default:
        return 'sum';
    }
  }

  List<String> _extractRowFields(Map<String, Object?> cfg) {
    final out = <String>[];
    for (final e in ((cfg['row_fields'] as List?) ?? const [])) {
      final s = e.toString().trim();
      if (s.isNotEmpty && !out.contains(s)) out.add(s);
    }
    return out;
  }

  List<String> _extractColFields(Map<String, Object?> cfg) {
    final out = <String>[];
    final raw = cfg['column_fields'];
    if (raw is List && raw.isNotEmpty) {
      for (final e in raw) {
        final s = e.toString().trim();
        if (s.isNotEmpty && !out.contains(s)) out.add(s);
      }
      return out;
    }
    final legacy = '${cfg['column_field'] ?? ''}'.trim();
    if (legacy.isNotEmpty) out.add(legacy);
    return out;
  }

  List<({String column, String aggregation, String format})>
      _extractValueFields(
    Map<String, Object?> cfg,
  ) {
    final out = <({String column, String aggregation, String format})>[];
    final raw = cfg['value_fields'];
    if (raw is List && raw.isNotEmpty) {
      for (final item in raw.whereType<Map>()) {
        final col = '${item['column'] ?? ''}'.trim();
        final agg = '${item['aggregation'] ?? 'SUM'}'.trim().toUpperCase();
        final fmt = '${item['format'] ?? 'float'}'.trim().toLowerCase();
        if (col.isNotEmpty) {
          out.add((column: col, aggregation: agg, format: fmt));
        }
      }
      return out;
    }
    final legacyCol = '${cfg['value_field'] ?? ''}'.trim();
    final legacyAgg = '${cfg['aggregation'] ?? 'SUM'}'.trim().toUpperCase();
    final legacyFmt = '${cfg['format'] ?? 'float'}'.trim().toLowerCase();
    if (legacyCol.isNotEmpty) {
      out.add((column: legacyCol, aggregation: legacyAgg, format: legacyFmt));
    }
    return out;
  }

  Map<String, Object?> _perspectiveNumberFormat(String fmt) {
    switch (fmt) {
      case 'currency':
        return {
          'number_format': {
            'style': 'currency',
            'currency': 'BRL',
            'minimumFractionDigits': 2,
            'maximumFractionDigits': 2,
          },
        };
      case 'percent':
        return {
          'number_format': {
            'minimumFractionDigits': 2,
            'maximumFractionDigits': 2,
          },
        };
      case 'integer':
        return {
          'number_format': {
            'minimumFractionDigits': 0,
            'maximumFractionDigits': 0,
          },
        };
      default:
        return {
          'number_format': {
            'minimumFractionDigits': 2,
            'maximumFractionDigits': 2,
          },
        };
    }
  }

  Map<String, Object?> _buildPerspectiveConfig(String tableName) {
    final cfg = _pivotCfg;
    final rowFields = _extractRowFields(cfg);
    final colFields = _extractColFields(cfg);
    final valueFields = _extractValueFields(cfg);

    final availableCols = _availableColumns.toSet();

    // Preserve exact configured order for rows, columns, and values
    final validRows = availableCols.isEmpty
        ? rowFields
        : rowFields.where(availableCols.contains).toList();
    final validCols = colFields
        .where(
          (c) =>
              !validRows.contains(c) &&
              (availableCols.isEmpty || availableCols.contains(c)),
        )
        .toList();
    final validValues = valueFields
        .where((v) => availableCols.isEmpty || availableCols.contains(v.column))
        .toList();

    final pConfig = <String, Object?>{
      'plugin': 'Datagrid',
      'group_rollup_mode': 'flat',
      'split_rollup_mode': 'flat',
    };

    if (validRows.isNotEmpty) {
      pConfig['group_by'] = validRows;
    }
    if (validCols.isNotEmpty) {
      pConfig['split_by'] = validCols;
    }
    if (validValues.isNotEmpty) {
      final colOrder = <String>[];
      final aggMap = <String, String>{};
      final colsConfig = <String, Object?>{};
      for (final v in validValues) {
        if (!colOrder.contains(v.column)) {
          colOrder.add(v.column);
        }
        aggMap[v.column] = _mapAgg(v.aggregation);
        colsConfig[v.column] = _perspectiveNumberFormat(v.format);
      }
      pConfig['columns'] = colOrder;
      pConfig['aggregates'] = aggMap;
      pConfig['columns_config'] = colsConfig;
    }

    return pConfig;
  }

  String _buildFilterKey() => jsonEncode({
        'startDate': widget.startDate ?? '',
        'endDate': widget.endDate ?? '',
        'search': (widget.search ?? '').trim(),
        'category': widget.category ?? '',
        'dynamicFilters': widget.dynamicFilters ?? const <String, Object?>{},
      });

  @override
  void initState() {
    super.initState();
    _loadRows();
  }

  @override
  void didUpdateWidget(covariant MediaFlatPivotView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newTable = _resolveTableName();
    final newFilterKey = _buildFilterKey();
    if (oldWidget.channelCode != widget.channelCode ||
        newTable != _loadedTable ||
        newFilterKey != _loadedFilterKey) {
      _loadRows();
    }
  }

  Future<void> _loadRows() async {
    final tableName = _resolveTableName();
    if (tableName.isEmpty) {
      setState(() {
        _error = null;
        _arrowBytes = null;
        _availableColumns = const [];
      });
      return;
    }
    if (!_safeIdent.hasMatch(tableName)) {
      setState(() {
        _error = 'Nome de tabela inválido: $tableName';
        _arrowBytes = null;
        _availableColumns = const [];
      });
      return;
    }

    final filterKey = _buildFilterKey();
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await widget.apiClient.getMediaPivotArrow(
        channelCode: widget.channelCode,
        tables: widget.tables,
        startDate: widget.startDate,
        endDate: widget.endDate,
        search: widget.search,
        category: widget.category,
        analyticsConfig: widget.analyticsConfig,
        dynamicFilters: widget.dynamicFilters,
      );
      if (!mounted) return;
      setState(() {
        _arrowBytes = result.bytes.isEmpty ? null : result.bytes;
        _availableColumns = result.columns;
        _loadedTable = result.table.isNotEmpty ? result.table : tableName;
        _loadedFilterKey = filterKey;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = AppMessaging.extractMessage(e);
        _arrowBytes = null;
        _availableColumns = const [];
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _exportCsv() async {
    setState(() => _exporting = true);
    try {
      final bytes = await widget.apiClient.exportMediaCsv(
        channelCode: widget.channelCode,
        tables: widget.tables,
        startDate: widget.startDate,
        endDate: widget.endDate,
        search: widget.search,
        category: widget.category,
        analyticsConfig: widget.analyticsConfig,
        dynamicFilters: widget.dynamicFilters,
      );
      if (!mounted) return;
      final blob = web.Blob(
        [bytes.toJS].toJS,
        web.BlobPropertyBag(type: 'text/csv;charset=utf-8'),
      );
      final url = web.URL.createObjectURL(blob);
      final anchor = web.HTMLAnchorElement()
        ..href = url
        ..download = 'dados_${widget.channelCode}.csv';
      anchor.click();
      web.URL.revokeObjectURL(url);
      AppMessaging.show(
        context,
        'Exportação CSV concluída.',
        severity: AppMessageSeverity.success,
      );
    } catch (e) {
      if (mounted) AppMessaging.showError(context, e);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportExcel() async {
    setState(() => _exporting = true);
    try {
      final bytes = await widget.apiClient.exportMediaExcel(
        channelCode: widget.channelCode,
        tables: widget.tables,
        startDate: widget.startDate,
        endDate: widget.endDate,
        search: widget.search,
        category: widget.category,
        analyticsConfig: widget.analyticsConfig,
        dynamicFilters: widget.dynamicFilters,
      );
      if (!mounted) return;
      final blob = web.Blob(
        [bytes.toJS].toJS,
        web.BlobPropertyBag(
          type:
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ),
      );
      final url = web.URL.createObjectURL(blob);
      final anchor = web.HTMLAnchorElement()
        ..href = url
        ..download = 'dashboard_${widget.channelCode}.xlsx';
      anchor.click();
      web.URL.revokeObjectURL(url);
      AppMessaging.show(
        context,
        'Exportação Excel (.xlsx) concluída com todas as abas e dados.',
        severity: AppMessageSeverity.success,
      );
    } catch (e) {
      if (mounted) AppMessaging.showError(context, e);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tableName = _resolveTableName();
    final cfg = _pivotCfg;
    final rowFields = _extractRowFields(cfg);
    final colFields = _extractColFields(cfg);
    final valueFields = _extractValueFields(cfg);

    final summaryParts = <String>[
      if (tableName.isNotEmpty) tableName,
      if (valueFields.isNotEmpty)
        valueFields.map((v) => '${v.aggregation}(${v.column})').join(', '),
      if (rowFields.isNotEmpty) 'linhas: ${rowFields.join(" → ")}',
      if (colFields.isNotEmpty) 'colunas: ${colFields.join(" → ")}',
      if (_arrowBytes != null)
        'Arrow IPC (${(_arrowBytes!.lengthInBytes / 1024).toStringAsFixed(1)} KB)',
    ];

    final pConfig = _buildPerspectiveConfig(tableName);
    final viewerKey =
        'pv-pivot-${widget.channelCode}-$tableName-${jsonEncode(pConfig)}-${_arrowBytes?.lengthInBytes ?? 0}-$_loadedFilterKey';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Chip(
              avatar: const Icon(Icons.table_chart_outlined, size: 14),
              label: Text(
                summaryParts.join(' • '),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
              ),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Recarregar dados',
              onPressed: _loading ? null : _loadRows,
              icon: const Icon(Icons.refresh_rounded, size: 18),
            ),
            OutlinedButton.icon(
              onPressed: _exporting || _arrowBytes == null
                  ? null
                  : () => _exportCsv(),
              icon: const Icon(Icons.download_rounded, size: 16),
              label: const Text('Exportar CSV (dados)'),
            ),
            OutlinedButton.icon(
              onPressed: _exporting || _arrowBytes == null
                  ? null
                  : () => _exportExcel(),
              icon: _exporting
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.grid_on_rounded, size: 16),
              label: const Text('Exportar Excel (.xlsx)'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Text(
                        _error!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.error,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : _arrowBytes == null
                      ? Center(
                          child: Text(
                            'Nenhum dado encontrado para a tabela "$tableName".',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        )
                      : PerspectiveViewerWidget(
                          key: ValueKey(viewerKey),
                          controller: _controller,
                          data: _arrowBytes!,
                          showFilterBar: true,
                          config: pConfig,
                        ),
        ),
      ],
    );
  }
}
