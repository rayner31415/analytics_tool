import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/widgets/echarts_view.dart';
import '../../../core/widgets/kpi_number_formatter.dart';

import '../../../core/l10n/app_localizations.dart';
class KpiCardConfig {
  const KpiCardConfig({
    this.title = 'Novo KPI',
    this.tableName = 'retail_price',
    this.column = '',
    this.aggregation = 'SUM',
    this.format = 'number',
    this.chartType = 'line',
  });

  final String title;
  final String tableName;
  final String column;
  final String aggregation; // SUM, AVG, COUNT, MIN, MAX
  final String format; // number, currency, percentage
  final String chartType; // line, bar, stacked_bar

  Map<String, Object?> toJson() => {
    'type': 'kpi',
    'title': title,
    'table_name': tableName,
    'column': column,
    'aggregation': aggregation,
    'format': format,
    'chart_type': chartType,
  };

  factory KpiCardConfig.fromJson(Map<String, Object?> json) => KpiCardConfig(
    title: (json['title'] ?? 'KPI').toString(),
    tableName: (json['table_name'] ?? 'retail_price').toString(),
    column: (json['column'] ?? '').toString(),
    aggregation: (json['aggregation'] ?? 'SUM').toString(),
    format: (json['format'] ?? 'number').toString(),
    chartType: (json['chart_type'] ?? 'line').toString(),
  );
}

/// Modular KPI card widget for DashboardCanvas with edit-mode configuration.
class KpiCanvasWidget extends StatefulWidget {
  const KpiCanvasWidget({
    super.key,
    required this.config,
    required this.apiClient,
    required this.isEditing,
    required this.onConfigChanged,
  });

  final KpiCardConfig config;
  final AnalyticsFastApiClient apiClient;
  final bool isEditing;
  final ValueChanged<KpiCardConfig> onConfigChanged;

  @override
  State<KpiCanvasWidget> createState() => _KpiCanvasWidgetState();
}

