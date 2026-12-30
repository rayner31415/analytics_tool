import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/permissions/access_policy.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/messaging/app_messaging.dart';

/// Modular management view for creating Access Profiles (RBAC),
/// configuring allowed modules/pages, DuckDB tables, action permissions,
/// and assigning multiple profiles per user.
class AccessProfilesView extends StatefulWidget {
  const AccessProfilesView({
    super.key,
    required this.authClient,
    this.initialFilter,
  });

  final CoreDjangoClient authClient;
  final String? initialFilter;

  @override
  State<AccessProfilesView> createState() => _AccessProfilesViewState();
}

class _AccessProfilesViewState extends State<AccessProfilesView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _searchCtrl = TextEditingController();
  final _userSearchCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _tableInputCtrl = TextEditingController();
  final _tableFilterCtrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  String? _error;

  List<Map<String, dynamic>> _profiles = [];
  List<Map<String, dynamic>> _users = [];
  List<Map<String, String>> _moduleCatalog = [];
  List<Map<String, String>> _permCatalog = [];
  List<String> _availableTables = [];

  int? _selectedProfileId;
  bool _isCreatingNew = false;
  bool _isActive = true;
  final Set<String> _selectedModules = {};
  final Set<String> _selectedTables = {};
  final Map<String, bool> _selectedPerms = {};
  final Set<int> _selectedUserIds = {};
  String _userFilterMode = 'all'; // all | no_profile | by_profile
  int? _filterProfileId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    if (widget.initialFilter == 'no_profile') {
      _userFilterMode = 'no_profile';
      _tabController.index = 2;
    }
    _loadAll();
  }

  @override
  void didUpdateWidget(covariant AccessProfilesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != oldWidget.initialFilter &&
        widget.initialFilter == 'no_profile') {
      setState(() => _userFilterMode = 'no_profile');
      _tabController.animateTo(2);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    _userSearchCtrl.dispose();
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _tableInputCtrl.dispose();
    _tableFilterCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll({int? selectId}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.authClient.getAccessProfileCatalog(),
        widget.authClient.listAccessProfiles(),
        widget.authClient.getUsers(page: 1),
      ]);
      final catalog = results[0] as Map<String, dynamic>;
      final profiles = results[1] as List<Map<String, dynamic>>;
      final usersResp = results[2] as PaginatedResponse;

      List<String> discoveredTables = _availableTables;
      try {
        final rawTables =
            await AnalyticsFastApiClient(authClient: widget.authClient)
                .getTables();
        discoveredTables = rawTables
            .map((t) => '${t['table'] ?? ''}'.trim())
            .where((t) => t.isNotEmpty)
            .toList()
          ..sort();
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _availableTables = discoveredTables;
      });
      final rawMods = (catalog['modules'] as List?) ?? const [];
      final rawPerms = (catalog['permissions'] as List?) ?? const [];
      final parsedUsers = usersResp.items
          .map((u) => Map<String, dynamic>.from(u))
          .toList();

      if (!mounted) return;
      setState(() {
        _moduleCatalog = rawMods
            .whereType<Map>()
            .map(
              (m) => {
                'key': (m['key'] ?? '').toString(),
                'label': (m['label'] ?? '').toString(),
                'group': (m['group'] ?? 'Geral').toString(),
              },
            )
            .toList();
        _permCatalog = rawPerms
            .whereType<Map>()
            .map(
              (p) => {
                'key': (p['key'] ?? '').toString(),
                'label': (p['label'] ?? '').toString(),
              },
            )
            .toList();
        _profiles = profiles;
        _users = parsedUsers;
        _loading = false;
      });

      final targetId = selectId ?? _selectedProfileId;
      final found = targetId != null
          ? _profiles.where((p) => p['id'] == targetId).firstOrNull
          : _profiles.firstOrNull;
      if (found != null) {
        _selectProfile(found);
      } else {
        _startNewProfile();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erro ao carregar perfis de acesso: ${AppMessaging.extractMessage(e)}';
        _loading = false;
      });
    }
  }

  void _selectProfile(Map<String, dynamic> profile) {
    setState(() {
      _isCreatingNew = false;
      _selectedProfileId = profile['id'] as int?;
      _nameCtrl.text = (profile['name'] ?? '').toString();
      _descCtrl.text = (profile['description'] ?? '').toString();
      _isActive = profile['is_active'] != false;

      _selectedModules
        ..clear()
        ..addAll(
          ((profile['allowed_modules'] as List?) ?? const [])
              .map((e) => e.toString()),
        );
      _selectedTables
        ..clear()
        ..addAll(
          ((profile['allowed_tables'] as List?) ?? const [])
              .map((e) => e.toString()),
        );
      _selectedPerms
        ..clear()
        ..addAll(
          ((profile['permissions'] as Map?) ?? const {})
              .map((k, v) => MapEntry(k.toString(), v == true)),
        );
      _selectedUserIds
        ..clear()
        ..addAll(
          ((profile['user_ids'] as List?) ?? const [])
              .whereType<num>()
              .map((e) => e.toInt()),
        );
    });
  }

  void _startNewProfile() {
    setState(() {
      _isCreatingNew = true;
      _selectedProfileId = null;
      _nameCtrl.text = '';
      _descCtrl.text = '';
      _isActive = true;
      _selectedModules.clear();
      _selectedTables.clear();
      _selectedPerms.clear();
      _selectedUserIds.clear();
    });
  }

  Future<void> _saveProfile() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Informe um nome para o perfil.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final payload = {
      'name': name,
      'description': _descCtrl.text.trim(),
      'is_active': _isActive,
      'allowed_modules': _selectedModules.toList()..sort(),
      'allowed_tables': _selectedTables.toList()..sort(),
      'permissions': _selectedPerms,
      'user_ids': _selectedUserIds.toList(),
    };
    try {
      final saved = _isCreatingNew || _selectedProfileId == null
          ? await widget.authClient.createAccessProfile(payload)
          : await widget.authClient
              .updateAccessProfile(_selectedProfileId!, payload);
      if (!mounted) return;
      try {
        final myAccess = await widget.authClient.getMyEffectiveAccess();
        AccessPolicy.applyEffectiveAccess(myAccess);
      } catch (_) {}
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Perfil "$name" salvo com sucesso!')),
      );
      await _loadAll(selectId: saved['id'] as int?);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Falha ao salvar perfil: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteProfile() async {
    final id = _selectedProfileId;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir perfil'),
        content: Text('Deseja excluir o perfil "${_nameCtrl.text}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.authClient.deleteAccessProfile(id);
      if (!mounted) return;
      _selectedProfileId = null;
      await _loadAll();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Falha ao excluir perfil: ${AppMessaging.extractMessage(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final q = _searchCtrl.text.trim().toLowerCase();
    final filteredProfiles = q.isEmpty
        ? _profiles
        : _profiles
            .where((p) => (p['name'] ?? '').toString().toLowerCase().contains(q))
            .toList();

    return Padding(
      padding: AppTokens.pagePaddingWide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.shield_outlined, color: cs.primary, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Perfis de Acesso',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Configure módulos, permissões e tabelas DuckDB. Um usuário pode ter múltiplos perfis (união das permissões).',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _startNewProfile,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Novo Perfil'),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.errorContainer,
                borderRadius: BorderRadius.circular(AppTokens.radiusSm),
              ),
              child: Text(
                _error!,
                style: TextStyle(color: cs.onErrorContainer),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? const ListSkeleton()
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Left pane: profile list
                      SizedBox(
                        width: 280,
                        child: Card(
                          margin: EdgeInsets.zero,
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: TextField(
                                  controller: _searchCtrl,
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    prefixIcon: Icon(Icons.search, size: 18),
                                    hintText: 'Filtrar perfis...',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: filteredProfiles.isEmpty
                                    ? Center(
                                        child: Text(
                                          'Nenhum perfil criado.',
                                          style: theme.textTheme.bodySmall?.copyWith(
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      )
                                    : ListView.builder(
                                        itemCount: filteredProfiles.length,
                                        itemBuilder: (_, idx) {
                                          final p = filteredProfiles[idx];
                                          final id = p['id'] as int?;
                                          final selected =
                                              !_isCreatingNew && id == _selectedProfileId;
                                          final active = p['is_active'] != false;
                                          return ListTile(
                                            selected: selected,
                                            title: Text(
                                              (p['name'] ?? '').toString(),
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            subtitle: Text(
                                              '${p['users_count'] ?? 0} usuário(s) • '
                                              '${((p['allowed_modules'] as List?) ?? const []).length} módulos',
                                              style: theme.textTheme.labelSmall,
                                            ),
                                            trailing: Icon(
                                              active
                                                  ? Icons.check_circle_outline
                                                  : Icons.pause_circle_outline,
                                              size: 16,
                                              color: active
                                                  ? Colors.green
                                                  : cs.outline,
                                            ),
                                            onTap: () => _selectProfile(p),
                                          );
                                        },
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      // Right pane: editor
                      Expanded(
                        child: Card(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _nameCtrl,
                                        decoration: const InputDecoration(
                                          labelText: 'Nome do perfil',
                                          isDense: true,
                                          border: OutlineInputBorder(),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Text('Ativo'),
                                        Switch(
                                          value: _isActive,
                                          onChanged: (v) =>
                                              setState(() => _isActive = v),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(width: 8),
                                    if (!_isCreatingNew &&
                                        _selectedProfileId != null)
                                      IconButton(
                                        tooltip: 'Excluir perfil',
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          color: cs.error,
                                        ),
                                        onPressed: _deleteProfile,
                                      ),
                                    FilledButton.icon(
                                      onPressed: _saving ? null : _saveProfile,
                                      icon: const Icon(
                                        Icons.save_rounded,
                                        size: 17,
                                      ),
                                      label: Text(
                                        _saving ? 'Salvando...' : 'Salvar',
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _descCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Descrição (opcional)',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TabBar(
                                  controller: _tabController,
                                  tabs: [
                                    Tab(
                                      icon: const Icon(Icons.apps_rounded, size: 17),
                                      text: 'Módulos & Permissões',
                                    ),
                                    Tab(
                                      icon: const Icon(Icons.table_chart_outlined, size: 17),
                                      text: 'Tabelas DuckDB (${_selectedTables.length})',
                                    ),
                                    Tab(
                                      icon: const Icon(Icons.group_outlined, size: 17),
                                      text: 'Usuários (${_selectedUserIds.length})',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Expanded(
                                  child: TabBarView(
                                    controller: _tabController,
                                    children: [
                                      _buildModulesAndPermsTab(theme, cs),
                                      _buildTablesTab(theme, cs),
                                      _buildUsersTab(theme, cs),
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
          ),
        ],
      ),
    );
  }

  Widget _buildModulesAndPermsTab(ThemeData theme, ColorScheme cs) {
    final grouped = <String, List<Map<String, String>>>{};
    for (final m in _moduleCatalog) {
      grouped.putIfAbsent(m['group'] ?? 'Geral', () => []).add(m);
    }

    return ListView(
      children: [
        Row(
          children: [
            Text(
              'Módulos / Páginas permitidas',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() {
                _selectedModules
                  ..clear()
                  ..addAll(_moduleCatalog.map((m) => m['key']!));
              }),
              child: const Text('Selecionar todos'),
            ),
            TextButton(
              onPressed: () => setState(() => _selectedModules.clear()),
              child: const Text('Limpar'),
            ),
          ],
        ),
        for (final entry in grouped.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(
              entry.key,
              style: theme.textTheme.labelMedium?.copyWith(
                color: cs.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: entry.value.map((m) {
              final key = m['key']!;
              final checked = _selectedModules.contains(key) ||
                  _selectedModules.contains('*');
              return FilterChip(
                selected: checked,
                label: Text(m['label']!),
                onSelected: (v) {
                  setState(() {
                    _selectedModules.remove('*');
                    if (v) {
                      _selectedModules.add(key);
                    } else {
                      _selectedModules.remove(key);
                    }
                  });
                },
              );
            }).toList(),
          ),
        ],
        const Divider(height: 28),
        Text(
          'Permissões de Ação',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        ..._permCatalog.map((p) {
          final key = p['key']!;
          return SwitchListTile(
            dense: true,
            title: Text(p['label']!),
            value: _selectedPerms[key] == true,
            onChanged: (v) => setState(() => _selectedPerms[key] = v),
          );
        }),
      ],
    );
  }

  Widget _buildTablesTab(ThemeData theme, ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _tableInputCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nome da tabela DuckDB (ou * para todas)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _addTableChip(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: _addTableChip,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Adicionar'),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => setState(() {
                if (_selectedTables.contains('*')) {
                  _selectedTables.remove('*');
                } else {
                  _selectedTables
                    ..clear()
                    ..add('*');
                }
              }),
              child: Text(
                _selectedTables.contains('*') ? 'Remover *' : 'Todas (*)',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_selectedTables.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _selectedTables.map((t) {
              return Chip(
                avatar: Icon(
                  t == '*' ? Icons.all_inclusive_rounded : Icons.check_rounded,
                  size: 16,
                ),
                label: Text(
                  t == '*' ? 'Todas as tabelas (*)' : t,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
                onDeleted: () => setState(() => _selectedTables.remove(t)),
              );
            }).toList(),
          ),
          const Divider(height: 24),
        ],
        Row(
          children: [
            Text(
              'Tabelas disponíveis no DuckDB (${_availableTables.length})',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            if (_selectedTables.isNotEmpty)
              TextButton(
                onPressed: () => setState(() => _selectedTables.clear()),
                child: const Text('Limpar seleção'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _tableFilterCtrl,
          decoration: const InputDecoration(
            isDense: true,
            prefixIcon: Icon(Icons.search_rounded, size: 18),
            hintText: 'Filtrar tabelas do banco...',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _availableTables.isEmpty
              ? Center(
                  child: Text(
                    'Nenhuma tabela carregada do DuckDB. Digite o nome acima para adicionar manualmente.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                )
              : SingleChildScrollView(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _availableTables
                        .where((t) {
                          final q = _tableFilterCtrl.text.trim().toLowerCase();
                          return q.isEmpty || t.toLowerCase().contains(q);
                        })
                        .map((t) {
                          final low = t.toLowerCase();
                          final isAll = _selectedTables.contains('*');
                          final isSelected =
                              isAll || _selectedTables.contains(low);
                          return FilterChip(
                            avatar: const Icon(
                              Icons.table_chart_outlined,
                              size: 14,
                            ),
                            label: Text(
                              t,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                            ),
                            selected: isSelected,
                            onSelected: (checked) {
                              setState(() {
                                if (isAll) {
                                  _selectedTables.remove('*');
                                }
                                if (checked) {
                                  _selectedTables.add(low);
                                } else {
                                  _selectedTables.remove(low);
                                }
                              });
                            },
                          );
                        })
                        .toList(),
                  ),
                ),
        ),
      ],
    );
  }

  void _addTableChip() {
    final t = _tableInputCtrl.text.trim().toLowerCase();
    if (t.isEmpty) return;
    setState(() {
      _selectedTables.add(t);
      _tableInputCtrl.clear();
    });
  }

  Widget _buildUsersTab(ThemeData theme, ColorScheme cs) {
    // Build map: userId -> list of assigned active profile names/ids
    final userProfileIds = <int, Set<int>>{};
    final userProfileNames = <int, List<String>>{};
    for (final p in _profiles) {
      if (p['is_active'] == false) continue;
      final pid = (p['id'] as num?)?.toInt();
      final pname = (p['name'] ?? '').toString();
      if (pid == null) continue;
      for (final uid in ((p['user_ids'] as List?) ?? const []).whereType<num>()) {
        final id = uid.toInt();
        userProfileIds.putIfAbsent(id, () => {}).add(pid);
        userProfileNames.putIfAbsent(id, () => []).add(pname);
      }
    }

    bool isAdminUser(Map<String, dynamic> u) =>
        (u['role'] ?? '').toString() == 'admin';

    final noProfileCount = _users.where((u) {
      final uid = (u['id'] as num?)?.toInt();
      if (uid == null || isAdminUser(u)) return false;
      return (userProfileIds[uid] ?? const {}).isEmpty;
    }).length;

    final q = _userSearchCtrl.text.trim().toLowerCase();
    final filtered = _users.where((u) {
      final uid = (u['id'] as num?)?.toInt();
      if (uid == null) return false;
      final email = (u['email'] ?? '').toString().toLowerCase();
      final name = (u['username'] ?? '').toString().toLowerCase();
      if (q.isNotEmpty && !email.contains(q) && !name.contains(q)) {
        return false;
      }
      if (_userFilterMode == 'no_profile') {
        if (isAdminUser(u)) return false;
        return (userProfileIds[uid] ?? const {}).isEmpty;
      }
      if (_userFilterMode == 'by_profile' && _filterProfileId != null) {
        return (userProfileIds[uid] ?? const {}).contains(_filterProfileId);
      }
      return true;
    }).toList();

    return Column(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 240,
              child: TextField(
                controller: _userSearchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 18),
                  hintText: 'Buscar usuário...',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            ChoiceChip(
              label: Text('Todos (${_users.length})'),
              selected: _userFilterMode == 'all',
              onSelected: (_) => setState(() {
                _userFilterMode = 'all';
                _filterProfileId = null;
              }),
            ),
            ChoiceChip(
              label: Text('Sem perfil ($noProfileCount)'),
              selected: _userFilterMode == 'no_profile',
              onSelected: (_) => setState(() {
                _userFilterMode = 'no_profile';
                _filterProfileId = null;
              }),
            ),
            DropdownButtonHideUnderline(
              child: DropdownButton<int?>(
                value: _userFilterMode == 'by_profile' ? _filterProfileId : null,
                hint: const Text('Filtrar por perfil'),
                isDense: true,
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Filtrar por perfil'),
                  ),
                  ..._profiles.map(
                    (p) => DropdownMenuItem<int?>(
                      value: (p['id'] as num?)?.toInt(),
                      child: Text((p['name'] ?? '').toString()),
                    ),
                  ),
                ],
                onChanged: (pid) {
                  setState(() {
                    if (pid == null) {
                      _userFilterMode = 'all';
                      _filterProfileId = null;
                    } else {
                      _userFilterMode = 'by_profile';
                      _filterProfileId = pid;
                    }
                  });
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text(
                    'Nenhum usuário corresponde ao filtro atual.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (_, idx) {
                    final u = filtered[idx];
                    final uid = (u['id'] as num?)?.toInt();
                    if (uid == null) return const SizedBox.shrink();
                    final checked = _selectedUserIds.contains(uid);
                    final assigned = userProfileNames[uid] ?? const [];
                    return CheckboxListTile(
                      dense: true,
                      value: checked,
                      title: Text((u['email'] ?? u['username'] ?? '').toString()),
                      subtitle: Text(
                        assigned.isEmpty
                            ? (isAdminUser(u)
                                ? 'Admin (acesso total)'
                                : 'Role: ${u['role'] ?? 'viewer'} • Sem perfil')
                            : 'Perfis: ${assigned.join(', ')}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: assigned.isEmpty && !isAdminUser(u)
                              ? Colors.deepOrange
                              : cs.onSurfaceVariant,
                        ),
                      ),
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            _selectedUserIds.add(uid);
                          } else {
                            _selectedUserIds.remove(uid);
                          }
                        });
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}
