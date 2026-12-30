import 'package:flutter/material.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/widgets/searchable_multi_select.dart';

/// Interactive Admin panel to assign a User's Agency (showing live visible
/// clients for that agency) and toggle Report / Dashboard access.
class AdminAccessMatrixTab extends StatefulWidget {
  const AdminAccessMatrixTab({
    super.key,
    required this.client,
    required this.users,
    required this.agencies,
    required this.clients,
    required this.reports,
    required this.dashboards,
    required this.availableTables,
    required this.onUpdated,
  });

  final CoreDjangoClient client;
  final List<Map<String, Object?>> users;
  final List<Map<String, Object?>> agencies;
  final List<Map<String, Object?>> clients;
  final List<Map<String, Object?>> reports;
  final List<Map<String, Object?>> dashboards;
  final List<String> availableTables;
  final VoidCallback onUpdated;

  @override
  State<AdminAccessMatrixTab> createState() => _AdminAccessMatrixTabState();
}

class _AdminAccessMatrixTabState extends State<AdminAccessMatrixTab> {
  int? _selectedUserId;
  int? _agencyId;
  Set<int> _reportIds = {};
  Set<int> _dashboardIds = {};
  Set<String> _allowedTables = {};
  bool _canEdit = false;
  bool _saving = false;
  String _userSearch = '';

  @override
  void initState() {
    super.initState();
    if (widget.users.isNotEmpty) {
      _selectUser(widget.users.first);
    }
  }

