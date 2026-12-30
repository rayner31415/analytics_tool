import 'package:flutter/material.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/messaging/app_messaging.dart';

class _AuditCategoryTab {
  const _AuditCategoryTab({
    required this.key,
    required this.label,
    required this.icon,
    this.summaryKey,
    this.accent,
  });

  final String key;
  final String label;
  final IconData icon;
  final String? summaryKey;
  final Color? accent;
}

class _TabQueryState {
  _TabQueryState();

  final TextEditingController searchCtrl = TextEditingController();
  String search = '';
  String method = 'ALL';
  int page = 1;
  int pageSize = 25;
  bool loading = false;
  bool loadedOnce = false;
  String? error;
  PaginatedResponse data = const PaginatedResponse(
    items: [],
    count: 0,
    hasNext: false,
    hasPrevious: false,
  );

  void dispose() {
    searchCtrl.dispose();
  }
}

/// Multi-tab, paginated, searchable AuditLog table displaying every field
/// across: Ações, Consultas SQL, Notebooks, Erros, and Ações Maliciosas.
class AuditLogsMultitabCard extends StatefulWidget {
  const AuditLogsMultitabCard({
    super.key,
    required this.authClient,
    required this.summary,
    required this.onInspectUser,
    this.initialCategory,
  });

  final CoreDjangoClient authClient;
  final Map<String, Object?> summary;
  final ValueChanged<int> onInspectUser;
  final String? initialCategory;

  @override
  State<AuditLogsMultitabCard> createState() => AuditLogsMultitabCardState();
}

