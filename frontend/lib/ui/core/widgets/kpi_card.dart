import 'package:flutter/material.dart';

import '../../../domain/models/dashboard_metrics.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/app_typography.dart';
import 'echarts_view.dart';
import 'status_badge.dart';

/// Displays an analytical KPI with delta indicator and mini trend sparkline.
class KpiCard extends StatelessWidget {
  const KpiCard({super.key, required this.metric});

  final KpiMetric metric;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;
    final positive = metric.isPositive;
    final deltaPrefix = positive ? '+' : '';
    final sparkColor = positive ? semantic.success : semantic.danger;

    return Card(
      child: Padding(
        padding: AppTokens.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    metric.title,
                    style: theme.textTheme.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: AppTokens.space8),
                StatusBadge(
                  label:
                      '$deltaPrefix${metric.deltaPercent.toStringAsFixed(1)}%',
                  tone: positive ? BadgeTone.success : BadgeTone.danger,
                  icon: positive
                      ? Icons.trending_up_rounded
                      : Icons.trending_down_rounded,
                ),
              ],
            ),
            const SizedBox(height: AppTokens.space12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        metric.formattedValue,
                        style: AppTypography.tabular(
                          theme.textTheme.headlineMedium,
                        ),
                      ),
                      const SizedBox(height: AppTokens.space4),
                      Text(
                        metric.comparisonLabel,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 76,
                  height: 32,
                  child: EChartsView(
                    option: _buildSparklineOption(
                      values: metric.sparkline,
                      color: sparkColor,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _toRgba(Color color, double alpha) {
  final r = (color.r * 255).round();
  final g = (color.g * 255).round();
  final b = (color.b * 255).round();
  return 'rgba($r, $g, $b, $alpha)';
}

Map<String, Object?> _buildSparklineOption({
  required List<double> values,
  required Color color,
}) {
  if (values.length < 2) {
    return const {'series': <Object>[]};
  }

  return {
    'animation': true,
    'grid': {'left': 0, 'right': 0, 'top': 3, 'bottom': 3},
    'xAxis': {
      'type': 'category',
      'show': false,
      'boundaryGap': false,
      'data': List.generate(values.length, (i) => i),
    },
    'yAxis': {
      'type': 'value',
      'show': false,
      'min': 'dataMin',
      'max': 'dataMax',
    },
    'series': [
      {
        'type': 'line',
        'data': values,
        'showSymbol': false,
        'smooth': false,
        'lineStyle': {
          'color': _toRgba(color, 1.0),
          'width': 2.0,
          'cap': 'round',
          'join': 'round',
        },
      },
    ],
  };
}
