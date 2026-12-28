import 'package:animated_tree_view/animated_tree_view.dart';
import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';

import '../../../core/theme/app_tokens.dart';

import '../../../core/l10n/app_localizations.dart';
/// Left sidebar displaying saved Reports and their draggable Tabs in a [TreeView].
/// Supports collapsing into a thinner list showing only report names.
class ReportsTreeSidebar extends StatefulWidget {
  const ReportsTreeSidebar({
    super.key,
    required this.reports,
    required this.isLoading,
    this.notebooks = const [],
    this.onTabDragStateChanged,
  });

  final List<Map<String, Object?>> reports;
  final List<Map<String, dynamic>> notebooks;
  final bool isLoading;
  final ValueChanged<bool>? onTabDragStateChanged;

  @override
  State<ReportsTreeSidebar> createState() => _ReportsTreeSidebarState();
}

class _ReportsTreeSidebarState extends State<ReportsTreeSidebar> {
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: _collapsed ? 170 : 280,
      child: Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTokens.space12,
                vertical: AppTokens.space8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _collapsed ? 'Relatórios' : 'Relatórios & Abas',
                      style: theme.textTheme.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: _collapsed ? 'Expandir árvore' : 'Recolher',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      _collapsed
                          ? Icons.chevron_right_rounded
                          : Icons.chevron_left_rounded,
                      size: 18,
                    ),
                    onPressed: () => setState(() => _collapsed = !_collapsed),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: widget.isLoading
                  ? const TreeSkeleton(itemCount: 7)
                  : _collapsed
                  ? _buildCompactList(theme)
                  : _buildTree(theme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactList(ThemeData theme) {
    if (widget.reports.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppTokens.space12),
          child: Text(AppLocalizations.tr('Nenhum relatório.')),
        ),
      );
    }

    return ListView.builder(
      itemCount: widget.reports.length,
      itemBuilder: (context, index) {
        final rep = widget.reports[index];
        return ListTile(
          dense: true,
          leading: Icon(
            Icons.collections_bookmark_outlined,
            size: 16,
            color: theme.colorScheme.primary,
          ),
          title: Text(
            '${rep['title']}',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => setState(() => _collapsed = false),
        );
      },
    );
  }

  Widget _buildTree(ThemeData theme) {
    final root = TreeNode<Map<String, Object?>>.root();
    for (final rep in widget.reports) {
      final repId = rep['id'];
      final repTitle = '${rep['title']}';
      final repNode = TreeNode<Map<String, Object?>>(
        key: 'rep_$repId',
        data: {'kind': 'report', 'title': repTitle},
      );
      final tabs = (rep['tabs'] as List<dynamic>? ?? const [])
          .map((e) => (e as Map).cast<String, Object?>())
          .toList();
      for (final tab in tabs) {
        repNode.add(
          TreeNode<Map<String, Object?>>(
            key: 'tab_${repId}_${tab['id']}',
            data: {'kind': 'tab', ...tab},
          ),
        );
      }
      root.add(repNode);
    }

    for (final nb in widget.notebooks) {
      final nbId = nb['id'];
      final nbTitle = '${nb['title'] ?? 'Notebook'}';
      final kernel = '${nb['kernel'] ?? 'python'}';
      final nbJson = nb['nbformat_json'] is Map
          ? Map<String, dynamic>.from(nb['nbformat_json'] as Map)
          : const <String, dynamic>{};
      final rawCells = nbJson['cells'] is List ? nbJson['cells'] as List : const [];
      final nbNode = TreeNode<Map<String, Object?>>(
        key: 'nb_$nbId',
        data: {'kind': 'notebook', 'title': nbTitle, 'kernel': kernel},
      );
      for (var i = 0; i < rawCells.length; i++) {
        final rawCell = rawCells[i];
        if (rawCell is! Map) continue;
        final cell = Map<String, dynamic>.from(rawCell);
        final cellType = '${cell['cell_type'] ?? 'code'}';
        final meta = cell['metadata'] is Map
            ? Map<String, dynamic>.from(cell['metadata'] as Map)
            : const <String, dynamic>{};
        final srcRaw = cell['source'];
        final src = srcRaw is List
            ? srcRaw.map((e) => e.toString()).join()
            : (srcRaw?.toString() ?? '');
        if (cellType == 'markdown' && src.trim().isEmpty) continue;
        final outputs = cell['outputs'] is List ? cell['outputs'] as List : const [];
        final customTitle = (meta['widget_title'] ?? '').toString().trim();
        final widgetTitle = customTitle.isNotEmpty
            ? customTitle
            : (cellType == 'markdown' ? 'Markdown ${i + 1}' : 'Widget ${i + 1}');
        final cellId = '${cell['id'] ?? 'cell-${i + 1}'}';
        final cfg = cellType == 'markdown'
            ? <String, Object?>{
                'type': 'notebook_markdown',
                'notebook_id': nbId,
                'cell_id': cellId,
                'kernel': kernel,
                'markdown': src,
              }
            : <String, Object?>{
                'type': 'notebook_output',
                'notebook_id': nbId,
                'cell_id': cellId,
                'kernel': kernel,
                'source': src,
                'outputs': outputs,
              };
        nbNode.add(
          TreeNode<Map<String, Object?>>(
            key: 'nbwidget_${nbId}_$cellId',
            data: {
              'kind': 'tab',
              'title': widgetTitle,
              'table_name': 'notebook_$nbId',
              'perspective_config': cfg,
            },
          ),
        );
      }
      if (nbNode.childrenAsList.isNotEmpty) {
        root.add(nbNode);
      }
    }

    if (root.childrenAsList.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(AppTokens.space12),
          child: Text(AppLocalizations.tr('Nenhum relatório salvo.')),
        ),
      );
    }

    return TreeView.simple<Map<String, Object?>>(
      tree: root,
      showRootNode: false,
      expansionIndicatorBuilder: (context, node) => ChevronIndicator.rightDown(
        tree: node,
        color: theme.colorScheme.onSurfaceVariant,
        padding: const EdgeInsets.only(right: 8),
      ),
      indentation: const Indentation(style: IndentStyle.roundJoint),
      builder: (context, node) {
        final data = node.data;
        if (data == null) return const SizedBox.shrink();
        if (data['kind'] == 'notebook') {
          return ListTile(
            dense: true,
            leading: Icon(
              Icons.science_outlined,
              size: 16,
              color: theme.colorScheme.secondary,
            ),
            title: Text(
              '${data['title']}',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          );
        }

        if (data['kind'] == 'report') {
          return ListTile(
            dense: true,
            leading: Icon(
              Icons.collections_bookmark_outlined,
              size: 16,
              color: theme.colorScheme.primary,
            ),
            title: Text(
              '${data['title']}',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          );
        }

        final tabTitle = '${data['title']}';
        return Draggable<Map<String, Object?>>(
          data: data,
          onDragStarted: () => widget.onTabDragStateChanged?.call(true),
          onDragEnd: (_) => widget.onTabDragStateChanged?.call(false),
          onDraggableCanceled: (_, _) =>
              widget.onTabDragStateChanged?.call(false),
          feedback: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.drag_indicator_rounded, size: 16),
                  const SizedBox(width: 6),
                  Text(tabTitle),
                ],
              ),
            ),
          ),
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.drag_indicator_rounded, size: 16),
            title: Text(tabTitle, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '${data['table_name']}',
              style: theme.textTheme.labelSmall,
            ),
          ),
        );
      },
    );
  }
}
