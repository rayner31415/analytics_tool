import 'package:flutter/material.dart';

import '../../../core/widgets/echarts_view.dart';
import 'summary_chart_pairs_grid.dart';

/// 3-chart layout for the **Inflação YTD**, **Inflação YoY**, and **Inflação MoM**
/// tabs: reserves the largest area on top for the main Inflation chart, with up
/// to 2 complementary charts (`evolution`, `share`, or `top`) side-by-side below.
class InflationTabLayout extends StatelessWidget {
  const InflationTabLayout({
    super.key,
    required this.modeKey,
    required this.channelKey,
    required this.inflationOption,
    required this.extraCharts,
    required this.accentColor,
    this.mainTitle,
  });

  final String modeKey;
  final String channelKey;
  final Map<String, Object?> inflationOption;
  final List<Map<String, Object?>> extraCharts;
  final Color accentColor;
  final String? mainTitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasTitle = mainTitle != null && mainTitle!.trim().isNotEmpty;
    final mainChart = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasTitle) ...[
          Text(
            mainTitle!.trim(),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
        ],
        Expanded(
          child: EChartsView(
            key: ValueKey('inf-main-$modeKey-$channelKey'),
            option: inflationOption,
          ),
        ),
      ],
    );

    if (extraCharts.isEmpty) {
      return mainChart;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 900;
        final totalH = constraints.maxHeight;
        // Reserve the largest vertical space (~56%) for the main Inflation chart
        final mainHeight = (totalH.isFinite && totalH >= 480)
            ? (totalH * 0.56)
            : 320.0;
        const extraHeight = 250.0;

        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: mainHeight,
                child: mainChart,
              ),
              const SizedBox(height: 16),
              if (stacked)
                Column(
                  children: [
                    for (var i = 0; i < extraCharts.length && i < 2; i++) ...[
                      if (i > 0) const SizedBox(height: 14),
                      SizedBox(
                        height: extraHeight,
                        child: SummarySingleChartCard(
                          chart: extraCharts[i],
                          chartKey:
                              'inf-ext-$modeKey-$channelKey-$i-${extraCharts[i]['format'] ?? 'float'}',
                          accentColor:
                              i == 0 ? accentColor : const Color(0xFF0EA5E9),
                        ),
                      ),
                    ],
                  ],
                )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < extraCharts.length && i < 2; i++) ...[
                      if (i > 0) const SizedBox(width: 16),
                      Expanded(
                        child: SizedBox(
                          height: extraHeight,
                          child: SummarySingleChartCard(
                            chart: extraCharts[i],
                            chartKey:
                                'inf-ext-$modeKey-$channelKey-$i-${extraCharts[i]['format'] ?? 'float'}',
                            accentColor:
                                i == 0 ? accentColor : const Color(0xFF0EA5E9),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

