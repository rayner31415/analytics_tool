import 'package:flutter/material.dart';

import '../../../core/widgets/echarts_view.dart';

/// Modular 2×2 grid for the Summary tab displaying up to 2 pairs of charts:
/// - Left column: Metric evolution over time (line + soft area fill)
/// - Right column: Share (%) of that metric over time grouped by `share_column`
///   (100% stacked bar chart)
class SummaryChartPairsGrid extends StatelessWidget {
  const SummaryChartPairsGrid({
    super.key,
    required this.pairs,
    required this.channelKey,
    required this.accentColor,
  });

  final List<Map<String, Object?>> pairs;
  final String channelKey;
  final Color accentColor;

  /// Okabe-Ito colorblind-safe palette (deuteranopia/protanopia/tritanopia)
  /// tuned for clear contrast on both dark and light surfaces.
  static const List<String> _sharePaletteDark = [
    '#56B4E9', // Sky Blue
    '#E69F00', // Orange / Amber
    '#009E73', // Bluish Green
    '#F0E442', // Soft Yellow
    '#CC79A7', // Reddish Purple
    '#D55E00', // Vermilion
    '#0072B2', // Deep Blue
    '#7FD1B9', // Mint Teal
  ];

  static const List<String> _sharePaletteLight = [
    '#0072B2', // Deep Blue
    '#D55E00', // Vermilion
    '#009E73', // Bluish Green
    '#CC79A7', // Reddish Purple
    '#E69F00', // Orange / Amber
    '#56B4E9', // Sky Blue
    '#6B4C9A', // Muted Violet
    '#3B7A57', // Forest Teal
  ];

