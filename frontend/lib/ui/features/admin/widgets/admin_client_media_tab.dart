import 'package:flutter/material.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/widgets/media_channel_icons.dart';
import 'media_channel_stepper_dialog.dart';

/// Modular Administration tab for linking registered Media Channels to Clients
/// and defining the DuckDB source tables used for each client's analyses.
class AdminClientMediaTab extends StatefulWidget {
  const AdminClientMediaTab({
    super.key,
    required this.client,
    required this.clients,
    required this.availableTables,
    this.onUpdated,
  });

  final CoreDjangoClient client;
  final List<Map<String, Object?>> clients;
  final List<String> availableTables;
  final VoidCallback? onUpdated;

  @override
  State<AdminClientMediaTab> createState() => _AdminClientMediaTabState();
}

class _AdminClientMediaTabState extends State<AdminClientMediaTab> {
  bool _loading = false;
  String? _error;
  int? _filterClientId;
  List<Map<String, Object?>> _channels = const [];
  List<Map<String, Object?>> _links = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.client.listMediaChannels(),
        widget.client.listClientMediaLinks(clientId: _filterClientId),
      ]);
      if (!mounted) return;
      setState(() {
        _channels = results[0];
        _links = results[1];
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao carregar vínculos de mídia: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _loading = false);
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

  Future<void> _openEditor({Map<String, Object?>? existing}) async {
    final saved = await MediaChannelStepperDialog.showClientLink(
      context,
      client: widget.client,
      availableTables: widget.availableTables,
      clients: widget.clients,
      channels: _channels,
      initialClientId: _filterClientId,
      existing: existing,
    );
    if (saved) {
      await _load();
      widget.onUpdated?.call();
    }
  }

  Future<void> _confirmDelete(Map<String, Object?> link) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover Vínculo'),
        content: Text(
          'Remover "${link['media_channel_name']}" de "${link['client_name']}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await widget.client.deleteClientMediaLink(link['id'] as int);
        await _load();
        widget.onUpdated?.call();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Erro ao remover: ${AppMessaging.extractMessage(e)}')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAdmin = widget.client.isAdmin;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: DropdownButtonFormField<int?>(
                initialValue: _filterClientId,
                isExpanded: true,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Filtrar por Cliente',
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Todos os clientes'),
                  ),
                  for (final c in widget.clients)
                    DropdownMenuItem<int?>(
                      value: c['id'] as int?,
                      child: Text(
                        '${c['name']}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  setState(() => _filterClientId = v);
                  _load();
                },
              ),
            ),
            IconButton(
              tooltip: 'Atualizar',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
            if (isAdmin)
              FilledButton.icon(
                onPressed: widget.clients.isEmpty || _channels.isEmpty
                    ? null
                    : () => _openEditor(),
                icon: const Icon(Icons.add_link_rounded, size: 18),
                label: const Text('Vincular Meio'),
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        ],
        const SizedBox(height: 12),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _links.isEmpty
                  ? const Center(
                      child: Text('Nenhum meio de mídia vinculado.'),
                    )
                  : ListView.separated(
                      itemCount: _links.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final link = _links[idx];
                        final color = _parseColor(
                          link['media_channel_color'] as String?,
                        );
                        final active = (link['is_active'] as bool?) ?? true;
                        final tables = ((link['source_tables'] as List?) ?? const [])
                            .map((e) => e.toString())
                            .toList();
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: color.withValues(alpha: 0.16),
                              child: Icon(
                                resolveMediaChannelIcon(
                                  link['media_channel_icon'] as String?,
                                ),
                                color: color,
                              ),
                            ),
                            title: Row(
                              children: [
                                Text(
                                  '${link['client_name']}',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6),
                                  child: Icon(
                                    Icons.arrow_right_alt_rounded,
                                    size: 18,
                                  ),
                                ),
                                Text(
                                  '${link['media_channel_name']}',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: color,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (!active) ...[
                                  const SizedBox(width: 8),
                                  const Chip(
                                    label: Text('Inativo'),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: tables.isEmpty
                                    ? const [
                                        Chip(
                                          label: Text('Padrão do meio'),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                      ]
                                    : [
                                        for (final t in tables)
                                          Chip(
                                            avatar: const Icon(
                                              Icons.table_chart_outlined,
                                              size: 14,
                                            ),
                                            label: Text(
                                              t,
                                              style: const TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 11.5,
                                              ),
                                            ),
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                      ],
                              ),
                            ),
                            trailing: isAdmin
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Editar',
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: () =>
                                            _openEditor(existing: link),
                                      ),
                                      IconButton(
                                        tooltip: 'Remover',
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                        ),
                                        onPressed: () => _confirmDelete(link),
                                      ),
                                    ],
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

