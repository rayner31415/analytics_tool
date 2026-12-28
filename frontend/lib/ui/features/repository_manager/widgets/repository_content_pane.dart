import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';

import '../../../core/l10n/app_localizations.dart';
import '../models/repository_node.dart';
import '../view_models/repository_manager_view_model.dart';
import 'repository_drag_feedback.dart';

enum RepositoryNodeAction { open, duplicate, rename, move, delete }

class RepositoryContentPane extends StatelessWidget {
  const RepositoryContentPane({
    super.key,
    required this.viewModel,
    required this.onOpenNode,
    required this.onAction,
    required this.onDropNode,
    required this.onCreateFolder,
    required this.onSync,
  });

  final RepositoryManagerViewModel viewModel;
  final ValueChanged<RepositoryNode> onOpenNode;
  final void Function(RepositoryNode node, RepositoryNodeAction action) onAction;
  final RepositoryNodeDropCallback onDropNode;
  final VoidCallback onCreateFolder;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (viewModel.isLoading) {
      return const CardGridSkeleton(itemCount: 8, minCardWidth: 210, cardHeight: 118);
    }

    if (viewModel.visibleNodes.isEmpty) {
      return _EmptyDirectoryState(
        isFiltering: viewModel.activeTypeFilter != null ||
            viewModel.searchQuery.trim().isNotEmpty,
        onCreateFolder: onCreateFolder,
        onSync: onSync,
      );
    }

    return Container(
      color: scheme.surface,
      child: viewModel.isGridView
          ? _GridViewPane(
              viewModel: viewModel,
              onOpenNode: onOpenNode,
              onAction: onAction,
              onDropNode: onDropNode,
            )
          : _ListViewPane(
              viewModel: viewModel,
              onOpenNode: onOpenNode,
              onAction: onAction,
              onDropNode: onDropNode,
            ),
    );
  }
}

class _GridViewPane extends StatelessWidget {
  const _GridViewPane({
    required this.viewModel,
    required this.onOpenNode,
    required this.onAction,
    required this.onDropNode,
  });

  final RepositoryManagerViewModel viewModel;
  final ValueChanged<RepositoryNode> onOpenNode;
  final void Function(RepositoryNode node, RepositoryNodeAction action) onAction;
  final RepositoryNodeDropCallback onDropNode;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.all(18),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 196,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 0.96,
      ),
      itemCount: viewModel.visibleNodes.length,
      itemBuilder: (context, index) {
        final node = viewModel.visibleNodes[index];
        final isSelected = viewModel.selectedNode?.id == node.id;

        Widget buildCard({bool isDropHover = false}) => _NodeGridCard(
              node: node,
              isSelected: isSelected,
              isDropHover: isDropHover,
              showOwner: viewModel.isAdmin && viewModel.selectedOwnerId == null,
              onSelect: () => viewModel.selectNode(node),
              onDoubleTap: () => onOpenNode(node),
              onAction: (action) => onAction(node, action),
            );

        final draggable = Draggable<RepositoryNode>(
          data: node,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: RepositoryDragFeedback(node: node),
          childWhenDragging: Opacity(opacity: 0.35, child: buildCard()),
          child: buildCard(),
        );

        if (!node.isFolder) return draggable;

        return DragTarget<RepositoryNode>(
          onWillAcceptWithDetails: (details) => viewModel.canDropNode(
            details.data,
            targetFolderId: node.id,
          ),
          onAcceptWithDetails: (details) => onDropNode(details.data, node.id),
          builder: (context, candidateData, _) {
            final isHover = candidateData.isNotEmpty;
            return isHover ? buildCard(isDropHover: true) : draggable;
          },
        );
      },
    );
  }
}

class _NodeGridCard extends StatelessWidget {
  const _NodeGridCard({
    required this.node,
    required this.isSelected,
    this.isDropHover = false,
    required this.showOwner,
    required this.onSelect,
    required this.onDoubleTap,
    required this.onAction,
  });

  final RepositoryNode node;
  final bool isSelected;
  final bool isDropHover;
  final bool showOwner;
  final VoidCallback onSelect;
  final VoidCallback onDoubleTap;
  final ValueChanged<RepositoryNodeAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = node.nodeType.accentColor(scheme);

