import 'package:flutter/material.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/widgets/sql_editor.dart';

import '../../../core/l10n/app_localizations.dart';
const String _defaultSampleQuery = '''
SELECT
  u.id,
  u.name,
  u.email,
  COUNT(e.id) AS total_events,
  MAX(e.created_at) AS last_activity
FROM users u
LEFT JOIN analytics_events e ON e.user_id = u.id
WHERE u.active = TRUE
  AND e.created_at >= NOW() - INTERVAL '30 days'
GROUP BY u.id, u.name, u.email
ORDER BY total_events DESC
LIMIT 50;
''';

const Map<String, List<String>> _sampleDatabases = {
  'analytics_prod': [
    'users',
    'analytics_events',
    'sessions',
    'subscriptions',
    'invoices',
  ],
  'warehouse_dw': [
    'dim_customers',
    'dim_products',
    'fact_orders',
    'fact_revenue_daily',
  ],
  'staging': [
    'raw_webhooks',
    'raw_pageviews',
  ],
};

const List<Map<String, Object?>> _defaultSampleResults = [
  {
    'id': 1,
    'name': 'Ana Silva',
    'email': 'ana.silva@empresa.com',
    'total_events': 1420,
    'plan': 'Enterprise',
    'mrr': 2400.0,
  },
  {
    'id': 2,
    'name': 'Bruno Costa',
    'email': 'bruno.costa@empresa.com',
    'total_events': 980,
    'plan': 'Pro',
    'mrr': 490.0,
  },
  {
    'id': 3,
    'name': 'Carla Mendes',
    'email': 'carla.mendes@empresa.com',
    'total_events': 765,
    'plan': 'Pro',
    'mrr': 490.0,
  },
  {
    'id': 4,
    'name': 'Daniel Rocha',
    'email': 'daniel.rocha@empresa.com',
    'total_events': 540,
    'plan': 'Starter',
    'mrr': 99.0,
  },
  {
    'id': 5,
    'name': 'Eduarda Lima',
    'email': 'eduarda.lima@empresa.com',
    'total_events': 312,
    'plan': 'Enterprise',
    'mrr': 2400.0,
  },
];

class _SqlTab {
  _SqlTab({
    required this.id,
    required this.title,
    required this.sql,
    required this.results,
  });

  final String id;
  String title;
  String sql;
  List<Map<String, Object?>> results;
  bool isLoading = false;
}

/// Page for authoring and previewing SQL queries with the CodeMirror 6 [SqlEditor],
/// database treeview sidebar, multitab support, and [PerspectiveViewerWidget] results.
class SqlEditorView extends StatefulWidget {
  const SqlEditorView({super.key});

  @override
  State<SqlEditorView> createState() => _SqlEditorViewState();
}

class _SqlEditorViewState extends State<SqlEditorView> {
  final List<_SqlTab> _tabs = [
    _SqlTab(
      id: 'tab-1',
      title: 'Query 1',
      sql: _defaultSampleQuery,
      results: _defaultSampleResults,
    ),
  ];

  int _activeTabIndex = 0;
  int _tabCounter = 1;
  bool _readOnly = false;
  String? _selectedTable;
  double _editorRatio = 0.45;

  _SqlTab get _activeTab => _tabs[_activeTabIndex];

  void _addTab() {
    _tabCounter++;
    setState(() {
      _tabs.add(
        _SqlTab(
          id: 'tab-$_tabCounter',
          title: 'Query $_tabCounter',
          sql: 'SELECT *\nFROM analytics_prod.users\nLIMIT 50;\n',
          results: _defaultSampleResults,
        ),
      );
      _activeTabIndex = _tabs.length - 1;
    });
  }

  void _closeTab(int index) {
    if (_tabs.length <= 1) return;
    setState(() {
      _tabs.removeAt(index);
      if (_activeTabIndex >= _tabs.length) {
        _activeTabIndex = _tabs.length - 1;
      } else if (_activeTabIndex > index) {
        _activeTabIndex--;
      }
    });
  }

  Future<void> _renameTab(int index) async {
    var draft = _tabs[index].title;
    final newName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(AppLocalizations.tr('Renomear aba')),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          decoration: InputDecoration(
            labelText: AppLocalizations.tr('Nome da aba'),
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => draft = value,
          onFieldSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(AppLocalizations.tr('Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(draft),
            child: Text(AppLocalizations.tr('Salvar')),
          ),
        ],
      ),
    );

