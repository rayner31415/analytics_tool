import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../../domain/models/dashboard_metrics.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/echarts_view.dart';
import '../../../core/widgets/kpi_card.dart';

/// Modular summary dashboard widget for registered Media Channels.
///
/// Loads active `MediaChannel` entries from `core_django`, then queries
/// `analytics_fastapi` (`/api/media/summary`) using the channel's configured
/// DuckDB tables (defaulting to `retail_price` as mock data).
class MediaChannelsSummarySection extends StatefulWidget {
  const MediaChannelsSummarySection({
    super.key,
    required this.authClient,
  });

  final CoreDjangoClient authClient;

  @override
  State<MediaChannelsSummarySection> createState() =>
      _MediaChannelsSummarySectionState();
}

class _MediaChannelsSummarySectionState
    extends State<MediaChannelsSummarySection> {
  late final AnalyticsFastApiClient _apiClient;

  bool _loadingChannels = false;
  bool _loadingSummary = false;
  String? _error;
  List<Map<String, Object?>> _channels = const [];
  Map<String, Object?>? _selectedChannel;
  Map<String, Object?>? _summary;

  // Interactive mock/summary filters
  final TextEditingController _searchController = TextEditingController();
  String? _selectedCategory;
  DateTimeRange? _dateRange;
  List<String> _availableCategories = const [];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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
      await _loadSummary(_selectedChannel!);
    }
  }

  Future<void> _clearFilters() async {
    _searchController.clear();
    setState(() {
      _selectedCategory = null;
      _dateRange = null;
    });
    if (_selectedChannel != null) {
      await _loadSummary(_selectedChannel!);
    }
  }

  @override
  void initState() {
    super.initState();
    _apiClient = AnalyticsFastApiClient(authClient: widget.authClient);
    if (widget.authClient.isAuthenticated) {
      _loadChannels();
    }
  }

  Color _parseColor(String? hex) {
    final raw = (hex ?? '#6366F1').replaceAll('#', '').trim();
    if (raw.length == 6) {
      final v = int.tryParse('FF$raw', radix: 16);
      if (v != null) return Color(v);
    }
    return const Color(0xFF6366F1);
  }

  Future<void> _loadChannels() async {
    setState(() {
      _loadingChannels = true;
      _error = null;
    });
    try {
      final list = await widget.authClient.listMediaChannels(activeOnly: true);
      if (!mounted) return;
      final selected = list.isNotEmpty ? list.first : null;
      setState(() {
        _channels = list;
        _selectedChannel = selected;
      });
      if (selected != null) {
        await _loadSummary(selected);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao carregar meios de mídia: $e');
    } finally {
      if (mounted) setState(() => _loadingChannels = false);
    }
  }

  Future<void> _loadSummary(Map<String, Object?> channel) async {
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
        if (cats.isNotEmpty) {
          _availableCategories = cats;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao carregar sumário do meio: $e');
    } finally {
      if (mounted) setState(() => _loadingSummary = false);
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

  Map<String, Object?> _buildEvolutionOption(ThemeData theme, Color accent) {
    final evo = (_summary?['evolution'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    final labels = ((evo['labels'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final revenue = ((evo['revenue'] as List?) ?? const [])
        .map((e) => (e as num).toDouble())
        .toList();
    final qty = ((evo['qty'] as List?) ?? const [])
        .map((e) => (e as num).toDouble())
        .toList();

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
      'grid': {'left': 56, 'right': 48, 'top': 36, 'bottom': 32},
      'xAxis': {'type': 'category', 'data': labels},
      'yAxis': [
        {'type': 'value', 'name': 'R\$'},
        {'type': 'value', 'name': 'Qtd.'},
      ],
      'series': [
        {
          'name': 'Receita / Investimento',
          'type': 'line',
          'smooth': true,
          'data': revenue,
          'lineStyle': {'color': 'rgb($r,$g,$b)', 'width': 2.5},
          'itemStyle': {'color': 'rgb($r,$g,$b)'},
          'areaStyle': {'color': 'rgba($r,$g,$b,0.16)'},
        },
        {
          'name': 'Volume',
          'type': 'bar',
          'yAxisIndex': 1,
          'data': qty,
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
      'grid': {'left': 120, 'right': 24, 'top': 16, 'bottom': 28},
      'xAxis': {'type': 'value'},
      'yAxis': {'type': 'category', 'data': names},
      'series': [
        {
          'name': 'Receita',
          'type': 'bar',
          'data': values,
          'itemStyle': {'color': 'rgb($r,$g,$b)', 'borderRadius': [0, 4, 4, 0]},
        },
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = _parseColor(_selectedChannel?['color_hex'] as String?);
    final kpis = _buildKpis();
    final tablesStatus = ((_summary?['tables_status'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, Object?>())
        .toList();
    final isMock = _summary?['is_mock'] == true;

    if (_loadingChannels) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_channels.isEmpty) {
      return Center(
        child: Text(
          'Nenhum meio de mídia ativo. Cadastre em Administração → Meios de Mídia.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final ch in _channels)
              ChoiceChip(
                avatar: Icon(
                  Icons.campaign_rounded,
                  size: 16,
                  color: _parseColor(ch['color_hex'] as String?),
                ),
                label: Text('${ch['name']}'),
                selected: _selectedChannel?['code'] == ch['code'],
                onSelected: (_) => _loadSummary(ch),
              ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Atualizar meios de mídia',
              onPressed: _loadingSummary ? null : _loadChannels,
              icon: const Icon(Icons.refresh_rounded, size: 18),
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
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        ],
        const SizedBox(height: AppTokens.space8),
        // Filter bar (search, category, date range)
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
                              _loadSummary(_selectedChannel!);
                            }
                          },
                        )
                      : null,
                ),
                onSubmitted: (_) {
                  if (_selectedChannel != null) {
                    _loadSummary(_selectedChannel!);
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
                        child: Text(
                          c,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    setState(() => _selectedCategory = v);
                    if (_selectedChannel != null) {
                      _loadSummary(_selectedChannel!);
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
                  : () => _loadSummary(_selectedChannel!),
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
        const SizedBox(height: AppTokens.space12),
        if (_loadingSummary)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else
          Expanded(
            child: SingleChildScrollView(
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
                              'Evolução Mensal — ${_selectedChannel?['name'] ?? ''}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: EChartsView(
                                key: ValueKey(
                                  'media-evo-${_selectedChannel?['code']}',
                                ),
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
                              'Top Categorias',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: EChartsView(
                                key: ValueKey(
                                  'media-cat-${_selectedChannel?['code']}',
                                ),
                                option: _buildCategoriesOption(accent),
                              ),
                            ),
                          ],
                        ),
                      );
                      if (stacked) {
                        return Column(
                          children: [
                            evoCard,
                            const SizedBox(height: 12),
                            catCard,
                          ],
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
            ),
          ),
      ],
    );
  }
}