    return Material(
      color: isDropHover
          ? scheme.primaryContainer.withValues(alpha: 0.72)
          : isSelected
              ? scheme.primaryContainer.withValues(alpha: 0.42)
              : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onSelect,
        onDoubleTap: onDoubleTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDropHover || isSelected
                  ? scheme.primary
                  : scheme.outlineVariant.withValues(alpha: 0.45),
              width: isDropHover ? 2.2 : (isSelected ? 1.6 : 1),
            ),
          ),
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      node.isFolder
                          ? '${node.numchild} ${node.numchild == 1 ? context.t('item') : context.t('itens')}'
                          : context.t(node.nodeType.label),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _NodeContextMenu(onSelected: onAction),
                ],
              ),
              Expanded(
                child: Center(
                  child: Container(
                    width: 62,
                    height: 62,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(node.nodeType.icon, size: 36, color: accent),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                node.name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (showOwner && node.ownerLabel.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  node.ownerUsername,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ListViewPane extends StatelessWidget {
  const _ListViewPane({
    required this.viewModel,
    required this.onOpenNode,
    required this.onAction,
    required this.onDropNode,
  });

  final RepositoryManagerViewModel viewModel;
  final ValueChanged<RepositoryNode> onOpenNode;
  final void Function(RepositoryNode node, RepositoryNodeAction action) onAction;
  final RepositoryNodeDropCallback onDropNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final showOwner = viewModel.isAdmin && viewModel.selectedOwnerId == null;

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: viewModel.visibleNodes.length,
      separatorBuilder: (_, _) => const SizedBox(height: 4),
      itemBuilder: (context, index) {
        final node = viewModel.visibleNodes[index];
        final isSelected = viewModel.selectedNode?.id == node.id;
        final accent = node.nodeType.accentColor(scheme);

        Widget buildRow({bool isDropHover = false}) => Material(
              color: isDropHover
                  ? scheme.primaryContainer.withValues(alpha: 0.72)
                  : isSelected
                      ? scheme.primaryContainer.withValues(alpha: 0.42)
                      : scheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: isDropHover
                    ? BorderSide(color: scheme.primary, width: 2)
                    : BorderSide.none,
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => viewModel.selectNode(node),
                onDoubleTap: () => onOpenNode(node),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(node.nodeType.icon, size: 20, color: accent),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              node.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (node.description.isNotEmpty)
                              Text(
                                node.description,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          context.t(node.nodeType.label),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (showOwner) ...[
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 130,
                          child: Text(
                            node.ownerUsername,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 88,
                        child: Text(
                          _formatDate(node.updatedAt),
                          textAlign: TextAlign.right,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      _NodeContextMenu(onSelected: (a) => onAction(node, a)),
                    ],
                  ),
                ),
              ),
            );

        final draggable = Draggable<RepositoryNode>(
          data: node,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: RepositoryDragFeedback(node: node),
          childWhenDragging: Opacity(opacity: 0.35, child: buildRow()),
          child: buildRow(),
        );

        if (!node.isFolder) return draggable;

        return DragTarget<RepositoryNode>(
          onWillAcceptWithDetails: (details) => viewModel.canDropNode(
            details.data,
            targetFolderId: node.id,
          ),
          onAcceptWithDetails: (details) => onDropNode(details.data, node.id),
          builder: (context, candidateData, _) {
            final isHover = candidateData.isNotEmpty;
            return isHover ? buildRow(isDropHover: true) : draggable;
          },
        );
      },
    );
  }
}

class _NodeContextMenu extends StatelessWidget {
  const _NodeContextMenu({required this.onSelected});

  final ValueChanged<RepositoryNodeAction> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<RepositoryNodeAction>(
      icon: const Icon(Icons.more_horiz_rounded, size: 18),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 150),
      onSelected: onSelected,
      itemBuilder: (context) => [
        PopupMenuItem(
          value: RepositoryNodeAction.open,
          child: Row(
            children: [
              const Icon(Icons.open_in_new_rounded, size: 17),
              const SizedBox(width: 8),
              Text(context.t('Abrir')),
            ],
          ),
        ),
        PopupMenuItem(
          value: RepositoryNodeAction.duplicate,
          child: Row(
            children: [
              const Icon(Icons.copy_rounded, size: 17),
              const SizedBox(width: 8),
              Text(context.t('Duplicar')),
            ],
          ),
        ),
        PopupMenuItem(
          value: RepositoryNodeAction.rename,
          child: Row(
            children: [
              const Icon(Icons.drive_file_rename_outline_rounded, size: 17),
              const SizedBox(width: 8),
              Text(context.t('Renomear')),
            ],
          ),
        ),
        PopupMenuItem(
          value: RepositoryNodeAction.move,
          child: Row(
            children: [
              const Icon(Icons.drive_file_move_outline, size: 17),
              const SizedBox(width: 8),
              Text(context.t('Mover para...')),
            ],
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: RepositoryNodeAction.delete,
          child: Row(
            children: [
              const Icon(Icons.delete_outline_rounded, size: 17, color: Colors.redAccent),
              const SizedBox(width: 8),
              Text(
                context.t('Excluir'),
                style: const TextStyle(color: Colors.redAccent),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EmptyDirectoryState extends StatelessWidget {
  const _EmptyDirectoryState({
    required this.isFiltering,
    required this.onCreateFolder,
    required this.onSync,
  });

  final bool isFiltering;
  final VoidCallback onCreateFolder;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isFiltering ? Icons.search_off_rounded : Icons.folder_open_rounded,
              size: 62,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 12),
            Text(
              isFiltering
                  ? context.t('Nenhum item encontrado')
                  : context.t('Esta pasta está vazia'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isFiltering
                  ? context.t(
                      'Tente ajustar o termo de busca ou o filtro selecionado.',
                    )
                  : context.t(
                      'Crie pastas para organizar seus recursos ou clique em Sincronizar para importar suas consultas, relatórios e dashboards salvos.',
                    ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (!isFiltering) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: onSync,
                    icon: const Icon(Icons.sync_rounded, size: 18),
                    label: Text(context.t('Sincronizar Salvos')),
                  ),
                  OutlinedButton.icon(
                    onPressed: onCreateFolder,
                    icon: const Icon(Icons.create_new_folder_rounded, size: 18),
                    label: Text(context.t('Nova Pasta')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatDate(DateTime? dt) {
  if (dt == null) return '—';
  final local = dt.toLocal();
  final d = local.day.toString().padLeft(2, '0');
  final m = local.month.toString().padLeft(2, '0');
  return '$d/$m/${local.year}';
}

