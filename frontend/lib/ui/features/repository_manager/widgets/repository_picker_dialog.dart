import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';
import '../models/repository_node.dart';

enum _PickerMode { save, open }

class RepositorySaveSelection {
  const RepositorySaveSelection({
    required this.name,
    required this.parentId,
    required this.folderPath,
    this.description = '',
  });

  final String name;
  final int? parentId;
  final String folderPath;
  final String description;
}

/// Reusable COSMIC-style repository file/folder dialog supporting:
/// - [RepositoryPickerDialog.saveAs]: browse folders, create new folders, and
///   pick a destination directory + item name.
/// - [RepositoryPickerDialog.openItem]: browse folders or filter by resource
///   types to select and load an existing item from the repository.
class RepositoryPickerDialog extends StatefulWidget {
  const RepositoryPickerDialog._({
    required this.authClient,
    required _PickerMode mode,
    required this.title,
    required this.allowedTypes,
    this.initialName = '',
    this.initialDescription = '',
    this.showDescriptionField = false,
    this.extraSaveFields,
  }) : _mode = mode;

  final CoreDjangoClient authClient;
  final _PickerMode _mode;
  final String title;
  final Set<RepositoryNodeType> allowedTypes;
  final String initialName;
  final String initialDescription;
  final bool showDescriptionField;
  final Widget? extraSaveFields;

  static Future<RepositorySaveSelection?> saveAs(
    BuildContext context, {
    required CoreDjangoClient authClient,
    required String title,
    required RepositoryNodeType nodeType,
    String initialName = '',
    String initialDescription = '',
    bool showDescriptionField = false,
    Widget? extraSaveFields,
  }) {
    return showDialog<RepositorySaveSelection>(
      context: context,
      builder: (_) => RepositoryPickerDialog._(
        authClient: authClient,
        mode: _PickerMode.save,
        title: title,
        allowedTypes: {nodeType},
        initialName: initialName,
        initialDescription: initialDescription,
        showDescriptionField: showDescriptionField,
        extraSaveFields: extraSaveFields,
      ),
    );
  }

  static Future<RepositoryNode?> openItem(
    BuildContext context, {
    required CoreDjangoClient authClient,
    required String title,
    required Set<RepositoryNodeType> allowedTypes,
  }) {
    return showDialog<RepositoryNode>(
      context: context,
      builder: (_) => RepositoryPickerDialog._(
        authClient: authClient,
        mode: _PickerMode.open,
        title: title,
        allowedTypes: allowedTypes,
      ),
    );
  }

  /// Creates or updates (moves/renames) the [RepositoryNode] pointing to
  /// ([nodeType], [resourceId]) inside [parentId].
  static Future<void> linkOrUpdateNode({
    required CoreDjangoClient authClient,
    required RepositoryNodeType nodeType,
    required String resourceId,
    required String name,
    int? parentId,
    String description = '',
    Map<String, Object?> metadata = const {},
  }) async {
    final rawAll = await authClient.listRepositoryNodes(flat: true);
    final nodes = rawAll.map(RepositoryNode.fromJson).toList();
    RepositoryNode? existing;
    for (final n in nodes) {
      if (n.nodeType == nodeType && n.resourceId == resourceId) {
        existing = n;
        break;
      }
    }

    if (existing != null) {
      await authClient.updateRepositoryNode(existing.id, {
        'name': name,
        if (description.isNotEmpty) 'description': description,
        if (metadata.isNotEmpty) 'metadata': metadata,
      });
      if (existing.parentId != parentId) {
        await authClient.moveRepositoryNode(
          existing.id,
          targetParentId: parentId,
        );
      }
    } else {
      await authClient.createRepositoryNode({
        'name': name,
        'node_type': nodeType.apiValue,
        'resource_id': resourceId,
        'description': description,
        'metadata': metadata,
        'parent_id': ?parentId,
      });
    }
  }

  @override
  State<RepositoryPickerDialog> createState() => _RepositoryPickerDialogState();
}

