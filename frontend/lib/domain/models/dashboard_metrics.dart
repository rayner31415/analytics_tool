import 'package:flutter/foundation.dart';

enum DateRangePreset {
  last7Days('7 dias'),
  last30Days('30 dias'),
  last90Days('90 dias');

  const DateRangePreset(this.label);
  final String label;
}

@immutable
class KpiMetric {
  const KpiMetric({
    required this.id,
    required this.title,
    required this.formattedValue,
    required this.deltaPercent,
    required this.comparisonLabel,
    required this.sparkline,
  });

  final String id;
  final String title;
  final String formattedValue;
  final double deltaPercent;
  final String comparisonLabel;
  final List<double> sparkline;

  bool get isPositive => deltaPercent >= 0;
}

@immutable
class TimeSeriesPoint {
  const TimeSeriesPoint({
    required this.label,
    required this.primaryValue,
    required this.secondaryValue,
  });

  final String label;
  final double primaryValue;
  final double secondaryValue;
}

@immutable
class ChannelMetric {
  const ChannelMetric({
    required this.channel,
    required this.sessions,
    required this.conversionRate,
    required this.sharePercent,
  });

  final String channel;
  final int sessions;
  final double conversionRate;
  final double sharePercent;
}

@immutable
class AnalyticsEventRow {
  const AnalyticsEventRow({
    required this.eventName,
    required this.source,
    required this.volume,
    required this.avgLatencyMs,
    required this.conversionPercent,
  });

  final String eventName;
  final String source;
  final int volume;
  final int avgLatencyMs;
  final double conversionPercent;
}

@immutable
class DashboardOverview {
  const DashboardOverview({
    required this.accountId,
    required this.accountName,
    required this.range,
    required this.kpis,
    required this.trafficSeries,
    required this.channels,
    required this.topEvents,
    required this.generatedAt,
  });

  final String accountId;
  final String accountName;
  final DateRangePreset range;
  final List<KpiMetric> kpis;
  final List<TimeSeriesPoint> trafficSeries;
  final List<ChannelMetric> channels;
  final List<AnalyticsEventRow> topEvents;
  final DateTime generatedAt;
}

