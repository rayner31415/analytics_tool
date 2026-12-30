import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../../domain/models/dashboard_metrics.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../core/widgets/kpi_number_formatter.dart';
import '../../../core/widgets/media_channel_icons.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../widgets/dashboard_filters_overlay.dart';
import '../widgets/inflation_area_chart_option.dart';
import '../widgets/inflation_tab_layout.dart';
import '../widgets/media_flat_pivot_view.dart';
import '../widgets/summary_chart_pairs_grid.dart';
import '../widgets/volume_grid_view.dart';

/// Client-scoped Media Analytics dashboard.
///
/// The user selects a **Client** at the top, then picks one of the **Media Channels
/// linked to that client** in Administration (`Mídias por Cliente`). All 6 tabs
/// (`Sumário`, `Inflação YTD`, `Inflação YoY`, `Inflação MoM`, `Volume`, and
/// `Explorador (Perspective)`) reflect that client + channel + bound tables.
class ClientMediaDashboardView extends StatefulWidget {
  const ClientMediaDashboardView({
    super.key,
    required this.authClient,
  });

  final CoreDjangoClient authClient;

  @override
  State<ClientMediaDashboardView> createState() =>
      _ClientMediaDashboardViewState();
}

class _ClientMediaDashboardViewState extends State<ClientMediaDashboardView>
    with SingleTickerProviderStateMixin {
  late final AnalyticsFastApiClient _apiClient;
  late final TabController _tabController;

  List<Map<String, Object?>> _clients = const [];
  Map<String, Object?>? _selectedClient;
  List<Map<String, Object?>> _links = const [];
  Map<String, Object?>? _selectedLink;
  Map<String, Object?>? _summary;

  bool _loadingClients = false;
  bool _loadingSummary = false;
  bool _filtersOpen = false;
  String? _error;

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
      _loadClients();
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

  Map<String, Object?>? _analyticsConfig(Map<String, Object?>? link) {
    final effective = link?['effective_analytics_config'];
    if (effective is Map && effective.isNotEmpty) {
      return effective.cast<String, Object?>();
    }
    final own = link?['analytics_config'];
    if (own is Map && own.isNotEmpty) {
      return own.cast<String, Object?>();
    }
    final inherited = link?['media_channel_analytics_config'];
    if (inherited is Map) return inherited.cast<String, Object?>();
    return null;
  }

  List<String> _effectiveTables(Map<String, Object?> link) {
    final custom = ((link['source_tables'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();
    if (custom.isNotEmpty) return custom;
    final defaults = ((link['channel_default_tables'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();
    return defaults;
  }

  Future<void> _loadClients() async {
    setState(() {
      _loadingClients = true;
      _error = null;
    });
    try {
      final resp = await widget.authClient.getClients();
      if (!mounted) return;
      final clients = resp.items;
      final selected = _selectedClient != null &&
              clients.any((c) => c['id'] == _selectedClient!['id'])
          ? clients.firstWhere((c) => c['id'] == _selectedClient!['id'])
          : (clients.isNotEmpty ? clients.first : null);
      setState(() {
        _clients = clients;
        _selectedClient = selected;
      });
      if (selected != null) {
        await _loadLinksForClient(selected);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = AppMessaging.extractMessage(e));
    } finally {
      if (mounted) setState(() => _loadingClients = false);
    }
  }

  Future<void> _loadLinksForClient(Map<String, Object?> client) async {
    final clientId = client['id'] as int;
    setState(() {
      _selectedClient = client;
      _loadingSummary = true;
      _error = null;
      _links = const [];
      _selectedLink = null;
      _summary = null;
      _dynamicFilters = const [];
      _selectedDynamicFilters.clear();
    });
    try {
      final links = await widget.authClient.listClientMediaLinks(
        clientId: clientId,
        activeOnly: true,
      );
      if (!mounted) return;
      final first = links.isNotEmpty ? links.first : null;
      setState(() {
        _links = links;
        _selectedLink = first;
      });
      if (first != null) {
        await _loadLinkData(first, applyDefaults: true);
      } else {
        setState(() => _loadingSummary = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingSummary = false;
        _error = AppMessaging.extractMessage(e);
      });
    }
  }

  Future<void> _loadLinkData(
    Map<String, Object?> link, {
    bool applyDefaults = false,
  }) async {
    final channelCode = (link['media_channel_code'] as String?) ?? 'default';
    final clientCode = (_selectedClient?['code'] as String?) ?? 'cliente';
    final tables = _effectiveTables(link);
    final analyticsConfig = _analyticsConfig(link);

    setState(() {
      _selectedLink = link;
      _loadingSummary = true;
      _error = null;
      if (applyDefaults) {
        _selectedDynamicFilters.clear();
        final rawDefaults = analyticsConfig?['default_filters'];
        if (rawDefaults is Map) {
          rawDefaults.forEach((k, v) {
            final key = k.toString().trim();
            final val = v?.toString().trim() ?? '';
            if (key.isNotEmpty && val.isNotEmpty) {
              _selectedDynamicFilters[key] = val;
            }
          });
        }
      }
    });

    try {
      // Combine client + channel code so mock scale stays distinct per pair
      final data = await _apiClient.getMediaChannelSummary(
        channelCode: '${clientCode}_$channelCode',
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
    if (picked != null && _selectedLink != null) {
      setState(() => _dateRange = picked);
      await _loadLinkData(_selectedLink!);
    }
  }

  Future<void> _clearFilters() async {
    _searchController.clear();
    setState(() {
      _selectedCategory = null;
      _dateRange = null;
      _selectedDynamicFilters.clear();
    });
    if (_selectedLink != null) {
      await _loadLinkData(_selectedLink!);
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

  String? _inflationMainTitle(String modeKey) {
    final cfg = _analyticsConfig(_selectedLink);
    final pair = ((cfg?['inflation_pairs'] as Map?)?[modeKey] as Map?)
        ?.cast<String, Object?>();
    final raw = '${pair?['title'] ?? ''}'.trim();
    return raw.isNotEmpty ? raw : null;
  }

  Map<String, Object?> _buildChannelMetricOption(
    Color accent,
    int tabIndex,
    String titleLabel,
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
        'legend': {'data': ['Receita ($titleLabel)', 'Volume']},
        'dataZoom': [{'type': 'inside'}],
        'grid': {'left': '3%', 'right': '4%', 'bottom': '8%', 'containLabel': true},
        'xAxis': {'type': 'category', 'data': evo.labels},
        'yAxis': [
          {'type': 'value', 'name': 'R\$'},
          {'type': 'value', 'name': 'Qtd.'},
        ],
        'series': [
          {
            'name': 'Receita ($titleLabel)',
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
          ? 'Inflação YTD — $titleLabel$colHint (%)'
          : tabIndex == 1
              ? 'Inflação YoY — $titleLabel$colHint (%)'
              : 'Inflação MoM — $titleLabel$colHint (%)';
    } else if (tabIndex == 0) {
      chartLabels = evo.labels;
      label = 'Inflação YTD — $titleLabel (%)';
      seriesValues = values
          .map((v) => double.parse((((v - base) / base) * 100).toStringAsFixed(2)))
          .toList();
    } else if (tabIndex == 1) {
      chartLabels = evo.labels;
      label = 'Inflação YoY — $titleLabel (%)';
      seriesValues = List.generate(values.length, (i) {
        final prev = i >= 12 && values[i - 12] != 0 ? values[i - 12] : base;
        return double.parse((((values[i] - prev) / prev) * 100).toStringAsFixed(2));
      });
    } else {
      chartLabels = evo.labels;
      label = 'Inflação MoM — $titleLabel (%)';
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

  Widget _buildSummaryTab(ThemeData theme, Color accent, String pairLabel) {
    final kpis = _buildKpis();
    final summaryCharts = ((_summary?['summary_charts'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, Object?>())
        .toList();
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
          const SizedBox(height: AppTokens.space16),
          SummaryChartPairsGrid(
            pairs: summaryCharts,
            channelKey: pairLabel,
            accentColor: accent,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clientName = (_selectedClient?['name'] as String?) ?? 'Cliente';
    final channelName =
        (_selectedLink?['media_channel_name'] as String?) ?? 'Mídia';
    final channelCode =
        (_selectedLink?['media_channel_code'] as String?) ?? 'default';
    final pairKey = '${_selectedClient?['code'] ?? 'c'}_$channelCode';
    final pairLabel = '$clientName • $channelName';
    final accent = _parseColor(_selectedLink?['media_channel_color'] as String?);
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
                      AppLocalizations.tr('Análises por Cliente'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      AppLocalizations.tr('Selecione um cliente e explore os meios de mídia vinculados.'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (_clients.isNotEmpty)
                SizedBox(
                  width: 260,
                  child: DropdownButtonFormField<int?>(
                    initialValue: _selectedClient?['id'] as int?,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Cliente',
                      prefixIcon: Icon(Icons.business_center_outlined, size: 18),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                    ),
                    items: [
                      for (final c in _clients)
                        DropdownMenuItem<int?>(
                          value: c['id'] as int?,
                          child: Text(
                            '${c['name']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (id) {
                      if (id == null) return;
                      final cl = _clients.firstWhere((c) => c['id'] == id);
                      _loadLinksForClient(cl);
                    },
                  ),
                ),
              if (_selectedLink != null) ...[
                const SizedBox(width: 8),
                DashboardFiltersToggleButton(
                  isOpen: _filtersOpen,
                  activeCount: _activeFilterCount,
                  onPressed: () =>
                      setState(() => _filtersOpen = !_filtersOpen),
                ),
              ],
              const SizedBox(width: 8),
              IconButton(
                tooltip: AppLocalizations.tr('Atualizar'),
                onPressed: _loadingClients || _loadingSummary
                    ? null
                    : _loadClients,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space12),

          if (_loadingClients)
            const LinearProgressIndicator()
          else if (_clients.isEmpty)
            const SizedBox.shrink()
          else if (_links.isEmpty)
            Text(
              'Nenhum meio de mídia vinculado a $clientName. Configure em Administração → Mídias por Cliente.',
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
                for (final link in _links)
                  ChoiceChip(
                    avatar: Icon(
                      resolveMediaChannelIcon(
                        link['media_channel_icon'] as String?,
                      ),
                      size: 18,
                      color: _parseColor(link['media_channel_color'] as String?),
                    ),
                    label: Text('${link['media_channel_name']}'),
                    selected: _selectedLink?['id'] == link['id'],
                    onSelected: (_) =>
                        _loadLinkData(link, applyDefaults: true),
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
            child: !_loadingClients && _clients.isEmpty
                ? Card(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.lock_person_outlined,
                              size: 48,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Nenhum cliente disponível para o seu usuário',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Você não possui clientes atribuídos diretamente nem vinculados à sua agência. Solicite a liberação de acesso ao administrador em Administração → Clientes por Usuário.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : _selectedLink == null
                    ? Card(
                        child: Center(
                          child: Text(
                            _loadingSummary
                                ? 'Carregando vínculos...'
                                : 'Vincule meios de mídia a este cliente em Administração → Mídias por Cliente.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    : Card(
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
                                      _buildSummaryTab(theme, accent, pairLabel),
                                      InflationTabLayout(
                                        modeKey: 'ytd',
                                        channelKey: pairKey,
                                        mainTitle: _inflationMainTitle('ytd'),
                                        inflationOption:
                                            _buildChannelMetricOption(
                                          accent,
                                          0,
                                          pairLabel,
                                        ),
                                        extraCharts: (((_summary?['inflation_extra_charts']
                                                    as Map?)?['ytd'] as List?) ??
                                                const [])
                                            .whereType<Map>()
                                            .map((m) =>
                                                m.cast<String, Object?>())
                                            .toList(),
                                        accentColor: accent,
                                      ),
                                      InflationTabLayout(
                                        modeKey: 'yoy',
                                        channelKey: pairKey,
                                        mainTitle: _inflationMainTitle('yoy'),
                                        inflationOption:
                                            _buildChannelMetricOption(
                                          accent,
                                          1,
                                          pairLabel,
                                        ),
                                        extraCharts: (((_summary?['inflation_extra_charts']
                                                    as Map?)?['yoy'] as List?) ??
                                                const [])
                                            .whereType<Map>()
                                            .map((m) =>
                                                m.cast<String, Object?>())
                                            .toList(),
                                        accentColor: accent,
                                      ),
                                      InflationTabLayout(
                                        modeKey: 'mom',
                                        channelKey: pairKey,
                                        mainTitle: _inflationMainTitle('mom'),
                                        inflationOption:
                                            _buildChannelMetricOption(
                                          accent,
                                          2,
                                          pairLabel,
                                        ),
                                        extraCharts: (((_summary?['inflation_extra_charts']
                                                    as Map?)?['mom'] as List?) ??
                                                const [])
                                            .whereType<Map>()
                                            .map((m) =>
                                                m.cast<String, Object?>())
                                            .toList(),
                                        accentColor: accent,
                                      ),
                                      VolumeGridView(
                                        items: ((_summary?['volume_grid']
                                                    as List?) ??
                                                const [])
                                            .whereType<Map>()
                                            .map((m) =>
                                                m.cast<String, Object?>())
                                            .toList(),
                                        apiClient: _apiClient,
                                        channelKey: pairKey,
                                        accentColor: accent,
                                        fallbackTables:
                                            _effectiveTables(_selectedLink!),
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
                                      MediaFlatPivotView(
                                        key: ValueKey('cli-pivot-$pairKey'),
                                        apiClient: _apiClient,
                                        channelCode: pairKey,
                                        tables: _effectiveTables(_selectedLink!),
                                        analyticsConfig:
                                            _analyticsConfig(_selectedLink),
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
          if (_selectedLink != null)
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
                  if (_selectedLink != null) {
                    _loadLinkData(_selectedLink!);
                  }
                },
                onClear: () async {
                  await _clearFilters();
                  if (mounted) setState(() => _filtersOpen = false);
                },
                hasActiveFilters: _hasActiveFilters,
                dynamicFilters: _dynamicFilters,
                selectedDynamicFilters: _selectedDynamicFilters,
                onLoadFilterOptions: ({
                  required String column,
                  required String search,
                  required int offset,
                  required int limit,
                }) =>
                    _apiClient.getMediaFilterOptions(
                  tables: _effectiveTables(_selectedLink!),
                  column: column,
                  search: search,
                  offset: offset,
                  limit: limit,
                  analyticsConfig: _analyticsConfig(_selectedLink),
                ),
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

