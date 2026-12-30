import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../../domain/models/dashboard_metrics.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/echarts_view.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../core/widgets/kpi_number_formatter.dart';
import '../../../core/widgets/media_channel_icons.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../widgets/dashboard_filters_overlay.dart';
import '../widgets/inflation_area_chart_option.dart';
import '../widgets/media_flat_pivot_view.dart';

/// Main **Inflação de Mídia** dashboard.
///
/// The Media Channel selector and filters live at the top so **every tab**
/// (`Sumário`, `Inflação YTD`, `Inflação YoY`, `Inflação MoM`, `Volume`,
/// and `Explorador (Perspective)`) dynamically reflects the selected channel.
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

  List<Map<String, Object?>> _channels = const [];
  Map<String, Object?>? _selectedChannel;
  Map<String, Object?>? _summary;

  bool _loadingChannels = false;
  bool _loadingSummary = false;
  bool _filtersOpen = false;
  String? _error;

  // Shared top filters applied across all tabs
  final TextEditingController _searchController = TextEditingController();
  String? _selectedCategory;
  DateTimeRange? _dateRange;
  List<String> _availableCategories = const [];
  List<Map<String, Object?>> _dynamicFilters = const [];
  final Map<String, String> _selectedDynamicFilters = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
    _apiClient = AnalyticsFastApiClient(authClient: widget.authClient);
    if (widget.authClient.isAuthenticated) {
      _loadChannels();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Color _parseColor(String? hex) {
    final raw = (hex ?? '#6366F1').replaceAll('#', '').trim();
    if (raw.length == 6) {
      final v = int.tryParse('FF$raw', radix: 16);
      if (v != null) return Color(v);
    }
    return const Color(0xFF6366F1);
  }

  String _fmtIso(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  bool get _hasActiveFilters => _activeFilterCount > 0;

  int get _activeFilterCount {
    var count = 0;
    if (_searchController.text.trim().isNotEmpty) count++;
    if (_selectedCategory != null && _selectedCategory!.isNotEmpty) count++;
    if (_dateRange != null) count++;
    count += _selectedDynamicFilters.values.where((v) => v.isNotEmpty).length;
    return count;
  }

  Future<void> _loadChannels() async {
    setState(() {
      _loadingChannels = true;
      _error = null;
    });
    try {
      final list = await widget.authClient.listMediaChannels(activeOnly: true);
      if (!mounted) return;
      Map<String, Object?>? next = _selectedChannel;
      if (list.isEmpty) {
        next = null;
      } else if (next == null ||
          !list.any((c) => c['code'] == next!['code'])) {
        next = list.first;
      } else {
        next = list.firstWhere((c) => c['code'] == next!['code']);
      }
      setState(() {
        _channels = list;
        _selectedChannel = next;
      });
      if (next != null) {
        await _loadChannelData(next);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = AppMessaging.extractMessage(e));
    } finally {
      if (mounted) setState(() => _loadingChannels = false);
    }
  }

  Future<void> _loadChannelData(Map<String, Object?> channel) async {
    final code = (channel['code'] as String?) ?? 'default';
    final tables = ((channel['source_tables'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();

    setState(() {
      _selectedChannel = channel;
      _loadingSummary = true;
      _error = null;
    });

    final analyticsConfig = (_selectedChannel?['analytics_config'] as Map?)
        ?.cast<String, Object?>();
    try {
      final data = await _apiClient.getMediaChannelSummary(
        channelCode: code,
        tables: tables,
        startDate: _dateRange != null ? _fmtIso(_dateRange!.start) : null,
        endDate: _dateRange != null ? _fmtIso(_dateRange!.end) : null,
        search: _searchController.text.trim(),
        category: _selectedCategory,
        analyticsConfig: analyticsConfig,
        dynamicFilters: _selectedDynamicFilters,
      );
      if (!mounted) return;
      final cats = ((data['available_categories'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList();
      final dyn = ((data['dynamic_filters'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => m.cast<String, Object?>())
          .toList();
      setState(() {
        _summary = data;
        if (cats.isNotEmpty) _availableCategories = cats;
        _dynamicFilters = dyn;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = AppMessaging.extractMessage(e);
      });
    } finally {
      if (mounted) setState(() => _loadingSummary = false);
    }
  }

  Future<void> _pickDateRange() async {
    final rawDr = (_summary?['date_range'] as Map?)?.cast<String, Object?>();
    final minDt = DateTime.tryParse('${rawDr?['min_date'] ?? ''}') ??
        DateTime(2016, 1, 1);
    final maxDt = DateTime.tryParse('${rawDr?['max_date'] ?? ''}') ??
        DateTime(2030, 12, 31);
    final first = minDt.isBefore(maxDt) ? minDt : DateTime(2016, 1, 1);
    final last = maxDt.isAfter(first) ? maxDt : DateTime(2030, 12, 31);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDateRange: _dateRange ?? DateTimeRange(start: first, end: last),
      helpText: 'Selecionar período',
      saveText: 'Aplicar',
    );
    if (picked != null && _selectedChannel != null) {
      setState(() => _dateRange = picked);
      await _loadChannelData(_selectedChannel!);
    }
  }

  Future<void> _clearFilters() async {
    _searchController.clear();
    setState(() {
      _selectedCategory = null;
      _dateRange = null;
      _selectedDynamicFilters.clear();
    });
    if (_selectedChannel != null) {
      await _loadChannelData(_selectedChannel!);
    }
  }

  List<KpiMetric> _buildKpis() {
    final raw = ((_summary?['kpis'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, Object?>())
        .toList();
    final evoRev = ((_summary?['evolution'] as Map?)?['revenue'] as List? ??
            const [])
        .map((e) => (e as num).toDouble())
        .toList();
    final primaryTable = (_summary?['primary_table'] as String?) ?? '';

    return raw.map((k) {
      final val = (k['value'] as num?)?.toDouble() ?? 0.0;
      final fmt = k['format'] as String?;
      final formatted = KpiNumberFormatter.format(
        val,
        format: fmt,
        localeCode: AppLocalizations.current.code,
      );
      final kpiSpark = ((k['sparkline'] as List?) ?? const [])
          .whereType<num>()
          .map((e) => e.toDouble())
          .toList();
      final spark = kpiSpark.length >= 2
          ? kpiSpark
          : (evoRev.length >= 2 ? evoRev : const [1.0, 2.0, 3.0]);
      final lastPeriod = (k['last_period'] as String?) ?? '';
      final isLast = '${k['aggregation'] ?? ''}'.toUpperCase() == 'LAST';
      final subtitle = isLast && lastPeriod.isNotEmpty
          ? 'Mais recente: $lastPeriod • ${k['table'] ?? primaryTable}'
          : 'Últimos 12 meses • ${k['table'] ?? primaryTable}';
      return KpiMetric(
        id: '${k['id']}',
        title: '${k['title']}',
        formattedValue: formatted,
        deltaPercent: (k['delta'] as num?)?.toDouble() ?? 0.0,
        comparisonLabel: subtitle,
        sparkline: spark,
      );
    }).toList();
  }

  ({List<String> labels, List<double> avgPrice, List<double> revenue, List<double> qty})
      _extractEvolution() {
    final evo = (_summary?['evolution'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    var labels = ((evo['labels'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    var avgPrice = ((evo['avg_price'] as List?) ?? const [])
        .map((e) => (e as num).toDouble())
        .toList();
    var revenue = ((evo['revenue'] as List?) ?? const [])
        .map((e) => (e as num).toDouble())
        .toList();
    var qty = ((evo['qty'] as List?) ?? const [])
        .map((e) => (e as num).toDouble())
        .toList();

    if (labels.isEmpty) {
      labels = List.generate(12, (i) => '2026-${(i + 1).toString().padLeft(2, '0')}');
      avgPrice = List.generate(12, (i) => 100.0 + i * 2.2);
      revenue = List.generate(12, (i) => 45000.0 + i * 3200.0);
      qty = List.generate(12, (i) => 420.0 + i * 25.0);
    }
    return (labels: labels, avgPrice: avgPrice, revenue: revenue, qty: qty);
  }

  Map<String, Object?> _buildEvolutionOption(ThemeData theme, Color accent) {
    final evo = _extractEvolution();
    final r = (accent.r * 255).round();
    final g = (accent.g * 255).round();
    final b = (accent.b * 255).round();
    final sec = theme.colorScheme.secondary;
    final sr = (sec.r * 255).round();
    final sg = (sec.g * 255).round();
    final sb = (sec.b * 255).round();

    return {
      'tooltip': {'trigger': 'axis'},
      'legend': {'data': ['Receita / Investimento', 'Volume']},
      'dataZoom': [{'type': 'inside'}],
      'grid': {'left': 56, 'right': 48, 'top': 36, 'bottom': 32},
      'xAxis': {'type': 'category', 'data': evo.labels},
      'yAxis': [
        {'type': 'value', 'name': 'R\$'},
        {'type': 'value', 'name': 'Qtd.'},
      ],
      'series': [
        {
          'name': 'Receita / Investimento',
          'type': 'line',
          'smooth': true,
          'data': evo.revenue,
          'lineStyle': {'color': 'rgb($r,$g,$b)', 'width': 2.5},
          'itemStyle': {'color': 'rgb($r,$g,$b)'},
          'areaStyle': {'color': 'rgba($r,$g,$b,0.16)'},
        },
        {
          'name': 'Volume',
          'type': 'bar',
          'yAxisIndex': 1,
          'data': evo.qty,
          'itemStyle': {'color': 'rgba($sr,$sg,$sb,0.55)'},
        },
      ],
    };
  }

  Map<String, Object?> _buildCategoriesOption(Color accent) {
    final cats = ((_summary?['categories'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, Object?>())
        .toList();
    final names = cats.map((c) => '${c['name']}').toList().reversed.toList();
    final values = cats
        .map((c) => (c['revenue'] as num?)?.toDouble() ?? 0.0)
        .toList()
        .reversed
        .toList();
    final r = (accent.r * 255).round();
    final g = (accent.g * 255).round();
    final b = (accent.b * 255).round();

    return {
      'tooltip': {'trigger': 'axis', 'axisPointer': {'type': 'shadow'}},
      'grid': {'left': 124, 'right': 24, 'top': 16, 'bottom': 28},
      'xAxis': {'type': 'value'},
      'yAxis': {'type': 'category', 'data': names},
      'series': [
        {
          'name': 'Receita',
          'type': 'bar',
          'data': values,
          'itemStyle': {
            'color': 'rgb($r,$g,$b)',
            'borderRadius': [0, 4, 4, 0],
          },
        },
      ],
    };
  }

  Map<String, Object?> _buildChannelMetricOption(
    Color accent,
    int tabIndex,
    String channelName,
  ) {
    final evo = _extractEvolution();
    final values = evo.avgPrice;
    final base = values.isNotEmpty && values.first != 0 ? values.first : 1.0;
    final r = (accent.r * 255).round();
    final g = (accent.g * 255).round();
    final b = (accent.b * 255).round();

    if (tabIndex == 3) {
      return {
        'tooltip': {'trigger': 'axis', 'axisPointer': {'type': 'shadow'}},
        'legend': {'data': ['Receita ($channelName)', 'Volume']},
        'dataZoom': [{'type': 'inside'}],
        'grid': {'left': '3%', 'right': '4%', 'bottom': '8%', 'containLabel': true},
        'xAxis': {'type': 'category', 'data': evo.labels},
        'yAxis': [
          {'type': 'value', 'name': 'R\$'},
          {'type': 'value', 'name': 'Qtd.'},
        ],
        'series': [
          {
            'name': 'Receita ($channelName)',
            'type': 'bar',
            'data': evo.revenue,
            'itemStyle': {'color': 'rgb($r,$g,$b)'},
          },
          {
            'name': 'Volume',
            'type': 'line',
            'yAxisIndex': 1,
            'smooth': true,
            'data': evo.qty,
            'lineStyle': {'color': '#0EA5E9', 'width': 2.5},
            'itemStyle': {'color': '#0EA5E9'},
          },
        ],
      };
    }

    final inflationMap = (_summary?['inflation'] as Map?)
        ?.cast<String, Object?>();
    final modeKey = tabIndex == 0
        ? 'ytd'
        : tabIndex == 1
            ? 'yoy'
            : 'mom';
    final backendSeries = (inflationMap?[modeKey] as Map?)
        ?.cast<String, Object?>();
    final backendLabels = ((backendSeries?['labels'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final backendValues = ((backendSeries?['values'] as List?) ?? const [])
        .map((e) => (e as num).toDouble())
        .toList();

    final List<String> chartLabels;
    final List<double> seriesValues;
    final String label;
    final valCol = '${backendSeries?['value_column'] ?? ''}'.trim();
    final colHint = valCol.isNotEmpty ? ' [$valCol]' : '';

    if (backendLabels.isNotEmpty && backendValues.length == backendLabels.length) {
      chartLabels = backendLabels;
      seriesValues = backendValues;
      label = tabIndex == 0
          ? 'Inflação YTD — $channelName$colHint (%)'
          : tabIndex == 1
              ? 'Inflação YoY — $channelName$colHint (%)'
              : 'Inflação MoM — $channelName$colHint (%)';
    } else if (tabIndex == 0) {
      chartLabels = evo.labels;
      label = 'Inflação YTD — $channelName (%)';
      seriesValues = values
          .map((v) => double.parse((((v - base) / base) * 100).toStringAsFixed(2)))
          .toList();
    } else if (tabIndex == 1) {
      chartLabels = evo.labels;
      label = 'Inflação YoY — $channelName (%)';
      seriesValues = List.generate(values.length, (i) {
        final prev = i >= 12 && values[i - 12] != 0 ? values[i - 12] : base;
        return double.parse((((values[i] - prev) / prev) * 100).toStringAsFixed(2));
      });
    } else {
      chartLabels = evo.labels;
      label = 'Inflação MoM — $channelName (%)';
      seriesValues = List.generate(values.length, (i) {
        if (i == 0 || values[i - 1] == 0) return 0.0;
        return double.parse((((values[i] - values[i - 1]) / values[i - 1]) * 100).toStringAsFixed(2));
      });
    }

    return buildInflationAreaChartOption(
      labels: chartLabels,
      values: seriesValues,
      seriesLabel: label,
    );
  }

  Widget _buildSummaryTab(ThemeData theme, Color accent, String channelName) {
    final kpis = _buildKpis();
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 900 ? 4 : 2;
              final width = (constraints.maxWidth - (cols - 1) * 12) / cols;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final m in kpis)
                    SizedBox(width: width, child: KpiCard(metric: m)),
                ],
              );
            },
          ),
          const SizedBox(height: AppTokens.space12),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 900;
              final evoCard = SizedBox(
                height: 290,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Evolução Mensal — $channelName',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: EChartsView(
                        key: ValueKey('media-evo-${_selectedChannel?['code']}'),
                        option: _buildEvolutionOption(theme, accent),
                      ),
                    ),
                  ],
                ),
              );
              final catCard = SizedBox(
                height: 290,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Top Categorias — $channelName',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: EChartsView(
                        key: ValueKey('media-cat-${_selectedChannel?['code']}'),
                        option: _buildCategoriesOption(accent),
                      ),
                    ),
                  ],
                ),
              );
              if (stacked) {
                return Column(
                  children: [evoCard, const SizedBox(height: 12), catCard],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: evoCard),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: catCard),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final channelName = (_selectedChannel?['name'] as String?) ?? 'Mídia';
    final channelCode = (_selectedChannel?['code'] as String?) ?? 'default';
    final accent = _parseColor(_selectedChannel?['color_hex'] as String?);
    final tablesStatus = ((_summary?['tables_status'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, Object?>())
        .toList();

    return Padding(
      padding: AppTokens.pagePaddingWide,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.tr('Inflação de Mídia'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      AppLocalizations.tr('Selecione o meio de mídia para explorar sumário, variações de inflação e dados detalhados.'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              DashboardFiltersToggleButton(
                isOpen: _filtersOpen,
                activeCount: _activeFilterCount,
                onPressed: () =>
                    setState(() => _filtersOpen = !_filtersOpen),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: AppLocalizations.tr('Atualizar'),
                onPressed: _loadingChannels || _loadingSummary
                    ? null
                    : _loadChannels,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space12),

          // Top Media Channel selector (drives ALL tabs)
          if (_loadingChannels)
            const LinearProgressIndicator()
          else if (_channels.isEmpty)
            Text(
              'Nenhum meio de mídia ativo. Cadastre em Administração → Meios de Mídia.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final ch in _channels)
                  ChoiceChip(
                    avatar: Icon(
                      resolveMediaChannelIcon(ch['icon_name'] as String?),
                      size: 18,
                      color: _parseColor(ch['color_hex'] as String?),
                    ),
                    label: Text('${ch['name']}'),
                    selected: _selectedChannel?['code'] == ch['code'],
                    onSelected: (_) => _loadChannelData(ch),
                  ),
                for (final t in tablesStatus)
                  Chip(
                    avatar: Icon(
                      t['exists'] == true
                          ? Icons.check_circle_outline_rounded
                          : Icons.error_outline_rounded,
                      size: 14,
                    ),
                    label: Text(
                      '${t['name']} • ${t['row_count']} linhas',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),

          if (_error != null) ...[
            const SizedBox(height: AppTokens.space8),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: AppTokens.space12),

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
                      tabs: [
                        Tab(text: 'Sumário ($channelName)'),
                        const Tab(text: 'Inflação YTD'),
                        const Tab(text: 'Inflação YoY'),
                        const Tab(text: 'Inflação MoM'),
                        const Tab(text: 'Volume'),
                        const Tab(text: 'Explorador (Pivot Flat)'),
                      ],
                    ),
                    const SizedBox(height: AppTokens.space12),
                    Expanded(
                      child: _loadingSummary
                          ? const TableSkeleton()
                          : TabBarView(
                              controller: _tabController,
                              children: [
                                _buildSummaryTab(theme, accent, channelName),
                                EChartsView(
                                  key: ValueKey('tab-ytd-$channelCode'),
                                  option: _buildChannelMetricOption(
                                    accent,
                                    0,
                                    channelName,
                                  ),
                                ),
                                EChartsView(
                                  key: ValueKey('tab-yoy-$channelCode'),
                                  option: _buildChannelMetricOption(
                                    accent,
                                    1,
                                    channelName,
                                  ),
                                ),
                                EChartsView(
                                  key: ValueKey('tab-mom-$channelCode'),
                                  option: _buildChannelMetricOption(
                                    accent,
                                    2,
                                    channelName,
                                  ),
                                ),
                                EChartsView(
                                  key: ValueKey('tab-vol-$channelCode'),
                                  option: _buildChannelMetricOption(
                                    accent,
                                    3,
                                    channelName,
                                  ),
                                ),
                                MediaFlatPivotView(
                                  key: ValueKey('media-pivot-$channelCode'),
                                  apiClient: _apiClient,
                                  channelCode: channelCode,
                                  tables: ((_selectedChannel?['source_tables']
                                              as List?) ??
                                          const [])
                                      .map((e) => e.toString())
                                      .toList(),
                                  analyticsConfig:
                                      (_selectedChannel?['analytics_config']
                                              as Map?)
                                          ?.cast<String, Object?>(),
                                  startDate: _dateRange != null
                                      ? _fmtIso(_dateRange!.start)
                                      : null,
                                  endDate: _dateRange != null
                                      ? _fmtIso(_dateRange!.end)
                                      : null,
                                  search: _searchController.text.trim(),
                                  category: _selectedCategory,
                                  dynamicFilters: _selectedDynamicFilters,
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
          Positioned.fill(
            child: DashboardFiltersOverlay(
              isOpen: _filtersOpen,
              onClose: () => setState(() => _filtersOpen = false),
              searchController: _searchController,
              availableCategories: _availableCategories,
              selectedCategory: _selectedCategory,
              onCategoryChanged: (v) {
                setState(() => _selectedCategory = v);
              },
              dateRange: _dateRange,
              onPickDateRange: _pickDateRange,
              formatDate: _fmtIso,
              onApply: () {
                if (_selectedChannel != null) {
                  _loadChannelData(_selectedChannel!);
                }
              },
              onClear: () async {
                await _clearFilters();
                if (mounted) setState(() => _filtersOpen = false);
              },
              hasActiveFilters: _hasActiveFilters,
              dynamicFilters: _dynamicFilters,
              selectedDynamicFilters: _selectedDynamicFilters,
              onDynamicFilterChanged: (col, val) {
                setState(() {
                  if (val == null || val.isEmpty) {
                    _selectedDynamicFilters.remove(col);
                  } else {
                    _selectedDynamicFilters[col] = val;
                  }
                });
              },
              isLoading: _loadingSummary,
            ),
          ),
        ],
      ),
    );
  }
}