class _KpiCanvasWidgetState extends State<KpiCanvasWidget> {
  double _value = 0;
  List<double> _series = const [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant KpiCanvasWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.tableName != widget.config.tableName ||
        oldWidget.config.column != widget.config.column ||
        oldWidget.config.aggregation != widget.config.aggregation) {
      _loadData();
    }
  }

  Future<void> _loadData() async {
    final table = widget.config.tableName;
    if (table.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.apiClient.executeQuery(
        'SELECT * FROM $table LIMIT 200000',
      );
      if (!mounted) return;
      var col = widget.config.column;
      if (col.isEmpty && rows.isNotEmpty) {
        col = rows.first.entries
            .firstWhere(
              (e) => e.value is num,
              orElse: () => rows.first.entries.first,
            )
            .key;
      }
      final nums = rows
          .map((r) => (r[col] is num) ? (r[col] as num).toDouble() : null)
          .whereType<double>()
          .toList();

      double agg = 0;
      if (nums.isNotEmpty) {
        switch (widget.config.aggregation.toUpperCase()) {
          case 'AVG':
            agg = nums.reduce((a, b) => a + b) / nums.length;
            break;
          case 'COUNT':
            agg = nums.length.toDouble();
            break;
          case 'MIN':
            agg = nums.reduce((a, b) => a < b ? a : b);
            break;
          case 'MAX':
            agg = nums.reduce((a, b) => a > b ? a : b);
            break;
          case 'SUM':
          default:
            agg = nums.reduce((a, b) => a + b);
        }
      }
      setState(() {
        _value = agg;
        _series = nums.take(20).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  String _formatValue(double v) {
    return KpiNumberFormatter.format(
      v,
      format: widget.config.format,
      localeCode: AppLocalizations.current.code,
    );
  }

  Future<void> _openConfigDialog() async {
    var title = widget.config.title;
    var table = widget.config.tableName;
    var column = widget.config.column;
    var aggregation = widget.config.aggregation;
    var format = widget.config.format;
    var chartType = widget.config.chartType;

    final tablesRaw = await widget.apiClient.getTables().catchError(
      (_) => <Map<String, Object?>>[],
    );
    final tables = tablesRaw
        .map((t) => (t['name'] ?? t['table'] ?? '').toString())
        .where((n) => n.isNotEmpty)
        .toList();
    if (tables.isNotEmpty && !tables.contains(table)) {
      table = tables.first;
    }

    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(AppLocalizations.tr('Configurar KPI')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: title,
                  decoration: InputDecoration(labelText: AppLocalizations.tr('Título')),
                  onChanged: (v) => title = v,
                ),
                const SizedBox(height: 8),
                if (tables.isNotEmpty)
                  AppDropdownMenu<String>(
                    initialSelection: table,
                    labelText: AppLocalizations.tr('Tabela'),
                    entries: tables
                        .map((t) => DropdownMenuEntry(value: t, label: t))
                        .toList(),
                    onSelected: (v) => setDialogState(() => table = v ?? table),
                  ),
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: column,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.tr('Coluna de métrica (vazio = auto)'),
                  ),
                  onChanged: (v) => column = v,
                ),
                const SizedBox(height: 8),
                AppDropdownMenu<String>(
                  initialSelection: aggregation,
                  labelText: AppLocalizations.tr('Agregação'),
                  entries: const ['SUM', 'AVG', 'COUNT', 'MIN', 'MAX']
                      .map((a) => DropdownMenuEntry(value: a, label: a))
                      .toList(),
                  onSelected: (v) =>
                      setDialogState(() => aggregation = v ?? 'SUM'),
                ),
                const SizedBox(height: 8),
                AppDropdownMenu<String>(
                  initialSelection: format,
                  labelText: AppLocalizations.tr('Formatação'),
                  entries: [
                    DropdownMenuEntry(
                      value: 'integer',
                      label: AppLocalizations.tr('Inteiro'),
                    ),
                    DropdownMenuEntry(
                      value: 'float',
                      label: AppLocalizations.tr('Decimal (Float)'),
                    ),
                    const DropdownMenuEntry(
                      value: 'currency',
                      label: 'Moeda (R\$)',
                    ),
                    DropdownMenuEntry(
                      value: 'percent',
                      label: AppLocalizations.tr('Percentual (%)'),
                    ),
                  ],
                  onSelected: (v) =>
                      setDialogState(() => format = v ?? 'number'),
                ),
                const SizedBox(height: 8),
                AppDropdownMenu<String>(
                  initialSelection: chartType,
                  labelText: AppLocalizations.tr('Tipo de gráfico'),
                  entries: [
                    DropdownMenuEntry(
                      value: 'line',
                      label: AppLocalizations.tr('Linha'),
                    ),
                    DropdownMenuEntry(
                      value: 'bar',
                      label: AppLocalizations.tr('Barra'),
                    ),
                    DropdownMenuEntry(
                      value: 'stacked_bar',
                      label: AppLocalizations.tr('Barra Empilhada'),
                    ),
                  ],
                  onSelected: (v) =>
                      setDialogState(() => chartType = v ?? 'line'),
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
              child: Text(AppLocalizations.tr('Aplicar')),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      widget.onConfigChanged(
        KpiCardConfig(
          title: title.trim().isEmpty ? 'KPI' : title.trim(),
          tableName: table,
          column: column.trim(),
          aggregation: aggregation,
          format: format,
          chartType: chartType,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) {
      return const KpiSkeleton();
    }
    if (_error != null) {
      return Center(
        child: Text(
          _error!,
          style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
        ),
      );
    }

    final isStacked = widget.config.chartType == 'stacked_bar';
    final echartsType = widget.config.chartType == 'line' ? 'line' : 'bar';
    final double deltaPct = _series.length >= 2 && _series.first != 0
        ? ((_series.last - _series.first) / _series.first.abs()) * 100
        : 0.0;
    final isPositive = deltaPct >= 0;
    final badgeColor = isPositive ? Colors.green : Colors.red;

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: .max,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.config.title} (${widget.config.aggregation})',
                  style: theme.textTheme.labelLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isPositive
                          ? Icons.trending_up_rounded
                          : Icons.trending_down_rounded,
                      size: 14,
                      color: badgeColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${isPositive ? '+' : ''}${deltaPct.toStringAsFixed(1)}%',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: badgeColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.isEditing)
                IconButton(
                  tooltip: AppLocalizations.tr('Configurar KPI'),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  onPressed: _openConfigDialog,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final bigFontSize = (constraints.maxHeight * 0.42).clamp(
                  18.0,
                  64.0,
                );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _formatValue(_value),
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontSize: bigFontSize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Fonte: ${widget.config.tableName}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 1,
                      child: EChartsView(
                        option: {
                          'grid': {
                            'left': 8,
                            'right': 8,
                            'top': 8,
                            'bottom': 8,
                          },
                          'xAxis': {
                            'type': 'category',
                            'show': false,
                            'data': List.generate(_series.length, (i) => '$i'),
                          },
                          'yAxis': {'type': 'value', 'show': false},
                          'series': [
                            {
                              'type': echartsType,
                              if (isStacked) 'stack': 'total',
                              'smooth': true,
                              'data': _series,
                            },
                          ],
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
