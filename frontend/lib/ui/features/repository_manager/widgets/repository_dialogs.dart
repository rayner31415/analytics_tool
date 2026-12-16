import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';
import '../models/repository_node.dart';

class CreateFolderResult {
  const CreateFolderResult({required this.name, required this.description});

  final String name;
  final String description;
}

class CreateFolderDialog extends StatefulWidget {
  const CreateFolderDialog({super.key, this.parentName});

  final String? parentName;

  @override
  State<CreateFolderDialog> createState() => _CreateFolderDialogState();
}

class _CreateFolderDialogState extends State<CreateFolderDialog> {
  final _nameController = TextEditingController();
  final _descController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(
      CreateFolderResult(name: name, description: _descController.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.parentName == null
            ? context.t('Nova Pasta na Raiz')
            : '${context.t('Nova Pasta em')} "${widget.parentName}"',
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              autofocus: true,
              decoration: InputDecoration(
                labelText: context.t('Nome da pasta'),
                hintText: context.t('Ex: Relatórios Mensais'),
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descController,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: context.t('Descrição (opcional)'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t('Cancelar')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(context.t('Criar')),
        ),
      ],
    );
  }
}

class RenameNodeDialog extends StatefulWidget {
  const RenameNodeDialog({super.key, required this.node});

  final RepositoryNode node;

  @override
  State<RenameNodeDialog> createState() => _RenameNodeDialogState();
}

class _RenameNodeDialogState extends State<RenameNodeDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.node.name);
    _descController = TextEditingController(text: widget.node.description);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(
      CreateFolderResult(name: name, description: _descController.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${context.t('Renomear')} "${widget.node.name}"'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              autofocus: true,
              decoration: InputDecoration(labelText: context.t('Nome')),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descController,
              maxLines: 2,
              decoration: InputDecoration(labelText: context.t('Descrição')),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t('Cancelar')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(context.t('Salvar')),
        ),
      ],
    );
  }
}

class MoveNodeResult {
  const MoveNodeResult({required this.targetParentId});

  final int? targetParentId;
}

class MoveNodeDialog extends StatefulWidget {
  const MoveNodeDialog({
    super.key,
    required this.node,
    required this.destinations,
  });

  final RepositoryNode node;
  final List<RepositoryNode> destinations;

  @override
  State<MoveNodeDialog> createState() => _MoveNodeDialogState();
}

class _MoveNodeDialogState extends State<MoveNodeDialog> {
  int? _selectedParentId;

  @override
  void initState() {
    super.initState();
    _selectedParentId = widget.node.parentId;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text('${context.t('Mover')} "${widget.node.name}"'),
      content: SizedBox(
        width: 400,
        height: 320,
        child: ListView(
          children: [
            ListTile(
              dense: true,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              selected: _selectedParentId == null,
              selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.5),
              leading: const Icon(Icons.home_rounded),
              title: Text(context.t('Início (Raiz)')),
              onTap: () => setState(() => _selectedParentId = null),
            ),
            for (final folder in widget.destinations)
              Padding(
                padding: EdgeInsets.only(left: ((folder.depth - 1).clamp(0, 5)) * 16.0),
                child: ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  selected: _selectedParentId == folder.id,
                  selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.5),
                  leading: Icon(
                    Icons.folder_rounded,
                    color: RepositoryNodeType.folder.accentColor(scheme),
                  ),
                  title: Text(folder.name),
                  subtitle: Text(folder.fullPath, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => setState(() => _selectedParentId = folder.id),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t('Cancelar')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            MoveNodeResult(targetParentId: _selectedParentId),
          ),
          child: Text(context.t('Mover')),
        ),
      ],
    );
  }
}

class LinkResourceDialog extends StatefulWidget {
  const LinkResourceDialog({super.key, required this.resources});

  final List<AvailableRepositoryResource> resources;

  @override
  State<LinkResourceDialog> createState() => _LinkResourceDialogState();
}

class _LinkResourceDialogState extends State<LinkResourceDialog> {
  String _query = '';
  RepositoryNodeType? _typeFilter;

  List<AvailableRepositoryResource> get _filtered {
    final q = _query.trim().toLowerCase();
    return widget.resources.where((r) {
      if (_typeFilter != null && r.nodeType != _typeFilter) return false;
      if (q.isNotEmpty &&
          !r.name.toLowerCase().contains(q) &&
          !r.description.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = _filtered;

    return AlertDialog(
      title: Text(context.t('Vincular Recurso Existente')),
      content: SizedBox(
        width: 520,
        height: 420,
        child: Column(
          children: [
            TextField(
              decoration: InputDecoration(
                hintText: context.t(
                  'Filtrar consultas, relatórios, dashboards...',
                ),
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilterChip(
                    label: Text(context.t('Todos')),
                    selected: _typeFilter == null,
                    onSelected: (_) => setState(() => _typeFilter = null),
                  ),
                  const SizedBox(width: 6),
                  for (final type in RepositoryNodeType.values.where(
                    (t) => t != RepositoryNodeType.folder,
                  )) ...[
                    FilterChip(
                      label: Text(context.t(type.label)),
                      selected: _typeFilter == type,
                      onSelected: (_) => setState(() => _typeFilter = type),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        context.t('Nenhum recurso disponível para vincular.'),
                      ),
                    )
                  : ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final res = items[index];
                        final accent = res.nodeType.accentColor(scheme);
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: accent.withValues(alpha: 0.14),
                            child: Icon(res.nodeType.icon, color: accent, size: 19),
                          ),
                          title: Text(res.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                            res.description.isNotEmpty
                                ? '${context.t(res.nodeType.label)} • ${res.description}'
                                : context.t(res.nodeType.label),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.add_link_rounded),
                          onTap: () => Navigator.of(context).pop(res),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t('Fechar')),
        ),
      ],
    );
  }
}

