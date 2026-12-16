import '../../domain/models/dashboard_metrics.dart';

/// Contract for fetching analytical dashboard data.
abstract class DashboardService {
  Future<DashboardOverview> fetchOverview({
    required String accountId,
    required String accountName,
    required DateRangePreset range,
  });
}

/// Deterministic fake service generating rich telemetry per account and range.
class FakeDashboardService implements DashboardService {
  FakeDashboardService({this.networkDelay = const Duration(milliseconds: 240)});

  final Duration networkDelay;

  @override
  Future<DashboardOverview> fetchOverview({
    required String accountId,
    required String accountName,
    required DateRangePreset range,
  }) async {
    if (networkDelay > Duration.zero) {
      await Future<void>.delayed(networkDelay);
    }

    final factor = switch (accountId) {
      'acc_01' => 1.0,
      'acc_02' => 0.72,
      'acc_03' => 0.44,
      _ => 0.28,
    };

    final rangeFactor = switch (range) {
      DateRangePreset.last7Days => 0.26,
      DateRangePreset.last30Days => 1.0,
      DateRangePreset.last90Days => 2.85,
    };

    final totalEvents = (1420000 * factor * rangeFactor).round();
    final activeUsers = (48600 * factor * (0.6 + rangeFactor * 0.4)).round();
    final conversionRate = (3.8 + factor * 1.4 - (range == DateRangePreset.last7Days ? 0.2 : 0.0));
    final avgSessionMin = (4.2 + factor * 0.9);

    final kpis = [
      KpiMetric(
        id: 'events',
        title: 'Eventos Coletados',
        formattedValue: _formatCompactInt(totalEvents),
        deltaPercent: accountId == 'acc_04' ? -4.2 : 14.8,
        comparisonLabel: 'vs. período anterior',
        sparkline: [22, 26, 25, 31, 35, 34, 42, 46],
      ),
      KpiMetric(
        id: 'active_users',
        title: 'Usuários Ativos',
        formattedValue: _formatCompactInt(activeUsers),
        deltaPercent: 9.4,
        comparisonLabel: 'vs. período anterior',
        sparkline: [18, 19, 22, 24, 23, 27, 30, 32],
      ),
      KpiMetric(
        id: 'conversion',
        title: 'Taxa de Conversão',
        formattedValue: '${conversionRate.toStringAsFixed(1)}%',
        deltaPercent: 1.6,
        comparisonLabel: 'funil principal',
        sparkline: [3.1, 3.3, 3.2, 3.6, 3.9, 4.1, 4.3, 4.5],
      ),
      KpiMetric(
        id: 'session',
        title: 'Tempo Médio Sessão',
        formattedValue: '${avgSessionMin.toStringAsFixed(1)}m',
        deltaPercent: -1.1,
        comparisonLabel: 'retenção ativa',
        sparkline: [5.0, 4.9, 5.1, 4.8, 4.7, 4.6, 4.8, 4.7],
      ),
    ];

    final labels = switch (range) {
      DateRangePreset.last7Days => ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'],
      DateRangePreset.last30Days => ['S1', 'S2', 'S3', 'S4', 'S5', 'S6', 'S7', 'S8'],
      DateRangePreset.last90Days => ['Jan', 'Fev', 'Mar', 'Abr', 'Mai', 'Jun'],
    };

    final trafficSeries = List<TimeSeriesPoint>.generate(labels.length, (i) {
      final base = 100 * factor * (0.8 + i * 0.14 + (i.isEven ? 0.12 : -0.05));
      final secondary = base * 0.58;
      return TimeSeriesPoint(
        label: labels[i],
        primaryValue: double.parse(base.toStringAsFixed(1)),
        secondaryValue: double.parse(secondary.toStringAsFixed(1)),
      );
    });

    final channels = [
      ChannelMetric(
        channel: 'Busca Orgânica',
        sessions: (42000 * factor * rangeFactor).round(),
        conversionRate: 4.8,
        sharePercent: 38,
      ),
      ChannelMetric(
        channel: 'Direto & App',
        sessions: (31000 * factor * rangeFactor).round(),
        conversionRate: 5.4,
        sharePercent: 28,
      ),
      ChannelMetric(
        channel: 'Mídia Paga',
        sessions: (22000 * factor * rangeFactor).round(),
        conversionRate: 3.1,
        sharePercent: 20,
      ),
      ChannelMetric(
        channel: 'Referência / API',
        sessions: (15500 * factor * rangeFactor).round(),
        conversionRate: 2.7,
        sharePercent: 14,
      ),
    ];

    final topEvents = [
      AnalyticsEventRow(
        eventName: 'checkout_completed',
        source: 'Web SDK',
        volume: (68400 * factor * rangeFactor).round(),
        avgLatencyMs: 112,
        conversionPercent: 18.4,
      ),
      AnalyticsEventRow(
        eventName: 'dashboard_exported',
        source: 'App Mobile',
        volume: (42900 * factor * rangeFactor).round(),
        avgLatencyMs: 84,
        conversionPercent: 11.2,
      ),
      AnalyticsEventRow(
        eventName: 'funnel_step_viewed',
        source: 'Web SDK',
        volume: (195000 * factor * rangeFactor).round(),
        avgLatencyMs: 49,
        conversionPercent: 42.7,
      ),
      AnalyticsEventRow(
        eventName: 'api_webhook_dispatched',
        source: 'Server Edge',
        volume: (118200 * factor * rangeFactor).round(),
        avgLatencyMs: 36,
        conversionPercent: 99.2,
      ),
    ];

    return DashboardOverview(
      accountId: accountId,
      accountName: accountName,
      range: range,
      kpis: kpis,
      trafficSeries: trafficSeries,
      channels: channels,
      topEvents: topEvents,
      generatedAt: DateTime.now(),
    );
  }

  String _formatCompactInt(int value) {
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(2)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return '$value';
  }
}

