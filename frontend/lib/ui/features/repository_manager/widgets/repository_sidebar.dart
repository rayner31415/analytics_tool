import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../models/repository_node.dart';
import '../view_models/repository_manager_view_model.dart';
import 'repository_drag_feedback.dart';

class RepositorySidebar extends StatelessWidget {
  const RepositorySidebar({
    super.key,
    required this.viewModel,
    required this.onDropNode,
  });

  final RepositoryManagerViewModel viewModel;
  final RepositoryNodeDropCallback onDropNode;

  static const List<RepositoryNodeType> _placeTypes = [
    RepositoryNodeType.sqlQuery,
    RepositoryNodeType.visualAi,
    RepositoryNodeType.report,
    RepositoryNodeType.dashboard,
    RepositoryNodeType.workspace,
    RepositoryNodeType.inflation,
    RepositoryNodeType.statistical,
    RepositoryNodeType.methodology,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: 248,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          right: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Row(
              children: [
                Icon(Icons.folder_copy_rounded, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.t('Repositório'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (viewModel.isAdmin ? scheme.tertiaryContainer : scheme.secondaryContainer)
                        .withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    viewModel.isAdmin ? context.t('Admin') : context.t('Pessoal'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (viewModel.isAdmin && viewModel.owners.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: _OwnerFilterDropdown(viewModel: viewModel),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              children: [
                _SectionLabel(label: context.t('LOCAIS')),
                DragTarget<RepositoryNode>(
                  onWillAcceptWithDetails: (details) => viewModel.canDropNode(
                    details.data,
                    targetFolderId: null,
                  ),
                  onAcceptWithDetails: (details) => onDropNode(details.data, null),
                  builder: (context, candidateData, _) => _SidebarNavTile(
                    icon: Icons.home_rounded,
                    label: context.t('Início (Raiz)'),
                    iconColor: scheme.primary,
                    selected: viewModel.activeTypeFilter == null &&
                        viewModel.currentFolderId == null,
                    isDropHover: candidateData.isNotEmpty,
                    onTap: () => viewModel.openFolder(null),
                  ),
                ),
                for (final type in _placeTypes)
                  _SidebarNavTile(
                    icon: type.icon,
                    label: context.t(type.label),
                    iconColor: type.accentColor(scheme),
                    selected: viewModel.activeTypeFilter == type,
                    onTap: () => viewModel.setTypeFilter(type),
                  ),
                const SizedBox(height: 14),
                _SectionLabel(label: context.t('PASTAS')),
                if (viewModel.folderTree.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Text(
                      context.t('Nenhuma pasta criada ainda.'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final folder in viewModel.folderTree)
                    DragTarget<RepositoryNode>(
                      onWillAcceptWithDetails: (details) => viewModel.canDropNode(
                        details.data,
                        targetFolderId: folder.id,
                      ),
                      onAcceptWithDetails: (details) =>
                          onDropNode(details.data, folder.id),
                      builder: (context, candidateData, _) => _SidebarNavTile(
                        icon: Icons.folder_rounded,
                        label: folder.name,
                        subtitle: viewModel.isAdmin && viewModel.selectedOwnerId == null
                            ? folder.ownerUsername
                            : null,
                        iconColor: RepositoryNodeType.folder.accentColor(scheme),
                        indent: ((folder.depth - 1).clamp(0, 5)) * 14.0,
                        selected: viewModel.activeTypeFilter == null &&
                            viewModel.currentFolderId == folder.id,
                        isDropHover: candidateData.isNotEmpty,
                        onTap: () => viewModel.openFolder(folder.id),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OwnerFilterDropdown extends StatelessWidget {
  const _OwnerFilterDropdown({required this.viewModel});

  final RepositoryManagerViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return AppDropdownMenu<int?>(
      initialSelection: viewModel.selectedOwnerId,
      hintText: context.t('Todos os usuários'),
      entries: [
        DropdownMenuEntry<int?>(
          value: null,
          label: context.t('Todos os usuários'),
        ),
        for (final owner in viewModel.owners)
          DropdownMenuEntry<int?>(
            value: owner.id,
            label: owner.displayName,
          ),
      ],
      onSelected: (value) => viewModel.setSelectedOwnerId(value),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          letterSpacing: 0.9,
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _SidebarNavTile extends StatelessWidget {
  const _SidebarNavTile({
    required this.icon,
    required this.label,
    required this.iconColor,
    required this.selected,
    required this.onTap,
    this.isDropHover = false,
    this.subtitle,
    this.indent = 0,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final Color iconColor;
  final bool selected;
  final bool isDropHover;
  final double indent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: isDropHover
            ? scheme.primaryContainer.withValues(alpha: 0.9)
            : selected
                ? scheme.primaryContainer.withValues(alpha: 0.72)
                : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: isDropHover
              ? BorderSide(color: scheme.primary, width: 1.8)
              : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(10 + indent, 7, 10, 7),
            child: Row(
              children: [
                Icon(icon, size: 18, color: selected ? scheme.primary : iconColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected
                              ? scheme.onPrimaryContainer
                              : scheme.onSurface,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