class AuditLogsMultitabCardState extends State<AuditLogsMultitabCard>
    with SingleTickerProviderStateMixin {
  static const List<String> _httpMethods = [
    'ALL',
    'GET',
    'POST',
    'PUT',
    'PATCH',
    'DELETE',
  ];
  static const List<int> _pageSizes = [15, 25, 50, 100];

  static const List<_AuditCategoryTab> _tabs = [
    _AuditCategoryTab(
      key: 'all',
      label: 'Ações',
      icon: Icons.history_rounded,
      summaryKey: 'total_events',
    ),
    _AuditCategoryTab(
      key: 'sql',
      label: 'Consultas SQL',
      icon: Icons.storage_rounded,
      summaryKey: 'sql_queries_count',
      accent: Color(0xFF0284C7),
    ),
    _AuditCategoryTab(
      key: 'notebooks',
      label: 'Notebooks',
      icon: Icons.science_outlined,
      summaryKey: 'notebook_events_count',
      accent: Color(0xFF7C3AED),
    ),
    _AuditCategoryTab(
      key: 'errors',
      label: 'Erros',
      icon: Icons.error_outline_rounded,
      summaryKey: 'total_errors',
      accent: Color(0xFFD97706),
    ),
    _AuditCategoryTab(
      key: 'malicious',
      label: 'Ações Maliciosas',
      icon: Icons.gpp_bad_outlined,
      summaryKey: 'malicious_attempts',
      accent: Color(0xFFDC2626),
    ),
  ];

  late final TabController _tabController;
  final Map<String, _TabQueryState> _states = {
    for (final t in _tabs) t.key: _TabQueryState(),
  };

  @override
  void initState() {
    super.initState();
    final initialIdx = _tabs
        .indexWhere((t) => t.key == (widget.initialCategory ?? 'all'))
        .clamp(0, _tabs.length - 1);
    _tabController = TabController(
      length: _tabs.length,
      vsync: this,
      initialIndex: initialIdx,
    );
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      final tab = _tabs[_tabController.index];
      final st = _states[tab.key]!;
      if (!st.loadedOnce && !st.loading) {
        _fetchTab(tab.key);
      } else {
        setState(() {});
      }
    });
    _fetchTab(_tabs[initialIdx].key);
  }

  @override
  void dispose() {
    _tabController.dispose();
    for (final st in _states.values) {
      st.dispose();
    }
    super.dispose();
  }

  /// Refreshes the currently visible tab (called from parent refresh button).
  Future<void> refreshActiveTab() async {
    await _fetchTab(_tabs[_tabController.index].key);
  }

  Future<void> _fetchTab(String categoryKey) async {
    final st = _states[categoryKey]!;
    setState(() {
      st.loading = true;
      st.error = null;
    });
    try {
      final resp = await widget.authClient.getAuditLogs(
        page: st.page,
        pageSize: st.pageSize,
        search: st.search,
        method: st.method,
        category: categoryKey,
      );
      if (!mounted) return;
      setState(() {
        st.data = resp;
        st.loadedOnce = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => st.error = 'Erro ao carregar registros: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) {
        setState(() => st.loading = false);
      }
    }
  }

  int? _badgeCount(_AuditCategoryTab tab) {
    final st = _states[tab.key]!;
    if (st.loadedOnce && st.search.isEmpty && st.method == 'ALL') {
      return st.data.count;
    }
    if (tab.summaryKey != null) {
      final raw = widget.summary[tab.summaryKey!];
      if (raw is num) return raw.toInt();
    }
    return null;
  }

  Color _methodColor(String method) {
    switch (method.toUpperCase()) {
      case 'GET':
        return const Color(0xFF0284C7);
      case 'POST':
        return const Color(0xFF16A34A);
      case 'PUT':
      case 'PATCH':
        return const Color(0xFFD97706);
      case 'DELETE':
        return const Color(0xFFDC2626);
      default:
        return const Color(0xFF64748B);
    }
  }

  Color _statusColor(int status) {
    if (status >= 500) return const Color(0xFFDC2626);
    if (status >= 400) return const Color(0xFFD97706);
    if (status >= 300) return const Color(0xFF0284C7);
    return const Color(0xFF16A34A);
  }

  Color _eventColor(String eventType) {
    final lower = eventType.toLowerCase();
    if (lower.contains('malicious') || lower.contains('unauthorized')) {
      return const Color(0xFFDC2626);
    }
    if (lower.contains('error')) return const Color(0xFFD97706);
    if (lower.contains('notebook')) return const Color(0xFF7C3AED);
    if (lower.contains('sql')) return const Color(0xFF0284C7);
    return const Color(0xFF64748B);
  }

  String _formatTimestamp(Object? raw) {
    if (raw == null) return '-';
    final parsed = DateTime.tryParse('$raw')?.toLocal();
    if (parsed == null) return '$raw';
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${p2(parsed.day)}/${p2(parsed.month)}/${parsed.year} '
        '${p2(parsed.hour)}:${p2(parsed.minute)}:${p2(parsed.second)}';
  }

  void _showDetailsDialog(Map<String, Object?> log) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.info_outline_rounded, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Registro de Auditoria #${log['id'] ?? '-'}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _DetailRow('ID', '${log['id'] ?? '-'}'),
                _DetailRow('Data / Hora', _formatTimestamp(log['created_at'])),
                _DetailRow(
                  'Usuário',
                  '${log['user_email'] ?? 'Anônimo'} (ID: ${log['user'] ?? '-'})',
                ),
                _DetailRow('Método HTTP', '${log['method'] ?? '-'}'),
                _DetailRow('Status HTTP', '${log['status_code'] ?? '-'}'),
                _DetailRow('Tipo de Evento', '${log['event_type'] ?? '-'}'),
                _DetailRow('Endereço IP', '${log['ip_address'] ?? '-'}'),
                _DetailRow('Rota (Path)', '${log['path'] ?? '-'}'),
                const SizedBox(height: 10),
                Text(
                  'Detalhes',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  child: SelectableText(
                    (log['details'] ?? '').toString().trim().isEmpty
                        ? '(sem detalhes adicionais)'
                        : '${log['details']}',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Multitab bar
          Container(
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorWeight: 2.5,
              tabs: [
                for (final tab in _tabs)
                  Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          tab.icon,
                          size: 16,
                          color: tab.accent,
                        ),
                        const SizedBox(width: 6),
                        Text(tab.label),
                        if (_badgeCount(tab) != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: (tab.accent ?? cs.primary)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${_badgeCount(tab)}',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: tab.accent ?? cs.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),

          // Tab content views
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                for (final tab in _tabs) _buildTabBody(theme, tab),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody(ThemeData theme, _AuditCategoryTab tab) {
    final cs = theme.colorScheme;
    final st = _states[tab.key]!;
    final totalPages =
        st.data.count == 0 ? 1 : ((st.data.count + st.pageSize - 1) ~/ st.pageSize);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Search + method filters + refresh toolbar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(
              bottom: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.35),
              ),
            ),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 300,
                height: 36,
                child: TextField(
                  controller: st.searchCtrl,
                  onSubmitted: (v) {
                    st.search = v.trim();
                    st.page = 1;
                    _fetchTab(tab.key);
                  },
                  decoration: InputDecoration(
                    hintText: 'Buscar e-mail, rota, evento, detalhes, IP...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 17),
                    suffixIcon: st.searchCtrl.text.isNotEmpty || st.search.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 15),
                            onPressed: () {
                              st.searchCtrl.clear();
                              st.search = '';
                              st.page = 1;
                              _fetchTab(tab.key);
                            },
                          )
                        : null,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: () {
                  st.search = st.searchCtrl.text.trim();
                  st.page = 1;
                  _fetchTab(tab.key);
                },
                icon: const Icon(Icons.search_rounded, size: 15),
                label: const Text('Buscar'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
              for (final m in _httpMethods)
                ChoiceChip(
                  label: Text(m == 'ALL' ? 'Todos' : m),
                  selected: st.method == m,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) {
                    st.method = m;
                    st.page = 1;
                    _fetchTab(tab.key);
                  },
                ),
              IconButton(
                tooltip: 'Atualizar aba',
                visualDensity: VisualDensity.compact,
                onPressed: st.loading ? null : () => _fetchTab(tab.key),
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
            ],
          ),
        ),

        // Full-field paginated DataTable
        Expanded(
          child: st.loading
              ? const TableSkeleton(rows: 8, columns: 8)
              : st.error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          st.error!,
                          style: TextStyle(color: cs.error),
                        ),
                      ),
                    )
                  : st.data.items.isEmpty
                      ? Center(
                          child: Text(
                            'Nenhum registro encontrado em ${tab.label}.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        )
                      : Scrollbar(
                          thumbVisibility: true,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                headingRowHeight: 38,
                                dataRowMinHeight: 40,
                                dataRowMaxHeight: 54,
                                columnSpacing: 18,
                                horizontalMargin: 14,
                                headingRowColor: WidgetStatePropertyAll(
                                  cs.surfaceContainerHighest.withValues(alpha: 0.4),
                                ),
                                columns: const [
                                  DataColumn(label: Text('ID')),
                                  DataColumn(label: Text('Data / Hora')),
                                  DataColumn(label: Text('Usuário')),
                                  DataColumn(label: Text('User ID')),
                                  DataColumn(label: Text('Método')),
                                  DataColumn(label: Text('Tipo de Evento')),
                                  DataColumn(label: Text('Status')),
                                  DataColumn(label: Text('Rota (Path)')),
                                  DataColumn(label: Text('IP')),
                                  DataColumn(label: Text('Detalhes')),
                                  DataColumn(label: Text('Ações')),
                                ],
                                rows: [
                                  for (final log in st.data.items)
                                    _buildRow(theme, log),
                                ],
                              ),
                            ),
                          ),
                        ),
        ),

        // Pagination footer
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            border: Border(
              top: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${st.data.count} registros • Página ${st.page} de $totalPages',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Por página:',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 6),
                  DropdownButton<int>(
                    value: st.pageSize,
                    isDense: true,
                    underline: const SizedBox.shrink(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                    items: [
                      for (final sz in _pageSizes)
                        DropdownMenuItem(value: sz, child: Text('$sz')),
                    ],
                    onChanged: (next) {
                      if (next == null || next == st.pageSize) return;
                      st.pageSize = next;
                      st.page = 1;
                      _fetchTab(tab.key);
                    },
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Primeira página',
                    onPressed: st.page > 1 && !st.loading
                        ? () {
                            st.page = 1;
                            _fetchTab(tab.key);
                          }
                        : null,
                    icon: const Icon(Icons.first_page_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    tooltip: 'Página anterior',
                    onPressed: st.data.hasPrevious && !st.loading
                        ? () {
                            st.page = (st.page - 1).clamp(1, totalPages);
                            _fetchTab(tab.key);
                          }
                        : null,
                    icon: const Icon(Icons.chevron_left_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    tooltip: 'Próxima página',
                    onPressed: st.data.hasNext && !st.loading
                        ? () {
                            st.page = (st.page + 1).clamp(1, totalPages);
                            _fetchTab(tab.key);
                          }
                        : null,
                    icon: const Icon(Icons.chevron_right_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    tooltip: 'Última página',
                    onPressed: st.page < totalPages && !st.loading
                        ? () {
                            st.page = totalPages;
                            _fetchTab(tab.key);
                          }
                        : null,
                    icon: const Icon(Icons.last_page_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  DataRow _buildRow(ThemeData theme, Map<String, Object?> log) {
    final cs = theme.colorScheme;
    final method = '${log['method'] ?? 'GET'}';
    final status = (log['status_code'] as num?)?.toInt() ?? 200;
    final eventType = '${log['event_type'] ?? 'api_request'}';
    final uid = (log['user'] as num?)?.toInt();
    final details = '${log['details'] ?? ''}'.trim();
    final mColor = _methodColor(method);
    final sColor = _statusColor(status);
    final eColor = _eventColor(eventType);

    return DataRow(
      cells: [
        DataCell(
          Text(
            '#${log['id'] ?? '-'}',
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
          ),
        ),
        DataCell(
          Text(
            _formatTimestamp(log['created_at']),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
          ),
        ),
        DataCell(
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 190),
            child: Text(
              (log['user_email'] ?? '').toString().trim().isEmpty
                  ? 'Anônimo'
                  : '${log['user_email']}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
        DataCell(
          Text(
            uid?.toString() ?? '-',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11.5,
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: mColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              method,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: mColor,
              ),
            ),
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: eColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              eventType,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: eColor,
              ),
            ),
          ),
        ),
        DataCell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: sColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$status',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: sColor,
              ),
            ),
          ),
        ),
        DataCell(
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: Tooltip(
              message: '${log['path'] ?? ''}',
              child: Text(
                '${log['path'] ?? ''}',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
        DataCell(
          Text(
            (log['ip_address'] ?? '').toString().trim().isEmpty
                ? '-'
                : '${log['ip_address']}',
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
          ),
        ),
        DataCell(
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 260),
            child: InkWell(
              onTap: () => _showDetailsDialog(log),
              child: Text(
                details.isEmpty ? '-' : details.replaceAll('\n', ' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: details.isEmpty ? cs.onSurfaceVariant : cs.onSurface,
                ),
              ),
            ),
          ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Ver todos os detalhes',
                icon: const Icon(Icons.visibility_outlined, size: 16),
                visualDensity: VisualDensity.compact,
                onPressed: () => _showDetailsDialog(log),
              ),
              if (uid != null)
                IconButton(
                  tooltip: 'Ver atividade do usuário',
                  icon: const Icon(Icons.person_search_rounded, size: 16),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => widget.onInspectUser(uid),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

