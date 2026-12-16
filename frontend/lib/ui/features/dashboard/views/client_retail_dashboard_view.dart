import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../../domain/models/dashboard_metrics.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/widgets/echarts_view.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../core/widgets/skeleton_loader.dart';

import '../../../core/l10n/app_localizations.dart';
/// Modular client workspace dashboard displaying `retail_price` KPIs
/// ([KpiCard]) and evolution chart ([EChartsView]) for the selected client.
class ClientRetailDashboardView extends StatefulWidget {
  const ClientRetailDashboardView({
    super.key,
    required this.authClient,
  });

  final CoreDjangoClient authClient;

  @override
  State<ClientRetailDashboardView> createState() =>
      _ClientRetailDashboardViewState();
}

class _ClientRetailDashboardViewState extends State<ClientRetailDashboardView>
    with SingleTickerProviderStateMixin {
  late final AnalyticsFastApiClient _apiClient;
  late final TabController _tabController;

  List<Map<String, Object?>> _clients = const [];
  String? _selectedClientCode;
  Map<String, Object?>? _report;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _apiClient = AnalyticsFastApiClient(authClient: widget.authClient);
    if (widget.authClient.isAuthenticated) {
      _loadClientsAndReport();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadClientsAndReport() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final resp = await widget.authClient.getClients();
      if (!mounted) return;
      final clients = resp.items;
      final firstCode = clients.isNotEmpty
          ? (clients.first['code'] as String?)
          : null;

      setState(() {
        _clients = clients;
        _selectedClientCode ??= firstCode;
      });

      if (_selectedClientCode != null) {
        await _loadReport(_selectedClientCode!);
      } else {
        setState(() => _loading = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Erro ao carregar clientes do workspace: $e';
      });
    }
  }

  Future<void> _loadReport(String clientCode) async {
    setState(() {
      _loading = true;
      _error = null;
      _selectedClientCode = clientCode;
    });

    try {
      final report = await _apiClient.getDashboardReport(clientCode);
      if (!mounted) return;
      setState(() => _report = report);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao carregar relatório: $e');
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  List<KpiMetric> _buildKpis() {
    final rawKpis = (_report?['kpis'] as List<dynamic>? ?? const [])
        .cast<Map<String, Object?>>();
    final evoValues =
        ((_report?['evolution'] as Map?)?['values'] as List<dynamic>? ??
                const [])
            .map((e) => (e as num).toDouble())
            .toList();

    return rawKpis.map((k) {
      final val = (k['value'] as num?)?.toDouble() ?? 0.0;
      final fmt = k['format'] as String?;
      final formatted = fmt == 'currency'
          ? 'R\$ ${val.toStringAsFixed(2)}'
          : val.toInt().toString();
      return KpiMetric(
        id: '${k['id']}',
        title: '${k['title']}',
        formattedValue: formatted,
        deltaPercent: (k['delta'] as num?)?.toDouble() ?? 0.0,
        comparisonLabel: 'Base retail_price',
        sparkline: evoValues.length >= 2 ? evoValues : const [1, 2, 3],
      );
    }).toList();
  }

  Map<String, Object?> _buildTabChartOption(ThemeData theme, int tabIndex) {
    final evo = (_report?['evolution'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    final labels = (evo['labels'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    final values = (evo['values'] as List<dynamic>? ?? const [])
        .map((e) => (e as num).toDouble())
        .toList();

    final primary = theme.colorScheme.primary;
    final secondary = theme.colorScheme.secondary;
    final r = (primary.r * 255).round();
    final g = (primary.g * 255).round();
    final b = (primary.b * 255).round();
    final sr = (secondary.r * 255).round();
    final sg = (secondary.g * 255).round();
    final sb = (secondary.b * 255).round();

    if (tabIndex == 3) {
      return {
        'tooltip': {'trigger': 'axis', 'axisPointer': {'type': 'shadow'}},
        'legend': {'data': ['TV Aberta', 'Digital', 'OOH']},
        'grid': {'left': '3%', 'right': '4%', 'bottom': '6%', 'containLabel': true},
        'xAxis': {'type': 'category', 'data': labels},
        'yAxis': {'type': 'value'},
        'series': [
          {
            'name': 'TV Aberta',
            'type': 'bar',
            'stack': 'total',
            'itemStyle': {'color': 'rgb($r, $g, $b)'},
            'data': values.map((v) => (v * 0.55).roundToDouble()).toList(),
          },
          {
            'name': 'Digital',
            'type': 'bar',
            'stack': 'total',
            'itemStyle': {'color': 'rgb($sr, $sg, $sb)'},
            'data': values.map((v) => (v * 0.30).roundToDouble()).toList(),
          },
          {
            'name': 'OOH',
            'type': 'bar',
            'stack': 'total',
            'data': values.map((v) => (v * 0.15).roundToDouble()).toList(),
          },
        ],
      };
    }

    final List<double> seriesValues;
    final String seriesName;
    if (tabIndex == 0) {
      seriesName = 'Inflação YTD (%)';
      final base = values.isNotEmpty && values.first != 0 ? values.first : 1.0;
      seriesValues =
          values.map((v) => double.parse((((v - base) / base) * 100).toStringAsFixed(2))).toList();
    } else if (tabIndex == 1) {
      seriesName = 'Inflação YoY (%)';
      seriesValues = List.generate(values.length, (i) {
        final prev = i >= 12 && values[i - 12] != 0 ? values[i - 12] : (values.first != 0 ? values.first : 1.0);
        return double.parse((((values[i] - prev) / prev) * 100).toStringAsFixed(2));
      });
    } else {
      seriesName = 'Inflação MoM (%)';
      seriesValues = List.generate(values.length, (i) {
        if (i == 0 || values[i - 1] == 0) return 0.0;
        return double.parse((((values[i] - values[i - 1]) / values[i - 1]) * 100).toStringAsFixed(2));
      });
    }

    return {
      'tooltip': {'trigger': 'axis'},
      'grid': {'left': '3%', 'right': '4%', 'bottom': '6%', 'containLabel': true},
      'xAxis': {
        'type': 'category',
        'boundaryGap': false,
        'data': labels,
      },
      'yAxis': {
        'type': 'value',
        'axisLabel': {'formatter': '{value}%'},
      },
      'series': [
        {
          'name': seriesName,
          'type': 'line',
          'smooth': true,
          'data': seriesValues,
          'lineStyle': {'color': 'rgb($r, $g, $b)', 'width': 3},
          'itemStyle': {'color': 'rgb($r, $g, $b)'},
          'areaStyle': {'color': 'rgba($r, $g, $b, 0.18)'},
        },
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kpis = _buildKpis();

    return Padding(
      padding: AppTokens.pagePaddingWide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.tr('Relatórios por Cliente (Retail Price)'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      AppLocalizations.tr('Selecione um cliente cadastrado no workspace para visualizar métricas e evolução.'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (_clients.isNotEmpty)
                SizedBox(
                  width: 280,
                  child: AppDropdownMenu<String>(
                    initialSelection: _selectedClientCode,
                    labelText: AppLocalizations.tr('Cliente (Workspace)'),
                    entries: [
                      for (final c in _clients)
                        DropdownMenuEntry(
                          value: '${c['code']}',
                          label: '${c['name']} (${c['code']})',
                        ),
                    ],
                    onSelected: (value) {
                      if (value != null) _loadReport(value);
                    },
                  ),
                ),
              const SizedBox(width: AppTokens.space8),
              IconButton(
                tooltip: AppLocalizations.tr('Atualizar'),
                onPressed: _loading ? null : _loadClientsAndReport,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: AppTokens.space8),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: AppTokens.space16),
          if (_loading)
            const Expanded(child: TableSkeleton())
          else if (kpis.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  AppLocalizations.tr('Conecte-se e selecione um cliente para visualizar o relatório.'),
                ),
              ),
            )
          else
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 900 ? 4 : 2;
                      final width =
                          (constraints.maxWidth - (cols - 1) * 12) / cols;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final metric in kpis)
                            SizedBox(
                              width: width,
                              child: KpiCard(metric: metric),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: AppTokens.space16),
                  Expanded(
                    child: Card(
                      child: Padding(
                        padding: AppTokens.cardPadding,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TabBar(
                              controller: _tabController,
                              isScrollable: true,
                              tabs: const [
                                Tab(text: 'Inflação YTD'),
                                Tab(text: 'Inflação YoY'),
                                Tab(text: 'Inflação MoM'),
                                Tab(text: 'Volume de Investimento Segmentado'),
                              ],
                            ),
                            const SizedBox(height: AppTokens.space12),
                            Expanded(
                              child: TabBarView(
                                controller: _tabController,
                                children: [
                                  EChartsView(
                                    key: const ValueKey('tab-ytd'),
                                    option: _buildTabChartOption(theme, 0),
                                  ),
                                  EChartsView(
                                    key: const ValueKey('tab-yoy'),
                                    option: _buildTabChartOption(theme, 1),
                                  ),
                                  EChartsView(
                                    key: const ValueKey('tab-mom'),
                                    option: _buildTabChartOption(theme, 2),
                                  ),
                                  EChartsView(
                                    key: const ValueKey('tab-vol'),
                                    option: _buildTabChartOption(theme, 3),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

