import 'dart:math' as math;

/// Builds a clean Google Finance-style ECharts area chart for inflation
/// variations (`YTD`, `YoY`, `MoM`):
/// - Single continuous line (green when latest value >= 0, red when < 0)
/// - Dotted horizontal reference line pinned at `y = 0`
/// - Soft vanishing vertical gradient fill beneath the line
/// - Highlighted endpoint dot & clean single-series tooltip
Map<String, Object?> buildInflationAreaChartOption({
  required List<String> labels,
  required List<double> values,
  required String seriesLabel,
}) {
  final maxAbs = values.isEmpty
      ? 1.0
      : values.fold<double>(0.0, (acc, v) => math.max(acc, v.abs()));
  final limit = double.parse(
    ((maxAbs <= 0 ? 1.0 : maxAbs) * 1.18).toStringAsFixed(2),
  );

  final lastVal = values.isNotEmpty ? values.last : 0.0;
  final isPositive = lastVal >= 0;
  final lineColor = isPositive ? '#4ADE80' : '#F87171';
  final rgb = isPositive ? '74, 222, 128' : '248, 113, 113';

  // Highlight only the final data point like Google Finance
  final data = List<Object?>.generate(values.length, (i) {
    if (i == values.length - 1) {
      return {
        'value': values[i],
        'symbol': 'circle',
        'symbolSize': 9,
        'itemStyle': {
          'color': lineColor,
          'borderColor': 'rgba($rgb, 0.35)',
          'borderWidth': 4,
        },
      };
    }
    return values[i];
  });

  return {
    'animationDuration': 300,
    'tooltip': {
      'trigger': 'axis',
      'axisPointer': {
        'type': 'line',
        'lineStyle': {
          'color': 'rgba(148, 163, 184, 0.45)',
          'width': 1,
          'type': 'solid',
        },
      },
    },
    'legend': {
      'show': false,
    },
    'dataZoom': [
      {'type': 'inside'},
    ],
    'grid': {
      'left': '3%',
      'right': '4%',
      'top': 24,
      'bottom': 34,
      'containLabel': true,
    },
    'xAxis': {
      'type': 'category',
      'boundaryGap': false,
      'data': labels,
      'axisLine': {
        'show': false,
      },
      'axisTick': {
        'show': false,
      },
      'axisLabel': {
        'color': '#94A3B8',
        'margin': 12,
      },
    },
    'yAxis': {
      'type': 'value',
      'min': -limit,
      'max': limit,
      'axisLabel': {
        'color': '#94A3B8',
        'formatter': '{value}%',
      },
      'splitLine': {
        'show': true,
        'lineStyle': {
          'color': 'rgba(148, 163, 184, 0.12)',
        },
      },
    },
    'series': [
      {
        'name': seriesLabel,
        'type': 'line',
        'smooth': false,
        'showSymbol': true,
        'symbol': 'none',
        'data': data,
        'itemStyle': {'color': lineColor},
        'lineStyle': {'color': lineColor, 'width': 2.2},
        'areaStyle': {
          'color': {
            'type': 'linear',
            'x': 0,
            'y': 0,
            'x2': 0,
            'y2': 1,
            'colorStops': isPositive
                ? [
                    {'offset': 0, 'color': 'rgba($rgb, 0.34)'},
                    {'offset': 1, 'color': 'rgba($rgb, 0.00)'},
                  ]
                : [
                    {'offset': 0, 'color': 'rgba($rgb, 0.00)'},
                    {'offset': 1, 'color': 'rgba($rgb, 0.34)'},
                  ],
          },
        },
        'markLine': {
          'silent': true,
          'symbol': ['none', 'none'],
          'animation': false,
          'lineStyle': {
            'type': 'dotted',
            'color': 'rgba(203, 213, 225, 0.55)',
            'width': 1.5,
          },
          'label': {
            'show': true,
            'position': 'insideEndTop',
            'color': '#94A3B8',
            'fontSize': 11,
            'formatter': '0%',
          },
          'data': [
            {'yAxis': 0},
          ],
        },
      },
    ],
  };
}
