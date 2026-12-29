import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../../domain/models/dashboard_metrics.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/echarts_view.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../core/widgets/media_channel_icons.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';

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
  List<Map<String, Object?>> _explorerRows = const [];

  bool _loadingChannels = false;
  bool _loadingSummary = false;
  String? _error;

  // Shared top filters applied across all tabs
  final TextEditingController _searchController = TextEditingController();
  String? _selectedCategory;
  DateTimeRange? _dateRange;
  List<String> _availableCategories = const [];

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

  bool get _hasActiveFilters =>
      _searchController.text.trim().isNotEmpty ||
      (_selectedCategory != null && _selectedCategory!.isNotEmpty) ||
      _dateRange != null;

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
      setState(() => _error = 'Erro ao carregar meios de mídia: $e');
    } finally {
      if (mounted) setState(() => _loadingChannels = false);
    }
  }

  Future<void> _loadChannelData(Map<String, Object?> channel) async {
    final code = (channel['code'] as String?) ?? 'default';
    final name = (channel['name'] as String?) ?? code;
    final tables = ((channel['source_tables'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();

    setState(() {
      _selectedChannel = channel;
      _loadingSummary = true;
      _error = null;
    });

    try {
      final data = await _apiClient.getMediaChannelSummary(
        channelCode: code,
        tables: tables.isEmpty ? const ['retail_price'] : tables,
        startDate: _dateRange != null ? _fmtIso(_dateRange!.start) : null,
        endDate: _dateRange != null ? _fmtIso(_dateRange!.end) : null,
        search: _searchController.text.trim(),
        category: _selectedCategory,
      );
      if (!mounted) return;
      final cats = ((data['available_categories'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList();
      setState(() {
        _summary = data;
        if (cats.isNotEmpty) _availableCategories = cats;
      });
      await _loadExplorerRows(
        (data['primary_table'] as String?) ?? 'retail_price',
        name,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erro ao carregar dados de $name: $e';
        _explorerRows = _buildMockExplorerRows(name);
      });
    } finally {
      if (mounted) setState(() => _loadingSummary = false);
    }
  }

  Future<void> _loadExplorerRows(String tableName, String channelName) async {
    try {
      final safeTable = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(tableName)
          ? tableName
          : 'retail_price';
      final rows = await _apiClient.executeQuery(
        safeTable.toLowerCase() == 'retail_price'
            ? "SELECT '$channelName' AS meio, product_id, product_category_name, "
                'CAST(month_year AS VARCHAR) AS month_year, qty, unit_price, '
                'total_price, freight_price, customers FROM retail_price LIMIT 2000'
            : "SELECT '$channelName' AS meio, * FROM $safeTable LIMIT 2000",
      );
      if (!mounted) return;
      setState(() => _explorerRows = rows);
    } catch (_) {
      if (!mounted) return;
      setState(() => _explorerRows = _buildMockExplorerRows(channelName));
    }
  }

  List<Map<String, Object?>> _buildMockExplorerRows(String channelName) {
    const categories = [
      'bed_bath_table',
      'watches_gifts',
      'health_beauty',
      'computers_accessories',
    ];
    final out = <Map<String, Object?>>[];
    for (var m = 0; m < 12; m++) {
      final month = (m + 1).toString().padLeft(2, '0');
      final unit = 90.0 + m * 2.4;
      final qty = 45 + ((m * 7) % 30);
      out.add({
        'meio': channelName,
        'month_year': '2026-$month-01',
        'categoria': categories[m % categories.length],
        'qty': qty,
        'unit_price': double.parse(unit.toStringAsFixed(2)),
        'total_price': double.parse((unit * qty).toStringAsFixed(2)),
        'customers': qty * 4,
      });
    }
    return out;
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
    final primaryTable = (_summary?['primary_table'] as String?) ?? 'retail_price';

    return raw.map((k) {
      final val = (k['value'] as num?)?.toDouble() ?? 0.0;
      final fmt = k['format'] as String?;
      final formatted = fmt == 'currency'
          ? 'R\$ ${val.toStringAsFixed(2)}'
          : val.round().toString();
      return KpiMetric(
        id: '${k['id']}',
        title: '${k['title']}',
        formattedValue: formatted,
        deltaPercent: (k['delta'] as num?)?.toDouble() ?? 0.0,
        comparisonLabel: 'Tabela: $primaryTable',
        sparkline: evoRev.length >= 2 ? evoRev : const [1, 2, 3],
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

    final List<double> seriesValues;
    final String label;
    if (tabIndex == 0) {
      label = 'Inflação YTD — $channelName (%)';
      seriesValues = values
          .map((v) => double.parse((((v - base) / base) * 100).toStringAsFixed(2)))
          .toList();
    } else if (tabIndex == 1) {
      label = 'Inflação YoY — $channelName (%)';
      seriesValues = List.generate(values.length, (i) {
        final prev = i >= 12 && values[i - 12] != 0 ? values[i - 12] : base;
        return double.parse((((values[i] - prev) / prev) * 100).toStringAsFixed(2));
      });
    } else {
      label = 'Inflação MoM — $channelName (%)';
      seriesValues = List.generate(values.length, (i) {
        if (i == 0 || values[i - 1] == 0) return 0.0;
        return double.parse((((values[i] - values[i - 1]) / values[i - 1]) * 100).toStringAsFixed(2));
      });
    }

    return {
      'tooltip': {'trigger': 'axis'},
      'legend': {'data': [label]},
      'dataZoom': [{'type': 'inside'}],
      'grid': {'left': '3%', 'right': '4%', 'bottom': '8%', 'containLabel': true},
      'xAxis': {
        'type': 'category',
        'boundaryGap': tabIndex == 2,
        'data': evo.labels,
      },
      'yAxis': {
        'type': 'value',
        'axisLabel': {'formatter': '{value}%'},
      },
      'series': [
        {
          'name': label,
          'type': tabIndex == 2 ? 'bar' : 'line',
          'smooth': true,
          'data': seriesValues,
          'lineStyle': {'color': 'rgb($r,$g,$b)', 'width': 3},
          'itemStyle': {'color': 'rgb($r,$g,$b)'},
          if (tabIndex != 2) 'areaStyle': {'color': 'rgba($r,$g,$b,0.16)'},
        },
      ],
    };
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
    final isMock = _summary?['is_mock'] == true;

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
                if (isMock)
                  const Chip(
                    avatar: Icon(Icons.science_outlined, size: 14),
                    label: Text('Mock: retail_price'),
                    visualDensity: VisualDensity.compact,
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

          const SizedBox(height: AppTokens.space8),

          // Shared filter bar applied to the selected media channel across tabs
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    hintText: 'Buscar categoria ou produto...',
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              if (_selectedChannel != null) {
                                _loadChannelData(_selectedChannel!);
                              }
                            },
                          )
                        : null,
                  ),
                  onSubmitted: (_) {
                    if (_selectedChannel != null) {
                      _loadChannelData(_selectedChannel!);
                    }
                  },
                ),
              ),
              if (_availableCategories.isNotEmpty)
                SizedBox(
                  width: 210,
                  child: DropdownButtonFormField<String?>(
                    initialValue: _selectedCategory,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Categoria',
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Todas as categorias'),
                      ),
                      for (final c in _availableCategories)
                        DropdownMenuItem<String?>(
                          value: c,
                          child: Text(c, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) {
                      setState(() => _selectedCategory = v);
                      if (_selectedChannel != null) {
                        _loadChannelData(_selectedChannel!);
                      }
                    },
                  ),
                ),
              OutlinedButton.icon(
                onPressed: _pickDateRange,
                icon: const Icon(Icons.date_range_rounded, size: 16),
                label: Text(
                  _dateRange == null
                      ? 'Período'
                      : '${_fmtIso(_dateRange!.start)} → ${_fmtIso(_dateRange!.end)}',
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: _selectedChannel == null || _loadingSummary
                    ? null
                    : () => _loadChannelData(_selectedChannel!),
                icon: const Icon(Icons.filter_alt_rounded, size: 16),
                label: const Text('Aplicar'),
              ),
              if (_hasActiveFilters)
                TextButton.icon(
                  onPressed: _clearFilters,
                  icon: const Icon(Icons.filter_alt_off_rounded, size: 16),
                  label: const Text('Limpar filtros'),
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
                        const Tab(text: 'Explorador (Perspective)'),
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
                                _explorerRows.isEmpty
                                    ? const Center(
                                        child: Text('Sem dados para exibir.'),
                                      )
                                    : PerspectiveViewerWidget(
                                        key: ValueKey(
                                          'media-perspective-$channelCode',
                                        ),
                                        data: _explorerRows,
                                        showFilterBar: true,
                                        initialFilterBarExpanded: true,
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
    );
  }
}
