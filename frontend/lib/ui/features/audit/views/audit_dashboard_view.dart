import 'package:excel/excel.dart' as xls;
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/echarts_view.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../widgets/audit_logs_multitab_card.dart';
import '../../../core/messaging/app_messaging.dart';

enum _AuditViewMode { global, detail }

/// Admin-only Audit Dashboard with seamless Global / User-Detail toggle,
/// searchable global audit log with HTTP method filters, ECharts breakdown,
/// and inline per-user activity drill-down + Excel export.
class AuditDashboardView extends StatefulWidget {
  const AuditDashboardView({super.key, required this.authClient});

  final CoreDjangoClient authClient;

  @override
  State<AuditDashboardView> createState() => _AuditDashboardViewState();
}

class _AuditDashboardViewState extends State<AuditDashboardView> {
  _AuditViewMode _mode = _AuditViewMode.global;

  bool _loading = false;
  bool _loadingActivity = false;
  String? _error;

  Map<String, Object?> _summary = const {};

  final GlobalKey<AuditLogsMultitabCardState> _multitabKey =
      GlobalKey<AuditLogsMultitabCardState>();
  bool _showMethodChart = false;

  // User detail state
  final TextEditingController _userSearchCtrl = TextEditingController();
  final TextEditingController _detailSearchCtrl = TextEditingController();
  String _userSearch = '';
  String _detailSearch = '';
  PaginatedResponse _users = const PaginatedResponse(
    items: [],
    count: 0,
    hasNext: false,
    hasPrevious: false,
  );
  int? _selectedUserId;
  Map<String, Object?>? _selectedActivity;

