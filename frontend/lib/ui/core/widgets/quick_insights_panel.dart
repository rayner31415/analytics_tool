import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../../../data/services/analytics_fastapi_client.dart';
import 'app_dropdown_menu.dart';
import 'echarts_view.dart';
import 'skeleton_loader.dart';

import '../l10n/app_localizations.dart';
/// Modular panel that fetches LLM-generated insights (markdown + LaTeX
/// formulas + ECharts chart) for a configurable DuckDB table.
class QuickInsightsPanel extends StatefulWidget {
  const QuickInsightsPanel({
    super.key,
    required this.fastapiClient,
    this.initialTable = 'retail_price',
  });

  final AnalyticsFastApiClient fastapiClient;
  final String initialTable;

  @override
  State<QuickInsightsPanel> createState() => _QuickInsightsPanelState();
}

class _QuickInsightsPanelState extends State<QuickInsightsPanel> {
  late String _selectedTable;
  List<String> _tables = const ['retail_price'];
  Map<String, Object?>? _insight;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedTable = widget.initialTable;
    _loadTablesAndInsights();
  }

  Future<void> _loadTablesAndInsights() async {
    try {
      final rawTables = await widget.fastapiClient.getTables();
      final names = rawTables
          .map((t) => (t['name'] ?? t['table'] ?? '').toString())
          .where((n) => n.isNotEmpty)
          .toList();
      if (mounted && names.isNotEmpty) {
        setState(() {
          _tables = names;
          if (!names.contains(_selectedTable)) {
            _selectedTable = names.first;
          }
        });
      }
    } catch (_) {}
    await _generate();
  }

  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.fastapiClient.getQuickInsights(
        tableName: _selectedTable,
      );
      if (!mounted) return;
      setState(() {
        _insight = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final markdown = (_insight?['markdown'] ?? '').toString();
    final chartOption =
        (_insight?['chart_option'] as Map?)?.cast<String, Object?>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AppDropdownMenu<String>(
                initialSelection: _tables.contains(_selectedTable)
                    ? _selectedTable
                    : null,
                labelText: AppLocalizations.tr('Base de dados'),
                entries: _tables
                    .map((t) => DropdownMenuEntry(value: t, label: t))
                    .toList(),
                onSelected: (v) {
                  if (v == null) return;
                  setState(() => _selectedTable = v);
                  _generate();
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: AppLocalizations.tr('Gerar novos insights'),
              onPressed: _loading ? null : _generate,
              icon: const Icon(Icons.auto_awesome_rounded),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SkeletonBox(height: 16),
                SizedBox(height: 8),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: 0.78,
                  child: SkeletonBox(height: 12),
                ),
                SizedBox(height: 6),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: 0.62,
                  child: SkeletonBox(height: 12),
                ),
                SizedBox(height: 14),
                SkeletonBox(height: 180, borderRadius: 12),
              ],
            ),
          )
        else if (_error != null)
          Text(
            'Erro ao gerar insights: $_error',
            style: TextStyle(color: theme.colorScheme.error),
          )
        else ...[
          if (markdown.isNotEmpty)
            GptMarkdown(markdown, useDollarSignsForLatex: true),
          if (chartOption != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 200,
              child: EChartsView(option: chartOption),
            ),
          ],
        ],
      ],
    );
  }
}