class _RepositoryPickerDialogState extends State<RepositoryPickerDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  final TextEditingController _searchController = TextEditingController();

  List<RepositoryNode> _allNodes = const [];
  int? _currentFolderId;
  RepositoryNode? _selectedItem;
  String _searchQuery = '';
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _descController = TextEditingController(text: widget.initialDescription);
    _loadNodes();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadNodes() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.authClient.listRepositoryNodes(flat: true);
      if (!mounted) return;
      setState(() {
        _allNodes = raw.map(RepositoryNode.fromJson).toList();
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error =
            '${context.t('Erro ao carregar repositório')}: ${AppMessaging.extractMessage(e)}',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _syncNodes() async {
    setState(() => _busy = true);
    try {
      await widget.authClient.syncRepositoryNodes();
      await _loadNodes();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              '${context.t('Erro ao sincronizar')}: ${AppMessaging.extractMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createFolder() async {
    final controller = TextEditingController();
    final folderName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t('Nova Pasta')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: ctx.t('Nome da pasta'),
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.t('Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: Text(ctx.t('Criar')),
          ),
        ],
      ),
    );
    controller.dispose();
    final trimmed = folderName?.trim();
    if (trimmed == null || trimmed.isEmpty) return;

    setState(() => _busy = true);
    try {
      final created = await widget.authClient.createRepositoryNode({
        'name': trimmed,
        'node_type': RepositoryNodeType.folder.apiValue,
        if (_currentFolderId != null) 'parent_id': _currentFolderId,
      });
      final newId = (created['id'] as num?)?.toInt();
      await _loadNodes();
      if (newId != null && mounted) {
        setState(() => _currentFolderId = newId);
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              '${context.t('Erro ao criar pasta')}: ${AppMessaging.extractMessage(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  RepositoryNode? get _currentFolder {
    if (_currentFolderId == null) return null;
    for (final n in _allNodes) {
      if (n.id == _currentFolderId) return n;
    }
    return null;
  }

  List<RepositoryAncestor> get _breadcrumbs {
    final folder = _currentFolder;
    if (folder == null) return const [];
    return [
      ...folder.ancestors,
      RepositoryAncestor(id: folder.id, name: folder.name),
    ];
  }

  String get _currentPathLabel {
    final folder = _currentFolder;
    return folder == null ? '/Início' : folder.fullPath;
  }

  List<RepositoryNode> get _folderTree =>
      _allNodes.where((n) => n.isFolder).toList();

  List<RepositoryNode> get _visibleEntries {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = _allNodes.where((node) {
      final matchesScope = q.isNotEmpty
          ? node.name.toLowerCase().contains(q)
          : node.parentId == _currentFolderId;
      if (!matchesScope) return false;

      if (node.isFolder) return true;
      return widget.allowedTypes.contains(node.nodeType);
    }).toList();

    filtered.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return filtered;
  }

  void _confirm() {
    if (widget._mode == _PickerMode.save) {
      final name = _nameController.text.trim();
      if (name.isEmpty) return;
      Navigator.of(context).pop(
        RepositorySaveSelection(
          name: name,
          parentId: _currentFolderId,
          folderPath: _currentPathLabel,
          description: _descController.text.trim(),
        ),
      );
    } else {
      final item = _selectedItem;
      if (item == null || item.isFolder) return;
      Navigator.of(context).pop(item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entries = _visibleEntries;
    final isSave = widget._mode == _PickerMode.save;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SizedBox(
        width: 820,
        height: isSave && widget.extraSaveFields != null ? 640 : 540,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                border: Border(
                  bottom: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isSave
                        ? Icons.drive_file_move_rounded
                        : Icons.folder_open_rounded,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (!isSave)
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _syncNodes,
                      icon: const Icon(Icons.sync_rounded, size: 16),
                      label: Text(context.t('Sincronizar')),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  if (isSave)
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _createFolder,
                      icon: const Icon(Icons.create_new_folder_rounded, size: 16),
                      label: Text(context.t('Nova Pasta')),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),

            // Breadcrumbs + search bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                border: Border(
                  bottom: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: context.t('Pasta acima'),
                    onPressed: _currentFolderId == null
                        ? null
                        : () => setState(() {
                              _currentFolderId = _currentFolder?.parentId;
                              _selectedItem = null;
                            }),
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () => setState(() {
                              _currentFolderId = null;
                              _selectedItem = null;
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.home_rounded,
                                    size: 15,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(context.t('Início')),
                                ],
                              ),
                            ),
                          ),
                          for (final crumb in _breadcrumbs) ...[
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: scheme.onSurfaceVariant,
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => setState(() {
                                _currentFolderId = crumb.id;
                                _selectedItem = null;
                              }),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 3,
                                ),
                                child: Text(crumb.name),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 210,
                    height: 34,
                    child: TextField(
                      controller: _searchController,
                      onChanged: (v) => setState(() => _searchQuery = v),
                      decoration: InputDecoration(
                        hintText: context.t('Filtrar...'),
                        isDense: true,
                        prefixIcon: const Icon(Icons.search_rounded, size: 17),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Text(
                  _error!,
                  style: TextStyle(color: scheme.error, fontSize: 12),
                ),
              ),

            // Body: mini folder tree + directory contents
            Expanded(
              child: _loading
                  ? const Row(
                      children: [
                        SizedBox(
                          width: 210,
                          child: TreeSkeleton(itemCount: 6),
                        ),
                        VerticalDivider(width: 1),
                        Expanded(
                          child: ListSkeleton(
                            itemCount: 5,
                            leadingCircle: false,
                            dense: true,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        // Mini folder tree
                        Container(
                          width: 210,
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerLow.withValues(
                              alpha: 0.6,
                            ),
                            border: Border(
                              right: BorderSide(
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.4,
                                ),
                              ),
                            ),
                          ),
                          child: ListView(
                            padding: const EdgeInsets.all(8),
                            children: [
                              ListTile(
                                dense: true,
                                selected: _currentFolderId == null,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                leading: Icon(
                                  Icons.home_rounded,
                                  size: 17,
                                  color: scheme.primary,
                                ),
                                title: Text(context.t('Início (Raiz)')),
                                onTap: () => setState(() {
                                  _currentFolderId = null;
                                  _selectedItem = null;
                                }),
                              ),
                              for (final folder in _folderTree)
                                Padding(
                                  padding: EdgeInsets.only(
                                    left: ((folder.depth - 1).clamp(0, 4)) * 12.0,
                                  ),
                                  child: ListTile(
                                    dense: true,
                                    selected: _currentFolderId == folder.id,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    leading: Icon(
                                      Icons.folder_rounded,
                                      size: 17,
                                      color: RepositoryNodeType.folder
                                          .accentColor(scheme),
                                    ),
                                    title: Text(
                                      folder.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onTap: () => setState(() {
                                      _currentFolderId = folder.id;
                                      _selectedItem = null;
                                    }),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        // Current folder items
                        Expanded(
                          child: entries.isEmpty
                              ? Center(
                                  child: Text(
                                    isSave
                                        ? context.t(
                                            'Pasta vazia. Você pode salvar aqui ou criar uma subpasta.',
                                          )
                                        : context.t(
                                            'Nenhum item compatível nesta pasta.\nClique em "Sincronizar" para importar itens salvos.',
                                          ),
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.all(10),
                                  itemCount: entries.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 4),
                                  itemBuilder: (context, index) {
                                    final item = entries[index];
                                    final accent =
                                        item.nodeType.accentColor(scheme);
                                    final isSelected =
                                        _selectedItem?.id == item.id;
                                    return Material(
                                      color: isSelected
                                          ? scheme.primaryContainer
                                              .withValues(alpha: 0.5)
                                          : scheme.surfaceContainerLow,
                                      borderRadius: BorderRadius.circular(9),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(9),
                                        onTap: () {
                                          if (item.isFolder) {
                                            setState(() {
                                              _currentFolderId = item.id;
                                              _selectedItem = null;
                                            });
                                          } else {
                                            setState(() {
                                              _selectedItem = item;
                                              if (isSave) {
                                                _nameController.text =
                                                    item.name;
                                              }
                                            });
                                          }
                                        },
                                        onDoubleTap: () {
                                          if (item.isFolder) {
                                            setState(() {
                                              _currentFolderId = item.id;
                                              _selectedItem = null;
                                            });
                                          } else if (!isSave) {
                                            Navigator.of(context).pop(item);
                                          }
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 8,
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                item.nodeType.icon,
                                                size: 19,
                                                color: accent,
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Text(
                                                  item.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme
                                                      .textTheme.bodyMedium
                                                      ?.copyWith(
                                                    fontWeight: item.isFolder
                                                        ? FontWeight.w600
                                                        : FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: accent.withValues(
                                                    alpha: 0.14,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                    999,
                                                  ),
                                                ),
                                                child: Text(
                                                  context.t(item.nodeType.label),
                                                  style: theme
                                                      .textTheme.labelSmall
                                                      ?.copyWith(color: accent),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
            ),

            // Footer: Save inputs or Open confirmation
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                border: Border(
                  top: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isSave) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _nameController,
                            autofocus: true,
                            decoration: InputDecoration(
                              labelText: context.t('Nome do item'),
                              helperText:
                                  '${context.t('Destino')}: $_currentPathLabel',
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                            onSubmitted: (_) => _confirm(),
                          ),
                        ),
                        if (widget.showDescriptionField) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _descController,
                              decoration: InputDecoration(
                                labelText: context.t('Descrição (opcional)'),
                                helperText: ' ',
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (widget.extraSaveFields != null) ...[
                      const SizedBox(height: 10),
                      widget.extraSaveFields!,
                    ],
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      if (!isSave && _selectedItem != null)
                        Expanded(
                          child: Text(
                            '${context.t('Selecionado')}: ${_selectedItem!.fullPath}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      else
                        const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(context.t('Cancelar')),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: isSave
                            ? _confirm
                            : (_selectedItem != null && !_selectedItem!.isFolder
                                ? _confirm
                                : null),
                        icon: Icon(
                          isSave ? Icons.save_rounded : Icons.folder_open_rounded,
                          size: 18,
                        ),
                        label: Text(
                          isSave
                              ? context.t('Salvar Aqui')
                              : context.t('Carregar'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