    final trimmed = newName?.trim();
    if (trimmed != null && trimmed.isNotEmpty && mounted) {
      setState(() => _tabs[index].title = trimmed);
    }
  }

  Future<void> _runQuery() async {
    final tab = _activeTab;
    final trimmed = tab.sql.trim();
    if (trimmed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.tr('Digite uma consulta SQL para executar.'))),
      );
      return;
    }
    if (tab.isLoading) return;

    setState(() => tab.isLoading = true);

    // Simula chamada assíncrona ao backend
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (!mounted) return;

    setState(() {
      tab.isLoading = false;
      tab.results = List<Map<String, Object?>>.from(_defaultSampleResults);
    });

    final lines = trimmed.split('\n').length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Consulta executada (${tab.title}: $lines linhas).',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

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
                      AppLocalizations.tr('SQL Editor'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      AppLocalizations.tr('Editor SQL multitab com CodeMirror 6 e visualização Perspective.'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              FilterChip(
                label: Text(AppLocalizations.tr('Somente leitura')),
                selected: _readOnly,
                onSelected: (value) => setState(() => _readOnly = value),
              ),
              const SizedBox(width: AppTokens.space8),
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _activeTab.sql = _defaultSampleQuery;
                }),
                icon: const Icon(Icons.restore_rounded, size: 18),
                label: const Text('Exemplo'),
              ),
              const SizedBox(width: AppTokens.space8),
              FilledButton.icon(
                onPressed: _activeTab.isLoading ? null : _runQuery,
                icon: _activeTab.isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(_activeTab.isLoading ? 'Executando...' : 'Executar'),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space16),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 260,
                  child: Card(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppTokens.space12,
                            vertical: AppTokens.space12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.storage_rounded,
                                size: 18,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: AppTokens.space8),
                              Text(
                                AppLocalizations.tr('Bancos de Dados'),
                                style: theme.textTheme.titleSmall,
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppTokens.space4,
                            ),
                            children: [
                              for (final entry in _sampleDatabases.entries)
                                ExpansionTile(
                                  initiallyExpanded:
                                      entry.key == _sampleDatabases.keys.first,
                                  leading: const Icon(
                                    Icons.dns_outlined,
                                    size: 18,
                                  ),
                                  title: Text(
                                    entry.key,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  childrenPadding: const EdgeInsets.only(
                                    left: AppTokens.space12,
                                  ),
                                  children: [
                                    for (final table in entry.value)
                                      ListTile(
                                        dense: true,
                                        selected: _selectedTable ==
                                            '${entry.key}.$table',
                                        leading: const Icon(
                                          Icons.table_chart_outlined,
                                          size: 16,
                                        ),
                                        title: Text(
                                          table,
                                          style: theme.textTheme.bodySmall,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        onTap: () {
                                          final fullName =
                                              '${entry.key}.$table';
                                          setState(() {
                                            _selectedTable = fullName;
                                            _activeTab.sql =
                                                'SELECT *\nFROM $fullName\nLIMIT 50;\n';
                                          });
                                        },
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: AppTokens.space12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTabBar(theme),
                      const SizedBox(height: AppTokens.space8),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            const dividerHeight = 12.0;
                            final availableHeight =
                                (constraints.maxHeight - dividerHeight)
                                    .clamp(120.0, double.infinity);
                            final editorHeight = availableHeight * _editorRatio;
                            final resultsHeight =
                                availableHeight - editorHeight;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  height: editorHeight,
                                  child: SqlEditor(
                                    key: ValueKey(_activeTab.id),
                                    value: _activeTab.sql,
                                    readOnly: _readOnly,
                                    onChanged: (value) =>
                                        _activeTab.sql = value,
                                    onExecute: (value) {
                                      _activeTab.sql = value;
                                      _runQuery();
                                    },
                                  ),
                                ),
                                MouseRegion(
                                  cursor: SystemMouseCursors.resizeRow,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onVerticalDragUpdate: (details) {
                                      setState(() {
                                        _editorRatio = (_editorRatio +
                                                details.delta.dy /
                                                    availableHeight)
                                            .clamp(0.2, 0.8);
                                      });
                                    },
                                    child: SizedBox(
                                      height: dividerHeight,
                                      child: Center(
                                        child: Container(
                                          width: 48,
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: theme
                                                .colorScheme.outlineVariant,
                                            borderRadius:
                                                BorderRadius.circular(2),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  height: resultsHeight,
                                  child: Card(
                                    clipBehavior: Clip.antiAlias,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: AppTokens.space12,
                                            vertical: AppTokens.space8,
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                Icons.table_view_rounded,
                                                size: 18,
                                                color:
                                                    theme.colorScheme.primary,
                                              ),
                                              const SizedBox(
                                                  width: AppTokens.space8),
                                              Text(
                                                'Resultados (${_activeTab.results.length} linhas)',
                                                style:
                                                    theme.textTheme.titleSmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Divider(height: 1),
                                        Expanded(
                                          child: _activeTab.isLoading
                                              ? const TableSkeleton()
                                              : PerspectiveViewerWidget(
                                                  key: ValueKey(
                                                      'perspective-${_activeTab.id}'),
                                                  data: _activeTab.results,
                                                ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(ThemeData theme) {
    return SizedBox(
      height: 38,
      child: Row(
        children: [
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _tabs.length,
              separatorBuilder: (_, _) => const SizedBox(width: AppTokens.space8),
              itemBuilder: (context, index) {
                final tab = _tabs[index];
                final isActive = index == _activeTabIndex;
                return Tooltip(
                  message: AppLocalizations.tr('Clique duas vezes para renomear'),
                  child: GestureDetector(
                    onDoubleTap: () => _renameTab(index),
                    child: InputChip(
                      selected: isActive,
                      label: Text(tab.title),
                      onPressed: () => setState(() => _activeTabIndex = index),
                      onDeleted:
                          _tabs.length > 1 ? () => _closeTab(index) : null,
                      deleteIcon: const Icon(Icons.close_rounded, size: 16),
                      showCheckmark: false,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: AppTokens.space8),
          IconButton.outlined(
            tooltip: AppLocalizations.tr('Nova aba'),
            onPressed: _addTab,
            icon: const Icon(Icons.add_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}