  String _toHex(Color c) {
    final r = (c.r * 255).round().toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255).round().toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255).round().toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }

  String _axisFmtTemplate(Object? rawFmt) {
    switch ('${rawFmt ?? 'float'}'.trim().toLowerCase()) {
      case 'currency':
        return 'R\$ {value}';
      case 'percent':
        return '{value}%';
      default:
        return '{value}';
    }
  }

  Map<String, Object?> _buildEvolutionOption(
    Map<String, Object?> pair,
    Color color,
  ) {
    final evo = (pair['evolution'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    final labels = ((evo['labels'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final values = ((evo['values'] as List?) ?? const [])
        .whereType<num>()
        .map((e) => e.toDouble())
        .toList();
    final title = '${pair['title'] ?? 'Métrica'}';
    final agg = '${pair['aggregation'] ?? 'SUM'}';
    final metricCol = '${pair['metric_column'] ?? ''}';
    final r = (color.r * 255).round();
    final g = (color.g * 255).round();
    final b = (color.b * 255).round();

    return {
      'tooltip': {'trigger': 'axis'},
      'dataZoom': [{'type': 'inside'}],
      'grid': {'left': 56, 'right': 20, 'top': 24, 'bottom': 32},
      'xAxis': {'type': 'category', 'data': labels},
      'yAxis': {
        'type': 'value',
        'scale': true,
        'axisLabel': {'formatter': _axisFmtTemplate(pair['format'])},
      },
      'series': [
        {
          'name': metricCol.isNotEmpty ? '$title ($agg $metricCol)' : title,
          'type': 'line',
          'smooth': true,
          'data': values,
          'lineStyle': {'color': 'rgb($r,$g,$b)', 'width': 2.5},
          'itemStyle': {'color': 'rgb($r,$g,$b)'},
          'areaStyle': {
            'color': {
              'type': 'linear',
              'x': 0,
              'y': 0,
              'x2': 0,
              'y2': 1,
              'colorStops': [
                {'offset': 0, 'color': 'rgba($r,$g,$b,0.28)'},
                {'offset': 1, 'color': 'rgba($r,$g,$b,0.02)'},
              ],
            },
          },
        },
      ],
    };
  }

  Map<String, Object?> _buildShareOption(
    Map<String, Object?> pair,
    ThemeData theme,
  ) {
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final palette = isDark ? _sharePaletteDark : _sharePaletteLight;
    final surfaceHex = _toHex(cs.surface);
    final othersHex = isDark ? '#94A3B8' : '#64748B';
    final labelColor = _toHex(cs.onSurfaceVariant);

    final share = (pair['share'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    final labels = ((share['labels'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final rawSeries = ((share['series'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, Object?>())
        .toList();

    final echartsSeries = <Map<String, Object?>>[];
    var colorIdx = 0;
    for (final s in rawSeries) {
      final name = '${s['name'] ?? ''}';
      final isOthers = name.trim().toLowerCase() == 'outros';
      final colorHex = isOthers ? othersHex : palette[colorIdx++ % palette.length];
      final vals = ((s['values'] as List?) ?? const [])
          .whereType<num>()
          .map((e) => e.toDouble())
          .toList();
      echartsSeries.add({
        'name': name,
        'type': 'bar',
        'stack': 'share',
        'emphasis': {'focus': 'series'},
        'itemStyle': {
          'color': colorHex,
          'borderColor': surfaceHex,
          'borderWidth': 1,
        },
        'data': vals,
      });
    }

    return {
      'tooltip': {
        'trigger': 'axis',
        'axisPointer': {'type': 'shadow'},
      },
      'legend': {
        'type': 'scroll',
        'bottom': 0,
        'textStyle': {'color': labelColor},
      },
      'dataZoom': [{'type': 'inside'}],
      'grid': {'left': 48, 'right': 16, 'top': 20, 'bottom': 44},
      'xAxis': {
        'type': 'category',
        'data': labels,
        'axisLabel': {'color': labelColor},
      },
      'yAxis': {
        'type': 'value',
        'min': 0,
        'max': 100,
        'axisLabel': {'formatter': '{value}%', 'color': labelColor},
      },
      'series': echartsSeries,
    };
  }

  Map<String, Object?> _buildTopOption(
    Map<String, Object?> pair,
    ThemeData theme,
  ) {
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final palette = isDark ? _sharePaletteDark : _sharePaletteLight;
    final labelColor = _toHex(cs.onSurfaceVariant);

    final top = (pair['top'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    final labels = ((top['labels'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList()
        .reversed
        .toList();
    final rawVals = ((top['values'] as List?) ?? const [])
        .whereType<num>()
        .map((e) => e.toDouble())
        .toList()
        .reversed
        .toList();

    final barData = <Map<String, Object?>>[
      for (var i = 0; i < rawVals.length; i++)
        {
          'value': rawVals[i],
          'itemStyle': {
            'color': palette[(rawVals.length - 1 - i) % palette.length],
            'borderRadius': [0, 4, 4, 0],
          },
        },
    ];

    return {
      'tooltip': {
        'trigger': 'axis',
        'axisPointer': {'type': 'shadow'},
      },
      'grid': {'left': 124, 'right': 24, 'top': 16, 'bottom': 28},
      'xAxis': {
        'type': 'value',
        'axisLabel': {
          'color': labelColor,
          'formatter': _axisFmtTemplate(pair['format']),
        },
      },
      'yAxis': {
        'type': 'category',
        'data': labels,
        'axisLabel': {'color': labelColor},
      },
      'series': [
        {
          'name': '${pair['metric_column'] ?? pair['title'] ?? 'Valor'}',
          'type': 'bar',
          'data': barData,
        },
      ],
    };
  }

  Widget _buildChartCard(
    BuildContext context, {
    required String chartKey,
    required String heading,
    required String subtitle,
    required Map<String, Object?> option,
    required bool hasData,
    required String emptyText,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return SizedBox(
      height: 290,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heading,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          if (subtitle.isNotEmpty)
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontFamily: 'monospace',
                fontSize: 11,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          const SizedBox(height: 6),
          Expanded(
            child: hasData
                ? EChartsView(
                    key: ValueKey(chartKey),
                    option: option,
                  )
                : Center(
                    child: Text(
                      emptyText,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildPairRow(
    BuildContext context,
    Map<String, Object?> pair,
    int index,
    bool stacked,
  ) {
    final title = '${pair['title'] ?? 'Métrica ${index + 1}'}';
    final metricCol = '${pair['metric_column'] ?? ''}';
    final shareCol = '${pair['share_column'] ?? ''}';
    final agg = '${pair['aggregation'] ?? 'SUM'}';
    final pairColor = index == 0 ? accentColor : const Color(0xFF0EA5E9);

    final secType = '${pair['secondary_chart_type'] ?? 'share'}'.toLowerCase();
    final isTop = secType == 'top';
    final topN = pair['top_n'] ?? 6;
    final fmt = '${pair['format'] ?? 'float'}'.toLowerCase();
    final evoLabels = (((pair['evolution'] as Map?)?['labels'] as List?) ??
            const [])
        .toList();
    final shareSeries = (((pair['share'] as Map?)?['series'] as List?) ??
            const [])
        .toList();
    final topLabels = (((pair['top'] as Map?)?['labels'] as List?) ??
            const [])
        .toList();

    final evoCard = _buildChartCard(
      context,
      chartKey:
          'sum-evo-$channelKey-$index-$metricCol-$agg-$fmt-${evoLabels.length}',
      heading: '$title — Evolução',
      subtitle: metricCol.isNotEmpty ? '$agg($metricCol)' : '',
      option: _buildEvolutionOption(pair, pairColor),
      hasData: evoLabels.isNotEmpty,
      emptyText: 'Configure a tabela, data e métrica em Administração.',
    );

    final secondaryCard = isTop
        ? _buildChartCard(
            context,
            chartKey:
                'sum-top-$channelKey-$index-$metricCol-$shareCol-$topN-$fmt-${topLabels.length}',
            heading: '$title — Top $topN',
            subtitle: shareCol.isNotEmpty ? 'por $shareCol ($agg $metricCol)' : '',
            option: _buildTopOption(pair, Theme.of(context)),
            hasData: topLabels.isNotEmpty,
            emptyText: shareCol.isEmpty
                ? 'Defina a coluna de agrupamento em Administração.'
                : 'Sem dados para o filtro atual.',
          )
        : _buildChartCard(
            context,
            chartKey:
                'sum-share-$channelKey-$index-$metricCol-$shareCol-${shareSeries.length}',
            heading: '$title — Share (%)',
            subtitle: shareCol.isNotEmpty ? 'por $shareCol' : '',
            option: _buildShareOption(pair, Theme.of(context)),
            hasData: shareSeries.isNotEmpty,
            emptyText: shareCol.isEmpty
                ? 'Defina a coluna de agrupamento em Administração.'
                : 'Sem dados de share para o filtro atual.',
          );

    if (stacked) {
      return Column(
        children: [evoCard, const SizedBox(height: 16), secondaryCard],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: evoCard),
        const SizedBox(width: 16),
        Expanded(child: secondaryCard),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (pairs.isEmpty) {
      return Container(
        height: 200,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Text(
          'Nenhum par de gráficos configurado para o Sumário.\n'
          'Configure em Administração → Meios de Mídia → etapa "Gráficos do Sumário (2×2)".',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 900;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < pairs.length && i < 2; i++) ...[
              if (i > 0) const SizedBox(height: 20),
              _buildPairRow(context, pairs[i], i, stacked),
            ],
          ],
        );
      },
    );
  }
}

/// Reusable single chart card supporting `evolution`, `share` (Okabe-Ito 100%
/// stacked), and `top` (horizontal bars) — used by the Inflation tabs.
class SummarySingleChartCard extends StatelessWidget {
  const SummarySingleChartCard({
    super.key,
    required this.chart,
    required this.chartKey,
    required this.accentColor,
  });

  final Map<String, Object?> chart;
  final String chartKey;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final helper = SummaryChartPairsGrid(
      pairs: const [],
      channelKey: chartKey,
      accentColor: accentColor,
    );
    final theme = Theme.of(context);
    final type = '${chart['chart_type'] ?? chart['secondary_chart_type'] ?? 'evolution'}'
        .toLowerCase();
    final title = '${chart['title'] ?? 'Métrica'}';
    final metricCol = '${chart['metric_column'] ?? ''}';
    final shareCol = '${chart['share_column'] ?? ''}';
    final agg = '${chart['aggregation'] ?? 'SUM'}';
    final topN = chart['top_n'] ?? 6;
    final fmt = '${chart['format'] ?? 'float'}'.toLowerCase();

    if (type == 'top') {
      final topLabels =
          (((chart['top'] as Map?)?['labels'] as List?) ?? const []).toList();
      return helper._buildChartCard(
        context,
        chartKey:
            '$chartKey-top-$metricCol-$shareCol-$topN-$fmt-${topLabels.length}',
        heading: '$title — Top $topN',
        subtitle: shareCol.isNotEmpty ? 'por $shareCol ($agg $metricCol)' : '',
        option: helper._buildTopOption(chart, theme),
        hasData: topLabels.isNotEmpty,
        emptyText: 'Sem dados para o Top $topN.',
      );
    }

    if (type == 'share') {
      final shareSeries =
          (((chart['share'] as Map?)?['series'] as List?) ?? const []).toList();
      return helper._buildChartCard(
        context,
        chartKey:
            '$chartKey-share-$metricCol-$shareCol-${shareSeries.length}',
        heading: '$title — Share (%)',
        subtitle: shareCol.isNotEmpty ? 'por $shareCol' : '',
        option: helper._buildShareOption(chart, theme),
        hasData: shareSeries.isNotEmpty,
        emptyText: 'Sem dados de share.',
      );
    }

    final evoLabels =
        (((chart['evolution'] as Map?)?['labels'] as List?) ?? const [])
            .toList();
    return helper._buildChartCard(
      context,
      chartKey: '$chartKey-evo-$metricCol-$agg-$fmt-${evoLabels.length}',
      heading: '$title — Evolução',
      subtitle: metricCol.isNotEmpty ? '$agg($metricCol)' : '',
      option: helper._buildEvolutionOption(chart, accentColor),
      hasData: evoLabels.isNotEmpty,
      emptyText: 'Sem dados para a evolução.',
    );
  }
}

