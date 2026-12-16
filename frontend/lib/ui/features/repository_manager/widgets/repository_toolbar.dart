import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';
import '../models/repository_node.dart';
import '../view_models/repository_manager_view_model.dart';
import 'repository_drag_feedback.dart';

class RepositoryToolbar extends StatefulWidget {
  const RepositoryToolbar({
    super.key,
    required this.viewModel,
    required this.onDropNode,
    required this.onCreateFolder,
    required this.onLinkResource,
    required this.onSync,
  });

  final RepositoryManagerViewModel viewModel;
  final RepositoryNodeDropCallback onDropNode;
  final VoidCallback onCreateFolder;
  final VoidCallback onLinkResource;
  final VoidCallback onSync;

  @override
  State<RepositoryToolbar> createState() => _RepositoryToolbarState();
}

class _RepositoryToolbarState extends State<RepositoryToolbar> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.viewModel.searchQuery);
  }

  @override
  void didUpdateWidget(covariant RepositoryToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_searchController.text != widget.viewModel.searchQuery) {
      _searchController.text = widget.viewModel.searchQuery;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final navControls = [
      IconButton(
        tooltip: context.t('Voltar'),
        onPressed: vm.canNavigateBack ? vm.navigateBack : null,
        icon: const Icon(Icons.arrow_back_rounded, size: 19),
        visualDensity: VisualDensity.compact,
      ),
      IconButton(
        tooltip: context.t('Pasta acima'),
        onPressed: vm.canNavigateUp ? vm.navigateUp : null,
        icon: const Icon(Icons.arrow_upward_rounded, size: 19),
        visualDensity: VisualDensity.compact,
      ),
    ];

    final searchField = SizedBox(
      width: 220,
      height: 36,
      child: TextField(
        controller: _searchController,
        textInputAction: TextInputAction.search,
        onSubmitted: vm.setSearchQuery,
        decoration: InputDecoration(
          hintText: context.t('Buscar no repositório...'),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          prefixIcon: const Icon(Icons.search_rounded, size: 18),
          suffixIcon: vm.searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: () {
                    _searchController.clear();
                    vm.setSearchQuery('');
                  },
                )
              : null,
          filled: true,
          fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );

    final actionControls = [
      SegmentedButton<bool>(
        showSelectedIcon: false,
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        segments: [
          ButtonSegment<bool>(
            value: true,
            icon: const Icon(Icons.grid_view_rounded, size: 17),
            tooltip: context.t('Grade'),
          ),
          ButtonSegment<bool>(
            value: false,
            icon: const Icon(Icons.view_list_rounded, size: 17),
            tooltip: context.t('Lista'),
          ),
        ],
        selected: {vm.isGridView},
        onSelectionChanged: (set) => vm.toggleViewMode(set.first),
      ),
      IconButton(
        tooltip: vm.showInspector
            ? context.t('Ocultar detalhes')
            : context.t('Exibir detalhes'),
        onPressed: vm.toggleInspector,
        icon: Icon(
          vm.showInspector
              ? Icons.info_rounded
              : Icons.info_outline_rounded,
          size: 20,
          color: vm.showInspector ? scheme.primary : null,
        ),
        visualDensity: VisualDensity.compact,
      ),
      OutlinedButton.icon(
        onPressed: vm.isBusy ? null : widget.onSync,
        icon: const Icon(Icons.sync_rounded, size: 17),
        label: Text(context.t('Sincronizar')),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
      OutlinedButton.icon(
        onPressed: vm.isBusy ? null : widget.onLinkResource,
        icon: const Icon(Icons.link_rounded, size: 17),
        label: Text(context.t('Vincular')),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
      FilledButton.icon(
        onPressed: vm.isBusy ? null : widget.onCreateFolder,
        icon: const Icon(Icons.create_new_folder_rounded, size: 17),
        label: Text(context.t('Nova Pasta')),
        style: FilledButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 960) {
            return Row(
              children: [
                ...navControls,
                const SizedBox(width: 4),
                Expanded(
                  child: _BreadcrumbBar(
                    viewModel: vm,
                    onDropNode: widget.onDropNode,
                    expand: true,
                  ),
                ),
                const SizedBox(width: 10),
                searchField,
                const SizedBox(width: 8),
                for (int i = 0; i < actionControls.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  actionControls[i],
                ],
              ],
            );
          }

          return Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ...navControls,
              _BreadcrumbBar(
                viewModel: vm,
                onDropNode: widget.onDropNode,
              ),
              searchField,
              ...actionControls,
            ],
          );
        },
      ),
    );
  }
}

class _BreadcrumbBar extends StatelessWidget {
  const _BreadcrumbBar({
    required this.viewModel,
    required this.onDropNode,
    this.expand = false,
  });

  final RepositoryManagerViewModel viewModel;
  final RepositoryNodeDropCallback onDropNode;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final crumbs = viewModel.breadcrumbs;

    return Container(
      constraints: expand
          ? const BoxConstraints(minWidth: 160)
          : const BoxConstraints(minWidth: 200, maxWidth: 460),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DragTarget<RepositoryNode>(
              onWillAcceptWithDetails: (details) => viewModel.canDropNode(
                details.data,
                targetFolderId: null,
              ),
              onAcceptWithDetails: (details) => onDropNode(details.data, null),
              builder: (context, candidateData, _) {
                final isHover = candidateData.isNotEmpty;
                return InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => viewModel.openFolder(null),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: isHover
                        ? BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: scheme.primary),
                          )
                        : null,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.home_rounded, size: 15, color: scheme.primary),
                        const SizedBox(width: 4),
                        Text(
                          context.t('Início'),
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: crumbs.isEmpty && viewModel.activeTypeFilter == null
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (viewModel.activeTypeFilter != null) ...[
              Icon(Icons.chevron_right_rounded, size: 16, color: scheme.onSurfaceVariant),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  context.t(viewModel.activeTypeFilter!.label),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                  ),
                ),
              ),
            ] else
              for (int i = 0; i < crumbs.length; i++) ...[
                Icon(Icons.chevron_right_rounded, size: 16, color: scheme.onSurfaceVariant),
                DragTarget<RepositoryNode>(
                  onWillAcceptWithDetails: (details) => viewModel.canDropNode(
                    details.data,
                    targetFolderId: crumbs[i].id,
                  ),
                  onAcceptWithDetails: (details) =>
                      onDropNode(details.data, crumbs[i].id),
                  builder: (context, candidateData, _) {
                    final isHover = candidateData.isNotEmpty;
                    return InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => viewModel.openFolder(crumbs[i].id),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: isHover
                            ? BoxDecoration(
                                color: scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: scheme.primary),
                              )
                            : null,
                        child: Text(
                          crumbs[i].name,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: i == crumbs.length - 1
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
          ],
        ),
      ),
    );
  }
}

