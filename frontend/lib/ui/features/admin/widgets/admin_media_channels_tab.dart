import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/media_channel_icons.dart';

/// Modular Administration tab for registering Media Channels and binding
/// each channel to one or more DuckDB tables used in its summary dashboard.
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
  static const List<String> _presetColors = [
    '#6366F1',
    '#0EA5E9',
    '#10B981',
    '#F59E0B',
    '#EF4444',
    '#EC4899',
    '#8B5CF6',
    '#14B8A6',
  ];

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
      setState(() => _error = 'Erro ao carregar meios de mídia: $e');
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

  String _slugify(String text) {
    return text
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[áàâãä]'), 'a')
        .replaceAll(RegExp(r'[éèêë]'), 'e')
        .replaceAll(RegExp(r'[íìîï]'), 'i')
        .replaceAll(RegExp(r'[óòôõö]'), 'o')
        .replaceAll(RegExp(r'[úùûü]'), 'u')
        .replaceAll(RegExp(r'ç'), 'c')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
  }

  Future<void> _openEditor({Map<String, Object?>? existing}) async {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(
      text: (existing?['name'] as String?) ?? '',
    );
    final codeCtrl = TextEditingController(
      text: (existing?['code'] as String?) ?? '',
    );
    final descCtrl = TextEditingController(
      text: (existing?['description'] as String?) ?? '',
    );
    var selectedColor = (existing?['color_hex'] as String?) ?? _presetColors.first;
    var selectedIcon = (existing?['icon_name'] as String?) ?? 'campaign';
    var isActive = (existing?['is_active'] as bool?) ?? true;
    final existingTables = ((existing?['source_tables'] as List?) ?? const [])
        .map((e) => e.toString())
        .toSet();
    final selectedTables = existingTables.isNotEmpty
        ? existingTables
        : <String>{
            if (widget.availableTables.contains('retail_price') ||
                widget.availableTables.isEmpty)
              'retail_price',
          };

    final tableOptions = <String>{
      'retail_price',
      ...widget.availableTables,
      ...selectedTables,
    }.toList()
      ..sort();

    var codeEditedManually = isEdit;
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
            title: Text(isEdit ? 'Editar Meio de Mídia' : 'Novo Meio de Mídia'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nome do meio *',
                        hintText: 'Ex.: TV Aberta, Digital, OOH',
                      ),
                      onChanged: (v) {
                        if (!codeEditedManually) {
                          codeCtrl.text = _slugify(v);
                        }
                      },
                    ),
                    const SizedBox(height: AppTokens.space12),
                    TextField(
                      controller: codeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Código único *',
                        hintText: 'Ex.: tv_aberta',
                      ),
                      onChanged: (_) => codeEditedManually = true,
                    ),
                    const SizedBox(height: AppTokens.space12),
                    TextField(
                      controller: descCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Descrição',
                      ),
                    ),
                    const SizedBox(height: AppTokens.space12),
                    const Text(
                      'Cor de destaque',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final hex in _presetColors)
                          InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () =>
                                setDialogState(() => selectedColor = hex),
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: _parseColor(hex),
                                shape: BoxShape.circle,
                                border: selectedColor.toUpperCase() ==
                                        hex.toUpperCase()
                                    ? Border.all(
                                        color: Theme.of(ctx)
                                            .colorScheme
                                            .onSurface,
                                        width: 2.5,
                                      )
                                    : null,
                              ),
                              child: selectedColor.toUpperCase() ==
                                      hex.toUpperCase()
                                  ? const Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.space12),
                    const Text(
                      'Ícone do meio (Material Symbols)',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 168),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(ctx)
                              .colorScheme
                              .outlineVariant
                              .withValues(alpha: 0.6),
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final opt in mediaChannelIconOptions)
                              Tooltip(
                                message: opt.label,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () => setDialogState(
                                    () => selectedIcon = opt.name,
                                  ),
                                  child: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: selectedIcon == opt.name
                                          ? _parseColor(selectedColor)
                                              .withValues(alpha: 0.2)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: selectedIcon == opt.name
                                            ? _parseColor(selectedColor)
                                            : Theme.of(ctx)
                                                .colorScheme
                                                .outlineVariant
                                                .withValues(alpha: 0.4),
                                        width: selectedIcon == opt.name ? 1.8 : 1,
                                      ),
                                    ),
                                    child: Icon(
                                      opt.icon,
                                      size: 20,
                                      color: selectedIcon == opt.name
                                          ? _parseColor(selectedColor)
                                          : Theme.of(ctx)
                                              .colorScheme
                                              .onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTokens.space12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Meio ativo no dashboard'),
                      value: isActive,
                      onChanged: (v) => setDialogState(() => isActive = v),
                    ),
                    const Divider(),
                    const Text(
                      'Tabelas do Data Lake para o Sumário',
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
                  final name = nameCtrl.text.trim();
                  final code = codeCtrl.text.trim().toLowerCase();
                  if (name.isEmpty || code.isEmpty) return;
                  final payload = <String, Object?>{
                    'name': name,
                    'code': code,
                    'description': descCtrl.text.trim(),
                    'color_hex': selectedColor,
                    'icon_name': selectedIcon,
                    'is_active': isActive,
                    'source_tables': selectedTables.toList(),
                  };
                  try {
                    if (isEdit) {
                      await widget.client.updateMediaChannel(
                        existing['id'] as int,
                        payload,
                      );
                    } else {
                      await widget.client.createMediaChannel(payload);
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

    nameCtrl.dispose();
    codeCtrl.dispose();
    descCtrl.dispose();

    if (saved == true) {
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
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Erro ao excluir: $e')),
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
        Row(
          children: [
            Expanded(
              child: Text(
                'Cadastre os meios de mídia e vincule as tabelas DuckDB usadas no sumário do dashboard.',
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
                        final tables = ((ch['source_tables'] as List?) ?? const [])
                            .map((e) => e.toString())
                            .toList();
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
                                    children: tables.isEmpty
                                        ? const [
                                            Chip(
                                              label: Text('retail_price (mock)'),
                                              visualDensity:
                                                  VisualDensity.compact,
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

