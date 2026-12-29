import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/theme/app_tokens.dart';

/// Modular Administration tab for assigning multiple Clients directly to a User.
///
/// When no explicit clients are assigned, non-admin users automatically inherit
/// all clients linked to their assigned Agency (`client_access_source == 'agency'`).
class AdminUserClientsTab extends StatefulWidget {
  const AdminUserClientsTab({
    super.key,
    required this.client,
    required this.users,
    required this.clients,
    this.onUpdated,
  });

  final CoreDjangoClient client;
  final List<Map<String, Object?>> users;
  final List<Map<String, Object?>> clients;
  final VoidCallback? onUpdated;

  @override
  State<AdminUserClientsTab> createState() => _AdminUserClientsTabState();
}

class _AdminUserClientsTabState extends State<AdminUserClientsTab> {
  String _search = '';

  Future<void> _openAssignDialog(Map<String, Object?> user) async {
    final userId = user['id'] as int;
    final userEmail = '${user['email'] ?? user['username']}';
    final agencyName = user['agency_name'] as String?;
    final currentIds = ((user['assigned_clients'] as List?) ?? const [])
        .whereType<num>()
        .map((e) => e.toInt())
        .toSet();
    final selected = Set<int>.from(currentIds);
    var filter = '';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final visibleClients = filter.isEmpty
              ? widget.clients
              : widget.clients
                  .where(
                    (c) => '${c['name']} ${c['code']}'
                        .toLowerCase()
                        .contains(filter.toLowerCase()),
                  )
                  .toList();

          return AlertDialog(
            title: Text('Clientes — $userEmail'),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    agencyName != null && agencyName.isNotEmpty
                        ? 'Deixe nenhum cliente marcado para herdar os clientes da agência "$agencyName".'
                        : 'Selecione os clientes aos quais este usuário terá acesso.',
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: AppTokens.space12),
                  TextField(
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      hintText: 'Filtrar clientes...',
                    ),
                    onChanged: (v) => setDialogState(() => filter = v.trim()),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 280),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Theme.of(ctx)
                            .colorScheme
                            .outlineVariant
                            .withValues(alpha: 0.6),
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: visibleClients.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('Nenhum cliente encontrado.'),
                          )
                        : ListView(
                            shrinkWrap: true,
                            children: [
                              for (final c in visibleClients)
                                CheckboxListTile(
                                  dense: true,
                                  title: Text('${c['name']}'),
                                  subtitle: Text(
                                    '${c['code']}',
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11,
                                    ),
                                  ),
                                  value: selected.contains(c['id'] as int),
                                  onChanged: (checked) {
                                    setDialogState(() {
                                      final cid = c['id'] as int;
                                      if (checked == true) {
                                        selected.add(cid);
                                      } else {
                                        selected.remove(cid);
                                      }
                                    });
                                  },
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              if (selected.isNotEmpty)
                TextButton.icon(
                  onPressed: () => setDialogState(() => selected.clear()),
                  icon: const Icon(Icons.clear_all_rounded, size: 18),
                  label: const Text('Herdar da agência'),
                ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton.icon(
                onPressed: () async {
                  try {
                    await widget.client.setUserClients(
                      userId,
                      selected.toList(),
                    );
                    if (ctx.mounted) Navigator.of(ctx).pop(true);
                  } catch (e) {
                    if (ctx.mounted) {
                      final msg = e is DioException && e.response?.data != null
                          ? '${e.response!.data}'
                          : '$e';
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(content: Text('Erro ao salvar: $msg')),
                      );
                    }
                  }
                },
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('Salvar'),
              ),
            ],
          );
        },
      ),
    );

    if (saved == true) {
      widget.onUpdated?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filteredUsers = _search.isEmpty
        ? widget.users
        : widget.users
            .where(
              (u) => '${u['email']} ${u['username']} ${u['agency_name'] ?? ''}'
                  .toLowerCase()
                  .contains(_search.toLowerCase()),
            )
            .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: TextField(
                decoration: const InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                  hintText: 'Filtrar usuários...',
                ),
                onChanged: (v) => setState(() => _search = v.trim()),
              ),
            ),
            Text(
              'Usuários sem clientes atribuídos herdam automaticamente os clientes da própria agência.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: filteredUsers.isEmpty
              ? const Center(child: Text('Nenhum usuário encontrado.'))
              : ListView.separated(
                  itemCount: filteredUsers.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, idx) {
                    final u = filteredUsers[idx];
                    final source = '${u['client_access_source'] ?? 'none'}';
                    final agencyName = u['agency_name'] as String?;
                    final clientNames =
                        ((u['assigned_client_names'] as List?) ?? const [])
                            .map((e) => e.toString())
                            .toList();

                    Widget badge;
                    if (source == 'global') {
                      badge = const Chip(
                        avatar: Icon(Icons.public_rounded, size: 14),
                        label: Text('Acesso global (todos os clientes)'),
                        visualDensity: VisualDensity.compact,
                      );
                    } else if (clientNames.isNotEmpty) {
                      badge = Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final name in clientNames)
                            Chip(
                              avatar: const Icon(
                                Icons.business_center_outlined,
                                size: 14,
                              ),
                              label: Text(name),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      );
                    } else if (source == 'agency' &&
                        agencyName != null &&
                        agencyName.isNotEmpty) {
                      badge = Chip(
                        avatar: const Icon(Icons.apartment_rounded, size: 14),
                        label: Text('Herda da agência: $agencyName'),
                        visualDensity: VisualDensity.compact,
                      );
                    } else {
                      badge = Chip(
                        avatar: Icon(
                          Icons.warning_amber_rounded,
                          size: 14,
                          color: theme.colorScheme.error,
                        ),
                        label: const Text('Sem clientes acessíveis'),
                        visualDensity: VisualDensity.compact,
                      );
                    }

                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Text(
                            '${u['email'] ?? 'U'}'.substring(0, 1).toUpperCase(),
                          ),
                        ),
                        title: Row(
                          children: [
                            Text(
                              '${u['email']}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Chip(
                              label: Text('${u['role']}'),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: badge,
                        ),
                        trailing: widget.client.isAdmin && source != 'global'
                            ? OutlinedButton.icon(
                                onPressed: () => _openAssignDialog(u),
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                label: const Text('Clientes'),
                              )
                            : null,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

