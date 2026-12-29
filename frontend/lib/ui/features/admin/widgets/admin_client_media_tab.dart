import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/media_channel_icons.dart';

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
      setState(() => _error = 'Erro ao carregar vínculos de mídia: $e');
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
    final isEdit = existing != null;
    var selectedClientId = (existing?['client'] as int?) ??
        _filterClientId ??
        (widget.clients.isNotEmpty ? widget.clients.first['id'] as int? : null);
    var selectedChannelId = (existing?['media_channel'] as int?) ??
        (_channels.isNotEmpty ? _channels.first['id'] as int? : null);
    var isActive = (existing?['is_active'] as bool?) ?? true;

    final existingTables = ((existing?['source_tables'] as List?) ?? const [])
        .map((e) => e.toString())
        .toSet();
    final selectedTables = existingTables.isNotEmpty
        ? existingTables
        : <String>{'retail_price'};

    final tableOptions = <String>{
      'retail_price',
      ...widget.availableTables,
      ...selectedTables,
    }.toList()
      ..sort();

    var tableFilter = '';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final visibleTables = tableFilter.isEmpty
              ? tableOptions
              : tableOptions
                  .where(
                    (t) => t.toLowerCase().contains(tableFilter.toLowerCase()),
                  )
                  .toList();
          return AlertDialog(
            title: Text(
              isEdit ? 'Editar Vínculo Cliente ↔ Mídia' : 'Novo Vínculo Cliente ↔ Mídia',
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<int?>(
                      initialValue: selectedClientId,
                      decoration: const InputDecoration(labelText: 'Cliente *'),
                      items: [
                        for (final c in widget.clients)
                          DropdownMenuItem<int?>(
                            value: c['id'] as int?,
                            child: Text('${c['name']} (${c['code']})'),
                          ),
                      ],
                      onChanged: isEdit
                          ? null
                          : (v) => setDialogState(() => selectedClientId = v),
                    ),
                    const SizedBox(height: AppTokens.space12),
                    DropdownButtonFormField<int?>(
                      initialValue: selectedChannelId,
                      decoration: const InputDecoration(
                        labelText: 'Meio de Mídia *',
                      ),
                      items: [
                        for (final ch in _channels)
                          DropdownMenuItem<int?>(
                            value: ch['id'] as int?,
                            child: Row(
                              children: [
                                Icon(
                                  resolveMediaChannelIcon(
                                    ch['icon_name'] as String?,
                                  ),
                                  size: 18,
                                  color: _parseColor(ch['color_hex'] as String?),
                                ),
                                const SizedBox(width: 8),
                                Text('${ch['name']}'),
                              ],
                            ),
                          ),
                      ],
                      onChanged: isEdit
                          ? null
                          : (v) {
                              setDialogState(() {
                                selectedChannelId = v;
                                if (!isEdit && v != null) {
                                  final ch = _channels.firstWhere(
                                    (c) => c['id'] == v,
                                    orElse: () => const {},
                                  );
                                  final defs = ((ch['source_tables'] as List?) ??
                                          const [])
                                      .map((e) => e.toString())
                                      .toList();
                                  if (defs.isNotEmpty) {
                                    selectedTables
                                      ..clear()
                                      ..addAll(defs);
                                  }
                                }
                              });
                            },
                    ),
                    const SizedBox(height: AppTokens.space8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Vínculo ativo para análises do cliente'),
                      value: isActive,
                      onChanged: (v) => setDialogState(() => isActive = v),
                    ),
                    const Divider(),
                    const Text(
                      'Tabelas do Data Lake para análise deste cliente',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                        hintText: 'Filtrar tabelas...',
                      ),
                      onChanged: (v) =>
                          setDialogState(() => tableFilter = v.trim()),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 200),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(ctx)
                              .colorScheme
                              .outlineVariant
                              .withValues(alpha: 0.6),
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final t in visibleTables)
                            CheckboxListTile(
                              dense: true,
                              title: Text(
                                t,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12.5,
                                ),
                              ),
                              value: selectedTables.contains(t),
                              onChanged: (checked) {
                                setDialogState(() {
                                  if (checked == true) {
                                    selectedTables.add(t);
                                  } else {
                                    selectedTables.remove(t);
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
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton.icon(
                onPressed: () async {
                  if (selectedClientId == null || selectedChannelId == null) {
                    return;
                  }
                  final payload = <String, Object?>{
                    'client': selectedClientId,
                    'media_channel': selectedChannelId,
                    'is_active': isActive,
                    'source_tables': selectedTables.toList(),
                  };
                  try {
                    if (isEdit) {
                      await widget.client.updateClientMediaLink(
                        existing['id'] as int,
                        payload,
                      );
                    } else {
                      await widget.client.createClientMediaLink(payload);
                    }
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
            SnackBar(content: Text('Erro ao remover: $e')),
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