  @override
  void initState() {
    super.initState();
    if (widget.authClient.isAuthenticated && widget.authClient.isAdmin) {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _userSearchCtrl.dispose();
    _detailSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.authClient.getAuditSummary(),
        widget.authClient.getUsers(page: 1, search: _userSearch),
      ]);
      if (!mounted) return;
      final usersResp = results[1] as PaginatedResponse;
      setState(() {
        _summary = results[0] as Map<String, Object?>;
        _users = usersResp;
      });
      _multitabKey.currentState?.refreshActiveTab();
      if (_selectedUserId == null && usersResp.items.isNotEmpty) {
        final firstId = usersResp.items.first['id'] as int?;
        if (firstId != null) {
          _loadUserActivity(firstId);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao carregar auditoria: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadUsersOnly() async {
    try {
      final resp = await widget.authClient.getUsers(
        page: 1,
        search: _userSearch,
      );
      if (!mounted) return;
      setState(() => _users = resp);
    } catch (_) {}
  }

  Future<void> _loadUserActivity(int userId) async {
    setState(() {
      _selectedUserId = userId;
      _loadingActivity = true;
    });
    try {
      final activity = await widget.authClient.getAuditUserActivity(userId);
      if (!mounted) return;
      setState(() => _selectedActivity = activity);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro ao carregar atividade do usuário: ${AppMessaging.extractMessage(e)}')),
      );
    } finally {
      if (mounted) setState(() => _loadingActivity = false);
    }
  }

  void _exportUserActivityReport(Map<String, Object?> activity) {
    final user =
        (activity['user'] as Map?)?.cast<String, Object?>() ?? const {};
    final stats =
        (activity['session_stats'] as Map?)?.cast<String, Object?>() ??
        const {};
    final email = (user['email'] ?? 'usuario').toString();
    final safeEmail = email.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

    final workbook = xls.Excel.createExcel();
    final defaultSheet = workbook.getDefaultSheet();
    final summary = workbook['Resumo'];
    if (defaultSheet != null && defaultSheet != 'Resumo') {
      workbook.delete(defaultSheet);
    }

    xls.CellValue txt(Object? v) => xls.TextCellValue((v ?? '').toString());
    xls.CellValue numVal(Object? v) =>
        xls.IntCellValue(int.tryParse('${v ?? 0}') ?? 0);

    summary.appendRow([txt('Campo'), txt('Valor')]);
    summary.appendRow([txt('Email'), txt(email)]);
    summary.appendRow([txt('Role'), txt(user['role'])]);
    summary.appendRow([txt('Total Ações'), numVal(stats['total_actions'])]);
    summary.appendRow([txt('Consultas SQL'), numVal(stats['sql_queries_count'])]);
    summary.appendRow([txt('Erros'), numVal(stats['errors_count'])]);
    summary.appendRow([
      txt('Tentativas Maliciosas'),
      numVal(stats['malicious_count']),
    ]);

    void addLogSheet(String name, List<dynamic> items) {
      final sheet = workbook[name];
      sheet.appendRow([
        txt('Evento/Caminho'),
        txt('Método'),
        txt('Status'),
        txt('Detalhes'),
        txt('Data'),
      ]);
      for (final raw in items) {
        final item = (raw as Map).cast<String, Object?>();
        sheet.appendRow([
          txt(item['path'] ?? item['event_type']),
          txt(item['method']),
          txt(item['status_code']),
          txt(item['details']),
          txt(item['created_at']),
        ]);
      }
    }

    void addEntitySheet(String name, List<dynamic> items) {
      final sheet = workbook[name];
      sheet.appendRow([
        txt('ID'),
        txt('Nome/Título'),
        txt('Qtd. Elementos'),
        txt('Fontes de Dados'),
        txt('Elementos'),
        txt('Data'),
      ]);
      for (final raw in items) {
        final item = (raw as Map).cast<String, Object?>();
        final sources = (item['data_sources'] as List? ?? const [])
            .whereType<Map>()
            .map((s) => '${s['source_label'] ?? s['table_name'] ?? ''}')
            .where((s) => s.isNotEmpty)
            .join(', ');
        final elements = (item['elements'] as List? ?? const [])
            .whereType<Map>()
            .map((el) {
              final t = el['title'] ?? '';
              final src = el['source_label'] ?? el['table_name'] ?? '';
              final plugins = (el['plugins'] as List? ?? const []).join('/');
              return plugins.isNotEmpty ? '$t [$src | $plugins]' : '$t [$src]';
            })
            .join('; ');
        sheet.appendRow([
          txt(item['id']),
          txt(item['name'] ?? item['title']),
          numVal(item['elements_count'] ?? 0),
          txt(sources),
          txt(elements),
          txt(item['created_at']),
        ]);
      }
    }

    addLogSheet('Consultas SQL', activity['sql_queries'] as List? ?? const []);
    addEntitySheet(
      'Relatórios',
      activity['reports_created'] as List? ?? const [],
    );
    addEntitySheet(
      'Dashboards',
      activity['dashboards_created'] as List? ?? const [],
    );
    addEntitySheet(
      'Notebooks',
      activity['notebooks_created'] as List? ?? const [],
    );
    addLogSheet('Páginas', activity['pages_accessed'] as List? ?? const []);
    addLogSheet(
      'Maliciosas',
      activity['malicious_attempts'] as List? ?? const [],
    );

    final bytes = workbook.encode();
    if (bytes == null) return;
    final dataUri = Uri.dataFromBytes(
      bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    ).toString();
    final anchor = web.HTMLAnchorElement()
      ..href = dataUri
      ..download = 'auditoria_$safeEmail.xlsx';
    anchor.click();
  }

  Map<String, Object?> _buildMethodChartOption(ThemeData theme) {
    final byMethod = (_summary['by_method'] as List<dynamic>? ?? const [])
        .map((e) => (e as Map).cast<String, Object?>())
        .toList();
    final labels = byMethod.map((e) => '${e['method']}').toList();
    final values = byMethod.map((e) => (e['count'] as num?) ?? 0).toList();
    final isDark = theme.brightness == Brightness.dark;
    final textColor = isDark ? '#CBD5E1' : '#334155';

    return {
      'tooltip': {'trigger': 'axis'},
      'grid': {'left': 44, 'right': 16, 'top': 20, 'bottom': 28},
      'xAxis': {
        'type': 'category',
        'data': labels,
        'axisLabel': {'color': textColor},
      },
      'yAxis': {
        'type': 'value',
        'axisLabel': {'color': textColor},
      },
      'series': [
        {
          'type': 'bar',
          'barMaxWidth': 42,
          'itemStyle': {'borderRadius': [8, 8, 0, 0]},
          'data': values,
        },
      ],
    };
  }

  Color _methodColor(String method) {
    return switch (method.toUpperCase()) {
      'GET' => const Color(0xFF0EA5E9),
      'POST' => const Color(0xFF10B981),
      'PUT' || 'PATCH' => const Color(0xFFF59E0B),
      'DELETE' => const Color(0xFFEF4444),
      _ => const Color(0xFF8B5CF6),
    };
  }

  Color _statusColor(int code) {
    if (code >= 500) return const Color(0xFFEF4444);
    if (code >= 400) return const Color(0xFFF59E0B);
    return const Color(0xFF10B981);
  }

  String _formatTimestamp(Object? raw) {
    final dt = DateTime.tryParse('${raw ?? ''}')?.toLocal();
    if (dt == null) return '${raw ?? ''}';
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$d/$m $h:$min';
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accent,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlobalView(ThemeData theme) {
    final scheme = theme.colorScheme;
    final sqlErr = (_summary['sql_errors'] as num?)?.toInt() ?? 0;
    final visErr = (_summary['visual_errors'] as num?)?.toInt() ?? 0;
    final malicious = (_summary['malicious_attempts'] as num?)?.toInt() ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // KPI strip
        LayoutBuilder(
          builder: (context, constraints) {
            final cards = [
              _buildStatCard(
                title: AppLocalizations.tr('Total de Usuários'),
                value: '${_summary['total_users'] ?? 0}',
                subtitle: '${_summary['total_events'] ?? 0} eventos auditados',
                icon: Icons.group_rounded,
                accent: const Color(0xFF6366F1),
              ),
              _buildStatCard(
                title: AppLocalizations.tr('Dashboards'),
                value: '${_summary['total_dashboards'] ?? 0}',
                subtitle: 'Acessos: ${_summary['dashboard_accesses'] ?? 0}',
                icon: Icons.view_quilt_rounded,
                accent: const Color(0xFF10B981),
              ),
              _buildStatCard(
                title: AppLocalizations.tr('Relatórios'),
                value: '${_summary['total_reports'] ?? 0}',
                subtitle: 'Acessos: ${_summary['report_accesses'] ?? 0}',
                icon: Icons.collections_bookmark_rounded,
                accent: const Color(0xFF0EA5E9),
              ),
              _buildStatCard(
                title: 'Alertas & Erros',
                value: '$sqlErr / $visErr / $malicious',
                subtitle: 'SQL • Visual • Maliciosas',
                icon: Icons.gpp_maybe_rounded,
                accent: malicious > 0
                    ? const Color(0xFFEF4444)
                    : const Color(0xFFF59E0B),
              ),
            ];
            if (constraints.maxWidth < 820) {
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: cards
                    .map((c) => SizedBox(width: (constraints.maxWidth - 10) / 2, child: c))
                    .toList(),
              );
            }
            return Row(
              children: [
                for (int i = 0; i < cards.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(child: cards[i]),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            TextButton.icon(
              onPressed: () =>
                  setState(() => _showMethodChart = !_showMethodChart),
              icon: Icon(
                _showMethodChart
                    ? Icons.expand_less_rounded
                    : Icons.bar_chart_rounded,
                size: 16,
              ),
              label: Text(
                _showMethodChart
                    ? 'Ocultar gráfico por método HTTP'
                    : 'Mostrar gráfico por método HTTP',
              ),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
        if (_showMethodChart) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 220,
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Requisições por Método HTTP',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Distribuição global de chamadas na API',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: EChartsView(
                        option: _buildMethodChartOption(theme),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),

        // Full-width Multitab Paginated Audit Logs
        Expanded(
          child: AuditLogsMultitabCard(
            key: _multitabKey,
            authClient: widget.authClient,
            summary: _summary,
            onInspectUser: (uid) {
              setState(() => _mode = _AuditViewMode.detail);
              _loadUserActivity(uid);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDetailView(ThemeData theme) {
    final scheme = theme.colorScheme;
    final activity = _selectedActivity;
    final user =
        (activity?['user'] as Map?)?.cast<String, Object?>() ?? const {};
    final stats =
        (activity?['session_stats'] as Map?)?.cast<String, Object?>() ??
        const {};

    List<Map<String, Object?>> filterList(List<dynamic>? raw) {
      final list = (raw ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, Object?>())
          .toList();
      final q = _detailSearch.trim().toLowerCase();
      if (q.isEmpty) return list;
      return list.where((it) {
        return '${it['path'] ?? ''}'.toLowerCase().contains(q) ||
            '${it['title'] ?? ''}'.toLowerCase().contains(q) ||
            '${it['details'] ?? ''}'.toLowerCase().contains(q) ||
            '${it['method'] ?? ''}'.toLowerCase().contains(q);
      }).toList();
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Left: Users list
        SizedBox(
          width: 280,
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: TextField(
                    controller: _userSearchCtrl,
                    onSubmitted: (v) {
                      _userSearch = v.trim();
                      _loadUsersOnly();
                    },
                    decoration: InputDecoration(
                      hintText: 'Buscar usuário...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(6),
                    itemCount: _users.items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (context, index) {
                      final u = _users.items[index];
                      final uid = (u['id'] as num?)?.toInt();
                      final isSelected = uid == _selectedUserId;
                      return ListTile(
                        dense: true,
                        selected: isSelected,
                        selectedTileColor:
                            scheme.primaryContainer.withValues(alpha: 0.55),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: scheme.primaryContainer,
                          child: Text(
                            '${u['username'] ?? 'U'}'.substring(0, 1).toUpperCase(),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                        title: Text(
                          '${u['email'] ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text('${u['role'] ?? ''}'),
                        onTap: uid == null ? null : () => _loadUserActivity(uid),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),

        // Right: Selected user's activity detail
        Expanded(
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: _loadingActivity
                ? const DetailSkeleton(kpiCount: 4, showAvatar: true)
                : activity == null
                    ? const Center(
                        child: Text('Selecione um usuário à esquerda.'),
                      )
                    : DefaultTabController(
                        length: 6,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerLow,
                                border: Border(
                                  bottom: BorderSide(
                                    color: scheme.outlineVariant.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${user['email'] ?? ''}',
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            Chip(
                                              label: Text(
                                                'Ações: ${stats['total_actions'] ?? 0}',
                                              ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            Chip(
                                              label: Text(
                                                'SQL: ${stats['sql_queries_count'] ?? 0}',
                                              ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            Chip(
                                              label: Text(
                                                'Erros: ${stats['errors_count'] ?? 0}',
                                              ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            Chip(
                                              label: Text(
                                                'Notebooks: ${stats['notebooks_count'] ?? 0}',
                                              ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            Chip(
                                              label: Text(
                                                'Maliciosas: ${stats['malicious_count'] ?? 0}',
                                              ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  SizedBox(
                                    width: 210,
                                    height: 36,
                                    child: TextField(
                                      controller: _detailSearchCtrl,
                                      onChanged: (v) =>
                                          setState(() => _detailSearch = v),
                                      decoration: InputDecoration(
                                        hintText: 'Filtrar atividade...',
                                        prefixIcon: const Icon(
                                          Icons.search_rounded,
                                          size: 16,
                                        ),
                                        isDense: true,
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton.icon(
                                    onPressed: () =>
                                        _exportUserActivityReport(activity),
                                    icon: const Icon(
                                      Icons.download_rounded,
                                      size: 17,
                                    ),
                                    label: const Text('Exportar XLSX'),
                                  ),
                                ],
                              ),
                            ),
                            const TabBar(
                              isScrollable: true,
                              tabAlignment: TabAlignment.start,
                              tabs: [
                                Tab(text: 'Consultas SQL'),
                                Tab(text: 'Relatórios'),
                                Tab(text: 'Dashboards'),
                                Tab(text: 'Notebooks'),
                                Tab(text: 'Páginas'),
                                Tab(text: 'Maliciosas'),
                              ],
                            ),
                            Expanded(
                              child: TabBarView(
                                children: [
                                  _buildActivityLogList(
                                    filterList(activity['sql_queries'] as List?),
                                    'Nenhuma consulta SQL registrada.',
                                  ),
                                  _buildDetailedEntityList(
                                    filterList(
                                      activity['reports_created'] as List?,
                                    ),
                                    empty: 'Nenhum relatório criado.',
                                    isDashboard: false,
                                  ),
                                  _buildDetailedEntityList(
                                    filterList(
                                      activity['dashboards_created'] as List?,
                                    ),
                                    empty: 'Nenhum dashboard criado.',
                                    isDashboard: true,
                                  ),
                                  _buildDetailedEntityList(
                                    filterList(
                                      activity['notebooks_created'] as List?,
                                    ),
                                    empty: 'Nenhum notebook criado.',
                                    isDashboard: false,
                                  ),
                                  _buildActivityLogList(
                                    filterList(
                                      activity['pages_accessed'] as List?,
                                    ),
                                    'Nenhum acesso registrado.',
                                  ),
                                  _buildActivityLogList(
                                    filterList(
                                      activity['malicious_attempts'] as List?,
                                    ),
                                    'Nenhuma tentativa maliciosa.',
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
    );
  }

  Widget _buildActivityLogList(List<Map<String, Object?>> items, String empty) {
    if (items.isEmpty) return Center(child: Text(empty));
    return ListView.separated(
      padding: const EdgeInsets.all(8),
      itemCount: items.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final it = items[i];
        final method = '${it['method'] ?? 'GET'}';
        final status = (it['status_code'] as num?)?.toInt() ?? 200;
        return ListTile(
          dense: true,
          leading: Chip(
            label: Text(
              method,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: _methodColor(method),
              ),
            ),
            visualDensity: VisualDensity.compact,
          ),
          title: Text('${it['path'] ?? ''}'),
          subtitle: Text(
            '${it['details'] ?? ''} • ${_formatTimestamp(it['created_at'])}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Text(
            '$status',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: _statusColor(status),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDetailedEntityList(
    List<Map<String, Object?>> items, {
    required String empty,
    required bool isDashboard,
  }) {
    if (items.isEmpty) return Center(child: Text(empty));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ListView.separated(
      padding: const EdgeInsets.all(10),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final it = items[i];
        final title = '${it['title'] ?? it['name'] ?? ''}';
        final category = '${it['category'] ?? ''}'.trim();
        final dataSources = (it['data_sources'] as List? ?? const [])
            .whereType<Map>()
            .map((m) => m.cast<String, Object?>())
            .toList();
        final elements = (it['elements'] as List? ?? const [])
            .whereType<Map>()
            .map((m) => m.cast<String, Object?>())
            .toList();

        return Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: (isDashboard
                        ? const Color(0xFF10B981)
                        : const Color(0xFFF59E0B))
                    .withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isDashboard
                    ? Icons.view_quilt_rounded
                    : Icons.collections_bookmark_rounded,
                size: 19,
                color: isDashboard
                    ? const Color(0xFF10B981)
                    : const Color(0xFFF59E0B),
              ),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    isDashboard
                        ? '${elements.length} ${elements.length == 1 ? 'elemento' : 'elementos'}'
                        : '${elements.length} ${elements.length == 1 ? 'aba' : 'abas'}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                if (isDashboard && category.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(category, style: const TextStyle(fontSize: 11)),
                  ),
                ],
              ],
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Criado em ${_formatTimestamp(it['created_at'])} • ${dataSources.length} ${dataSources.length == 1 ? 'fonte de dados' : 'fontes de dados'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (dataSources.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final src in dataSources)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: (src['source_kind'] == 'api_source'
                                      ? const Color(0xFF6366F1)
                                      : scheme.primary)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  src['source_kind'] == 'api_source'
                                      ? Icons.api_rounded
                                      : Icons.table_chart_outlined,
                                  size: 13,
                                  color: src['source_kind'] == 'api_source'
                                      ? const Color(0xFF6366F1)
                                      : scheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${src['source_label'] ?? src['table_name'] ?? ''}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: src['source_kind'] == 'api_source'
                                        ? const Color(0xFF6366F1)
                                        : scheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            children: [
              const Divider(height: 1),
              if (elements.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(
                    isDashboard
                        ? 'Nenhum elemento configurado neste dashboard.'
                        : 'Nenhuma aba configurada neste relatório.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        isDashboard
                            ? 'Elementos & Fontes Utilizadas'
                            : 'Abas & Fontes Utilizadas',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final el in elements)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: scheme.outlineVariant
                                    .withValues(alpha: 0.4),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  el['source_kind'] == 'api_source'
                                      ? Icons.api_rounded
                                      : (el['element_type'] == 'kpi'
                                          ? Icons.speed_rounded
                                          : Icons.bar_chart_rounded),
                                  size: 17,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${el['title'] ?? ''}',
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Fonte: ${el['source_label'] ?? el['table_name'] ?? '—'}'
                                        '${(el['sub_sources'] as List? ?? const []).isNotEmpty ? ' (+ ${(el['sub_sources'] as List).join(', ')})' : ''}',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    if ((el['element_type'] ?? '')
                                        .toString()
                                        .isNotEmpty)
                                      Chip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          '${el['element_type']}'
                                              .toUpperCase(),
                                          style: const TextStyle(fontSize: 10),
                                        ),
                                      ),
                                    if ((el['size'] ?? '')
                                        .toString()
                                        .isNotEmpty)
                                      Chip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          '${el['size']}',
                                          style: const TextStyle(fontSize: 10),
                                        ),
                                      ),
                                    for (final plugin
                                        in (el['plugins'] as List? ?? const []))
                                      Chip(
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          '$plugin',
                                          style: const TextStyle(fontSize: 10),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (!widget.authClient.isAdmin) {
      return Center(
        child: Text(
          AppLocalizations.tr(
            'Acesso restrito a administradores para visualizar auditoria.',
          ),
        ),
      );
    }

    return Padding(
      padding: AppTokens.pagePaddingWide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header with Global / Detail toggle
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      scheme.primary.withValues(alpha: 0.25),
                      scheme.tertiary.withValues(alpha: 0.18),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.security_rounded, color: scheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.tr('Auditoria & Segurança'),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Monitore requisições globais, alertas de segurança e inspecione a atividade detalhada de cada usuário.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              SegmentedButton<_AuditViewMode>(
                segments: const [
                  ButtonSegment(
                    value: _AuditViewMode.global,
                    icon: Icon(Icons.public_rounded, size: 17),
                    label: Text('Global'),
                  ),
                  ButtonSegment(
                    value: _AuditViewMode.detail,
                    icon: Icon(Icons.person_search_rounded, size: 17),
                    label: Text('Detalhe por Usuário'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: AppLocalizations.tr('Atualizar'),
                onPressed: _loading ? null : _loadAll,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: 14),
          Expanded(
            child: _loading
                ? const TableSkeleton()
                : _mode == _AuditViewMode.global
                    ? _buildGlobalView(theme)
                    : _buildDetailView(theme),
          ),
        ],
      ),
    );
  }
}
