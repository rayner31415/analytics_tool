import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import 'summary_chart_pairs_grid.dart';

/// Client-only **Volume** tab grid (up to 6 configurable items in a responsive
/// rectangle layout: 3×2 on wide screens, 2×3 on medium, stacked on narrow).
/// Each slot supports `evolution`, `share` (Okabe-Ito 100%), `top`, or an
/// embedded Arrow-backed `PerspectiveViewerWidget`.
class VolumeGridView extends StatelessWidget {
  const VolumeGridView({
    super.key,
    required this.items,
    required this.apiClient,
    required this.channelKey,
    required this.accentColor,
    required this.fallbackTables,
    this.startDate,
    this.endDate,
    this.search,
    this.category,
    this.dynamicFilters,
  });

  final List<Map<String, Object?>> items;
  final AnalyticsFastApiClient apiClient;
  final String channelKey;
  final Color accentColor;
  final List<String> fallbackTables;
  final String? startDate;
  final String? endDate;
  final String? search;
  final String? category;
  final Map<String, Object?>? dynamicFilters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Nenhum item configurado para a aba Volume.\n'
            'Configure até 6 gráficos ou Perspective Viewers em Administração → Mídias por Cliente.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cols = width >= 1180
            ? (items.length >= 3 ? 3 : items.length)
            : (width >= 760 ? (items.length >= 2 ? 2 : 1) : 1);
        final cardWidth = (width - (cols - 1) * 14) / cols;

        return SingleChildScrollView(
          child: Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (var i = 0; i < items.length && i < 6; i++)
                SizedBox(
                  width: cardWidth,
                  height: 310,
                  child: _buildCell(items[i], i),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCell(Map<String, Object?> item, int index) {
    final type = '${item['chart_type'] ?? item['type'] ?? 'evolution'}'
        .trim()
        .toLowerCase();
    final title = '${item['title'] ?? 'Item ${index + 1}'}';

    if (type == 'perspective') {
      final table = '${item['table'] ?? ''}'.trim();
      final tables = table.isNotEmpty ? <String>[table] : fallbackTables;
      return _VolumePerspectiveCell(
        key: ValueKey('vol-p-$channelKey-$index-$table'),
        title: title,
        apiClient: apiClient,
        channelCode: channelKey,
        tables: tables,
        startDate: startDate,
        endDate: endDate,
        search: search,
        category: category,
        dynamicFilters: dynamicFilters,
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: SummarySingleChartCard(
          chart: item,
          chartKey: 'vol-c-$channelKey-$index',
          accentColor: index.isEven ? accentColor : const Color(0xFF0EA5E9),
        ),
      ),
    );
  }
}

class _VolumePerspectiveCell extends StatefulWidget {
  const _VolumePerspectiveCell({
    super.key,
    required this.title,
    required this.apiClient,
    required this.channelCode,
    required this.tables,
    this.startDate,
    this.endDate,
    this.search,
    this.category,
    this.dynamicFilters,
  });

  final String title;
  final AnalyticsFastApiClient apiClient;
  final String channelCode;
  final List<String> tables;
  final String? startDate;
  final String? endDate;
  final String? search;
  final String? category;
  final Map<String, Object?>? dynamicFilters;

  @override
  State<_VolumePerspectiveCell> createState() => _VolumePerspectiveCellState();
}

class _VolumePerspectiveCellState extends State<_VolumePerspectiveCell> {
  Uint8List? _arrowBytes;
  bool _loading = false;
  String? _error;
  String _loadedFilterKey = '';

  String _filterKey() => jsonEncode({
        'tables': widget.tables,
        'startDate': widget.startDate ?? '',
        'endDate': widget.endDate ?? '',
        'search': widget.search ?? '',
        'category': widget.category ?? '',
        'dynamicFilters': widget.dynamicFilters ?? const <String, Object?>{},
      });

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _VolumePerspectiveCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_filterKey() != _loadedFilterKey) {
      _load();
    }
  }

  Future<void> _load() async {
    if (widget.tables.isEmpty) {
      setState(() {
        _arrowBytes = null;
        _error = 'Tabela não configurada.';
      });
      return;
    }
    final fk = _filterKey();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.apiClient.getMediaPivotArrow(
        channelCode: widget.channelCode,
        tables: widget.tables,
        startDate: widget.startDate,
        endDate: widget.endDate,
        search: widget.search,
        category: widget.category,
        dynamicFilters: widget.dynamicFilters,
      );
      if (!mounted) return;
      setState(() {
        _arrowBytes = res.bytes.isEmpty ? null : res.bytes;
        _loadedFilterKey = fk;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = AppMessaging.extractMessage(e);
        _arrowBytes = null;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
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
                  child: Text(
                    widget.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  widget.tables.firstOrNull ?? '',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Text(
                            _error!,
                            style: TextStyle(color: cs.error, fontSize: 12),
                            textAlign: TextAlign.center,
                          ),
                        )
                      : _arrowBytes == null
                          ? Center(
                              child: Text(
                                'Sem dados.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            )
                          : PerspectiveViewerWidget(
                              key: ValueKey(
                                'vol-pv-${widget.channelCode}-${_arrowBytes!.lengthInBytes}-$_loadedFilterKey',
                              ),
                              data: _arrowBytes!,
                              showFilterBar: false,
                              config: const {
                                'plugin': 'Datagrid',
                                'group_rollup_mode': 'flat',
                                'split_rollup_mode': 'flat',
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}

