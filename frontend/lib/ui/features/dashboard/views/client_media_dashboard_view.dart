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

/// Client-scoped Media Analytics dashboard (mocked on `retail_price` by default).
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
  List<Map<String, Object?>> _explorerRows = const [];

  bool _loadingClients = false;
  bool _loadingSummary = false;
  String? _error;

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

  bool get _hasActiveFilters =>
      _searchController.text.trim().isNotEmpty ||
      (_selectedCategory != null && _selectedCategory!.isNotEmpty) ||
      _dateRange != null;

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
    return defaults.isNotEmpty ? defaults : const ['retail_price'];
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
      setState(() => _error = 'Erro ao carregar clientes: $e');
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
      _explorerRows = const [];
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
        await _loadLinkData(first);
      } else {
        setState(() => _loadingSummary = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingSummary = false;
        _error = 'Erro ao carregar meios vinculados ao cliente: $e';
      });
    }
  }

  Future<void> _loadLinkData(Map<String, Object?> link) async {
    final channelCode = (link['media_channel_code'] as String?) ?? 'default';
    final channelName = (link['media_channel_name'] as String?) ?? channelCode;
    final clientCode = (_selectedClient?['code'] as String?) ?? 'cliente';
    final clientName = (_selectedClient?['name'] as String?) ?? clientCode;
    final tables = _effectiveTables(link);

    setState(() {
      _selectedLink = link;
      _loadingSummary = true;
      _error = null;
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
        clientName,
        channelName,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erro ao carregar dados de $channelName para $clientName: $e';
        _explorerRows = _buildMockExplorerRows(clientName, channelName);
      });
    } finally {
      if (mounted) setState(() => _loadingSummary = false);
    }
  }

  Future<void> _loadExplorerRows(
    String tableName,
    String clientName,
    String channelName,
  ) async {
    try {
      final safeTable = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(tableName)
          ? tableName
          : 'retail_price';
      final safeClient = clientName.replaceAll("'", "''");
      final safeChannel = channelName.replaceAll("'", "''");
      final rows = await _apiClient.executeQuery(
        safeTable.toLowerCase() == 'retail_price'
            ? "SELECT '$safeClient' AS cliente, '$safeChannel' AS meio, "
                'product_id, product_category_name, '
                'CAST(month_year AS VARCHAR) AS month_year, qty, unit_price, '
                'total_price, freight_price, customers FROM retail_price LIMIT 2000'
            : "SELECT '$safeClient' AS cliente, '$safeChannel' AS meio, * FROM $safeTable LIMIT 2000",
      );
      if (!mounted) return;
      setState(() => _explorerRows = rows);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _explorerRows = _buildMockExplorerRows(clientName, channelName),
      );
    }
  }

  List<Map<String, Object?>> _buildMockExplorerRows(
    String clientName,
    String channelName,
  ) {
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
        'cliente': clientName,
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

    final List<double> seriesValues;
    final String label;
    if (tabIndex == 0) {
      label = 'Inflação YTD — $titleLabel (%)';
      seriesValues = values
          .map((v) => double.parse((((v - base) / base) * 100).toStringAsFixed(2)))
          .toList();
    } else if (tabIndex == 1) {
      label = 'Inflação YoY — $titleLabel (%)';
      seriesValues = List.generate(values.length, (i) {
        final prev = i >= 12 && values[i - 12] != 0 ? values[i - 12] : base;
        return double.parse((((values[i] - prev) / prev) * 100).toStringAsFixed(2));
      });
    } else {
      label = 'Inflação MoM — $titleLabel (%)';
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

  Widget _buildSummaryTab(ThemeData theme, Color accent, String pairLabel) {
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
                      'Evolução Mensal — $pairLabel',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: EChartsView(
                        key: ValueKey('cli-evo-$pairLabel'),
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
                      'Top Categorias — $pairLabel',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: EChartsView(
                        key: ValueKey('cli-cat-$pairLabel'),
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
                    onSelected: (_) => _loadLinkData(link),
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

          if (_selectedLink != null) ...[
            const SizedBox(height: AppTokens.space8),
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
                                if (_selectedLink != null) {
                                  _loadLinkData(_selectedLink!);
                                }
                              },
                            )
                          : null,
                    ),
                    onSubmitted: (_) {
                      if (_selectedLink != null) _loadLinkData(_selectedLink!);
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
                        if (_selectedLink != null) _loadLinkData(_selectedLink!);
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
                  onPressed: _selectedLink == null || _loadingSummary
                      ? null
                      : () => _loadLinkData(_selectedLink!),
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
          ],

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
                                      _buildSummaryTab(theme, accent, pairLabel),
                                      EChartsView(
                                        key: ValueKey('cli-ytd-$pairKey'),
                                        option: _buildChannelMetricOption(
                                          accent,
                                          0,
                                          pairLabel,
                                        ),
                                      ),
                                      EChartsView(
                                        key: ValueKey('cli-yoy-$pairKey'),
                                        option: _buildChannelMetricOption(
                                          accent,
                                          1,
                                          pairLabel,
                                        ),
                                      ),
                                      EChartsView(
                                        key: ValueKey('cli-mom-$pairKey'),
                                        option: _buildChannelMetricOption(
                                          accent,
                                          2,
                                          pairLabel,
                                        ),
                                      ),
                                      EChartsView(
                                        key: ValueKey('cli-vol-$pairKey'),
                                        option: _buildChannelMetricOption(
                                          accent,
                                          3,
                                          pairLabel,
                                        ),
                                      ),
                                      _explorerRows.isEmpty
                                          ? const Center(
                                              child: Text(
                                                'Sem dados para exibir.',
                                              ),
                                            )
                                          : PerspectiveViewerWidget(
                                              key: ValueKey(
                                                'cli-perspective-$pairKey',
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

