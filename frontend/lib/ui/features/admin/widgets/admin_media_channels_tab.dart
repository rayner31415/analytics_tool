import 'package:flutter/material.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/widgets/media_channel_icons.dart';
import 'media_channel_stepper_dialog.dart';

/// Modular Administration tab for registering Media Channels using the 4-step
/// [MediaChannelStepperDialog] (Identification → Tables → KPIs & Filters →
/// YTD/YoY/MoM Inflation column pairs).
class AdminMediaChannelsTab extends StatefulWidget {
  const AdminMediaChannelsTab({
    super.key,
    required this.client,
    required this.availableTables,
    this.onUpdated,
  });

  final CoreDjangoClient client;
  final List<String> availableTables;
  final VoidCallback? onUpdated;

  @override
  State<AdminMediaChannelsTab> createState() => _AdminMediaChannelsTabState();
}

class _AdminMediaChannelsTabState extends State<AdminMediaChannelsTab> {
  bool _loading = false;
  String? _error;
  List<Map<String, Object?>> _channels = const [];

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
      final list = await widget.client.listMediaChannels();
      if (!mounted) return;
      setState(() => _channels = list);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error =
            'Erro ao carregar meios de mídia: ${AppMessaging.extractMessage(e)}',
      );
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
    final saved = await MediaChannelStepperDialog.show(
      context,
      client: widget.client,
      availableTables: widget.availableTables,
      existing: existing,
    );
    if (saved) {
      await _load();
      widget.onUpdated?.call();
    }
  }

  Future<void> _confirmDelete(Map<String, Object?> channel) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir Meio de Mídia'),
        content: Text(
          'Deseja remover "${channel['name']}" (${channel['code']})?',
        ),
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
    if (ok == true) {
      try {
        await widget.client.deleteMediaChannel(channel['id'] as int);
        await _load();
        widget.onUpdated?.call();
      } catch (e) {
        if (mounted) {
          AppMessaging.showError(context, e);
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
        Row(
          children: [
            Expanded(
              child: Text(
                'Cadastre os meios de mídia via stepper definindo tabelas, KPIs, filtros e pares de inflação (YTD/YoY/MoM).',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 12),
            IconButton(
              tooltip: 'Atualizar',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
            if (isAdmin)
              FilledButton.icon(
                onPressed: () => _openEditor(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Novo Meio'),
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
              : _channels.isEmpty
                  ? const Center(
                      child: Text('Nenhum meio de mídia cadastrado.'),
                    )
                  : ListView.separated(
                      itemCount: _channels.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final ch = _channels[idx];
                        final color = _parseColor(ch['color_hex'] as String?);
                        final active = (ch['is_active'] as bool?) ?? true;
                        final tables =
                            ((ch['source_tables'] as List?) ?? const [])
                                .map((e) => e.toString())
                                .toList();
                        final cfg = (ch['analytics_config'] as Map?)
                                ?.cast<String, Object?>() ??
                            const <String, Object?>{};
                        final kpiCount = ((cfg['kpis'] as List?) ?? const [])
                            .length;
                        final filterCount =
                            ((cfg['filter_columns'] as List?) ?? const [])
                                .length;

                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: color.withValues(alpha: 0.16),
                              child: Icon(
                                resolveMediaChannelIcon(
                                  ch['icon_name'] as String?,
                                ),
                                color: color,
                              ),
                            ),
                            title: Row(
                              children: [
                                Text(
                                  '${ch['name']}',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: theme
                                        .colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${ch['code']}',
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11,
                                    ),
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
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if ((ch['description'] as String?)
                                          ?.isNotEmpty ==
                                      true)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Text('${ch['description']}'),
                                    ),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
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
                                          visualDensity: VisualDensity.compact,
                                        ),
                                      if (kpiCount > 0)
                                        Chip(
                                          avatar: const Icon(
                                            Icons.analytics_outlined,
                                            size: 14,
                                          ),
                                          label: Text('$kpiCount KPI(s)'),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                      if (filterCount > 0)
                                        Chip(
                                          avatar: const Icon(
                                            Icons.filter_alt_outlined,
                                            size: 14,
                                          ),
                                          label: Text('$filterCount filtro(s)'),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                    ],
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
                                            _openEditor(existing: ch),
                                      ),
                                      IconButton(
                                        tooltip: 'Excluir',
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                        ),
                                        onPressed: () => _confirmDelete(ch),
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
