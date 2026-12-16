import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';
import '../models/repository_node.dart';
import '../view_models/repository_manager_view_model.dart';
import 'repository_content_pane.dart';

class RepositoryInspectorPanel extends StatelessWidget {
  const RepositoryInspectorPanel({
    super.key,
    required this.viewModel,
    required this.onOpenNode,
    required this.onAction,
  });

  final RepositoryManagerViewModel viewModel;
  final ValueChanged<RepositoryNode> onOpenNode;
  final void Function(RepositoryNode node, RepositoryNodeAction action) onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final node = viewModel.selectedNode;

    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          left: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: node == null
          ? _FolderOverview(viewModel: viewModel)
          : _NodeDetails(
              node: node,
              onOpen: () => onOpenNode(node),
              onAction: (a) => onAction(node, a),
            ),
    );
  }
}

class _FolderOverview extends StatelessWidget {
  const _FolderOverview({required this.viewModel});

  final RepositoryManagerViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final folder = viewModel.currentFolder;

    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t('Detalhes'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                folder != null ? Icons.folder_rounded : Icons.home_rounded,
                size: 40,
                color: scheme.primary,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(
              folder?.name ??
                  (viewModel.activeTypeFilter != null
                      ? context.t(viewModel.activeTypeFilter!.label)
                      : context.t('Início (Raiz)')),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              '${viewModel.visibleNodes.length} ${viewModel.visibleNodes.length == 1 ? context.t('item visível') : context.t('itens visíveis')}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const Divider(height: 28),
          Text(
            context.t(
              'Selecione um arquivo ou pasta para inspecionar metadados, caminho e ações rápidas.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _NodeDetails extends StatelessWidget {
  const _NodeDetails({
    required this.node,
    required this.onOpen,
    required this.onAction,
  });

  final RepositoryNode node;
  final VoidCallback onOpen;
  final ValueChanged<RepositoryNodeAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = node.nodeType.accentColor(scheme);

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text(
          context.t('Detalhes'),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(node.nodeType.icon, size: 40, color: accent),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          node.name,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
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
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: onOpen,
          icon: Icon(
            node.isFolder ? Icons.folder_open_rounded : Icons.open_in_new_rounded,
            size: 18,
          ),
          label: Text(
            node.isFolder
                ? context.t('Abrir Pasta')
                : context.t('Abrir Recurso'),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => onAction(RepositoryNodeAction.rename),
                child: Text(context.t('Renomear')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => onAction(RepositoryNodeAction.move),
                child: Text(context.t('Mover')),
              ),
            ),
          ],
        ),
        const Divider(height: 24),
        _DetailRow(label: context.t('Caminho'), value: node.fullPath),
        _DetailRow(label: context.t('Proprietário'), value: node.ownerLabel),
        if (node.isFolder)
          _DetailRow(label: context.t('Subitens'), value: '${node.numchild}'),
        if (node.resourceId.isNotEmpty)
          _DetailRow(label: context.t('ID do Recurso'), value: node.resourceId),
        if (node.description.isNotEmpty)
          _DetailRow(label: context.t('Descrição'), value: node.description),
        if (node.metadata.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            context.t('METADADOS'),
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          for (final entry in node.metadata.entries)
            if (entry.value != null && entry.value.toString().isNotEmpty)
              _DetailRow(label: entry.key, value: entry.value.toString()),
        ],
        const SizedBox(height: 14),
        TextButton.icon(
          onPressed: () => onAction(RepositoryNodeAction.delete),
          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
          label: Text(
            context.t('Excluir'),
            style: const TextStyle(color: Colors.redAccent),
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          SelectableText(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