  @override
  void didUpdateWidget(covariant AdminAccessMatrixTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedUserId == null && widget.users.isNotEmpty) {
      _selectUser(widget.users.first);
    }
  }

  void _selectUser(Map<String, Object?> user) {
    final id = (user['id'] as num?)?.toInt();
    setState(() {
      _selectedUserId = id;
      _agencyId = (user['agency'] as num?)?.toInt();
      _reportIds = ((user['shared_report_ids'] as List?) ?? const [])
          .map((e) => int.tryParse('$e'))
          .whereType<int>()
          .toSet();
      _dashboardIds = ((user['shared_dashboard_ids'] as List?) ?? const [])
          .map((e) => int.tryParse('$e'))
          .whereType<int>()
          .toSet();
      _allowedTables = ((user['allowed_tables'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toSet();
    });
  }

  Set<String> _computeEffectiveTables() {
    Set<String> agencySet = {};
    if (_agencyId != null) {
      for (final a in widget.agencies) {
        if ((a['id'] as num?)?.toInt() == _agencyId) {
          agencySet = ((a['allowed_tables'] as List?) ?? const [])
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toSet();
          break;
        }
      }
    }
    final clientSet = <String>{};
    for (final c in _visibleClientsForAgency) {
      clientSet.addAll(
        ((c['allowed_tables'] as List?) ?? const [])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty),
      );
    }
    Set<String>? eff;
    if (agencySet.isNotEmpty) eff = Set.of(agencySet);
    if (clientSet.isNotEmpty) {
      eff = eff != null ? eff.intersection(clientSet) : Set.of(clientSet);
    }
    if (_allowedTables.isNotEmpty) {
      eff = eff != null
          ? eff.intersection(_allowedTables)
          : Set.of(_allowedTables);
    }
    return eff ?? const {};
  }

  List<Map<String, Object?>> get _visibleClientsForAgency {
    if (_agencyId == null) return const [];
    return widget.clients.where((c) {
      final agenciesList = (c['agencies'] as List?) ?? const [];
      if (agenciesList.any((a) => '$a' == '$_agencyId')) return true;
      return '${c['agency']}' == '$_agencyId';
    }).toList();
  }

  Future<void> _saveAccess() async {
    final uid = _selectedUserId;
    if (uid == null) return;
    setState(() => _saving = true);
    try {
      await widget.client.updateUserAccess(
        uid,
        agencyId: _agencyId,
        includeAgency: true,
        reportIds: _reportIds.toList(),
        dashboardIds: _dashboardIds.toList(),
        allowedTables: _allowedTables.toList(),
        canEdit: _canEdit,
      );
      widget.onUpdated();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.t('Acessos do usuário atualizados!'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${context.t('Erro ao salvar acessos')}: ${AppMessaging.extractMessage(e)}',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final filteredUsers = widget.users.where((u) {
      if (_userSearch.trim().isEmpty) return true;
      final q = _userSearch.trim().toLowerCase();
      return '${u['email']}'.toLowerCase().contains(q) ||
          '${u['username']}'.toLowerCase().contains(q);
    }).toList();

    Map<String, Object?>? currentUser;
    for (final u in widget.users) {
      if ((u['id'] as num?)?.toInt() == _selectedUserId) {
        currentUser = u;
        break;
      }
    }

    final agencyClients = _visibleClientsForAgency;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Left pane: selectable users list
        SizedBox(
          width: 280,
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: context.t('Filtrar usuário...'),
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onChanged: (v) => setState(() => _userSearch = v),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(6),
                    itemCount: filteredUsers.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (context, index) {
                      final u = filteredUsers[index];
                      final uid = (u['id'] as num?)?.toInt();
                      final selected = uid == _selectedUserId;
                      return ListTile(
                        dense: true,
                        selected: selected,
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
                          '${u['email']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${u['role']} • ${u['agency_name'] ?? context.t('Sem agência')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => _selectUser(u),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Right pane: agency + visible clients preview + report/dashboard toggles
        Expanded(
          child: currentUser == null
              ? Center(child: Text(context.t('Selecione um usuário à esquerda.')))
              : Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${currentUser['email']}',
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${context.t('Perfil')}: ${currentUser['role']}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(context.t('Permitir edição')),
                                Switch(
                                  value: _canEdit,
                                  onChanged: (v) =>
                                      setState(() => _canEdit = v),
                                ),
                              ],
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              onPressed: _saving ? null : _saveAccess,
                              icon: _saving
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.save_rounded, size: 18),
                              label: Text(context.t('Salvar Acessos')),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            // Agency selector + live visible clients preview
                            Text(
                              context.t('Agência & Escopo de Clientes'),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            AppDropdownMenu<int?>(
                              initialSelection: widget.agencies.any(
                                      (a) => (a['id'] as num?)?.toInt() == _agencyId)
                                  ? _agencyId
                                  : null,
                              labelText: context.t('Agência atribuída ao usuário'),
                              entries: [
                                DropdownMenuEntry<int?>(
                                  value: null,
                                  label: context.t('Sem agência vinculada'),
                                ),
                                for (final a in widget.agencies)
                                  DropdownMenuEntry<int?>(
                                    value: (a['id'] as num?)?.toInt(),
                                    label:
                                        '${a['name']} (${a['country_name'] ?? ''})',
                                  ),
                              ],
                              onSelected: (v) => setState(() => _agencyId = v),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${context.t('Clientes visíveis')}:',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                if (agencyClients.isEmpty)
                                  Text(
                                    context.t(
                                      'Nenhum cliente vinculado a esta agência.',
                                    ),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  )
                                else
                                  for (final c in agencyClients)
                                    Chip(
                                      avatar: const Icon(
                                        Icons.business_center_rounded,
                                        size: 15,
                                      ),
                                      label: Text('${c['name']}'),
                                      visualDensity: VisualDensity.compact,
                                    ),
                              ],
                            ),
                            const Divider(height: 28),
                            // Hierarchical Table Access (Agency -> Client -> User)
                            Text(
                              context.t(
                                'Tabelas Permitidas (Hierarquia: Agência → Cliente → Usuário)',
                              ),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${context.t('Efetivas para Data Lake, Visual IA e LLM')}: ${_computeEffectiveTables().isEmpty ? context.t('Nenhuma liberada') : _computeEffectiveTables().join(', ')}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SearchableMultiSelect<String>(
                              options: [
                                for (final tbl in widget.availableTables)
                                  SearchableMultiSelectOption<String>(
                                    value: tbl,
                                    label: tbl,
                                    avatar: const Icon(
                                      Icons.table_chart_outlined,
                                      size: 15,
                                    ),
                                  ),
                              ],
                              selectedValues: _allowedTables,
                              emptyText: context.t(
                                'Nenhuma tabela encontrada no DuckDB.',
                              ),
                              onChanged: (next) => setState(() {
                                _allowedTables = next;
                              }),
                            ),
                            const Divider(height: 28),
                            // Reports access
                            Text(
                              '${context.t('Acesso a Relatórios')} (${_reportIds.length}/${widget.reports.length})',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SearchableMultiSelect<int>(
                              options: [
                                for (final r in widget.reports)
                                  if ((r['id'] as num?) != null)
                                    SearchableMultiSelectOption<int>(
                                      value: (r['id'] as num).toInt(),
                                      label: '${r['title']}',
                                      avatar: const Icon(
                                        Icons.collections_bookmark_rounded,
                                        size: 16,
                                      ),
                                    ),
                              ],
                              selectedValues: _reportIds,
                              emptyText: context.t(
                                'Nenhum relatório cadastrado.',
                              ),
                              onChanged: (next) => setState(() {
                                _reportIds = next;
                              }),
                            ),
                            const Divider(height: 28),
                            // Dashboards access
                            Text(
                              '${context.t('Acesso a Dashboards')} (${_dashboardIds.length}/${widget.dashboards.length})',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SearchableMultiSelect<int>(
                              options: [
                                for (final d in widget.dashboards)
                                  if ((d['id'] as num?) != null)
                                    SearchableMultiSelectOption<int>(
                                      value: (d['id'] as num).toInt(),
                                      label: '${d['title']}',
                                      avatar: const Icon(
                                        Icons.view_quilt_rounded,
                                        size: 16,
                                      ),
                                    ),
                              ],
                              selectedValues: _dashboardIds,
                              emptyText: context.t(
                                'Nenhum dashboard cadastrado.',
                              ),
                              onChanged: (next) => setState(() {
                                _dashboardIds = next;
                              }),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

