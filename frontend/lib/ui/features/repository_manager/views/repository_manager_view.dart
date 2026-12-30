import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../models/repository_node.dart';
import '../view_models/repository_manager_view_model.dart';
import '../widgets/repository_content_pane.dart';
import '../widgets/repository_dialogs.dart';
import '../widgets/repository_inspector_panel.dart';
import '../widgets/repository_sidebar.dart';
import '../widgets/repository_toolbar.dart';
import '../../../core/messaging/app_messaging.dart';

class RepositoryManagerView extends StatefulWidget {
  const RepositoryManagerView({super.key, required this.authClient});

  final CoreDjangoClient authClient;

  @override
  State<RepositoryManagerView> createState() => _RepositoryManagerViewState();
}

class _RepositoryManagerViewState extends State<RepositoryManagerView> {
  late final RepositoryManagerViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _viewModel = RepositoryManagerViewModel(authClient: widget.authClient);
    _viewModel.initialize();
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  Future<void> _handleOpenNode(RepositoryNode node) async {
    if (node.isFolder) {
      await _viewModel.openFolder(node.id);
      return;
    }
    final route = node.targetRoute();
    if (route != null && mounted) {
      context.go(route);
    }
  }

  Future<void> _handleCreateFolder() async {
    final result = await showDialog<CreateFolderResult>(
      context: context,
      builder: (_) => CreateFolderDialog(
        parentName: _viewModel.currentFolder?.name,
      ),
    );
    if (result == null) return;
    final ok = await _viewModel.createFolder(
      name: result.name,
      description: result.description,
    );
    if (ok) {
      _showSnack('${AppLocalizations.tr('Pasta')} "${result.name}" ${AppLocalizations.tr('criada.')}');
    } else if (_viewModel.errorMessage != null) {
      _showSnack(_viewModel.errorMessage!, isError: true);
    }
  }

  Future<void> _handleLinkResource() async {
    try {
      final resources = await _viewModel.fetchAvailableResources();
      if (!mounted) return;
      final selected = await showDialog<AvailableRepositoryResource>(
        context: context,
        builder: (_) => LinkResourceDialog(resources: resources),
      );
      if (selected == null) return;
      final ok = await _viewModel.linkResource(selected);
      if (ok) {
        _showSnack('"${selected.name}" ${AppLocalizations.tr('vinculado ao repositório.')}');
      } else if (_viewModel.errorMessage != null) {
        _showSnack(_viewModel.errorMessage!, isError: true);
      }
    } catch (e) {
      _showSnack(
        '${AppLocalizations.tr('Erro ao listar recursos')}: ${AppMessaging.extractMessage(e)}',
        isError: true,
      );
    }
  }

  Future<void> _handleDropNode(
    RepositoryNode draggedNode,
    int? targetFolderId,
  ) async {
    final targetName = _viewModel.folderDisplayName(targetFolderId);
    final ok = await _viewModel.moveNode(
      draggedNode,
      targetParentId: targetFolderId,
    );
    if (ok) {
      _showSnack('"${draggedNode.name}" ${AppLocalizations.tr('movido para')} $targetName.');
    } else if (_viewModel.errorMessage != null) {
      _showSnack(_viewModel.errorMessage!, isError: true);
    }
  }

  Future<void> _handleSync() async {
    final count = await _viewModel.syncUnfiled();
    if (_viewModel.errorMessage != null) {
      _showSnack(_viewModel.errorMessage!, isError: true);
    } else if (count > 0) {
      _showSnack('$count ${AppLocalizations.tr('itens sincronizados automaticamente nas pastas.')}');
    } else {
      _showSnack(AppLocalizations.tr('Todos os seus recursos já estão organizados no repositório.'));
    }
  }

  Future<void> _handleAction(
    RepositoryNode node,
    RepositoryNodeAction action,
  ) async {
    switch (action) {
      case RepositoryNodeAction.open:
        await _handleOpenNode(node);
      case RepositoryNodeAction.duplicate:
        if (node.isFolder) {
          _showSnack(
            AppLocalizations.tr('Duplicação de pastas não é suportada.'),
            isError: true,
          );
          return;
        }
        try {
          final dup = await widget.authClient.duplicateRepositoryNode(node.id);
          await _viewModel.refresh();
          if (!mounted) return;
          _showSnack('Cópia criada: "${dup['name']}".');
        } catch (e) {
          if (mounted) _showSnack('Erro ao duplicar: ${AppMessaging.extractMessage(e)}', isError: true);
        }
      case RepositoryNodeAction.rename:
        final result = await showDialog<CreateFolderResult>(
          context: context,
          builder: (_) => RenameNodeDialog(node: node),
        );
        if (result == null) return;
        final ok = await _viewModel.renameNode(
          node,
          name: result.name,
          description: result.description,
        );
        if (ok) {
          _showSnack(AppLocalizations.tr('Item atualizado.'));
        } else if (_viewModel.errorMessage != null) {
          _showSnack(_viewModel.errorMessage!, isError: true);
        }
      case RepositoryNodeAction.move:
        final destinations = _viewModel.validMoveDestinations(node);
        final result = await showDialog<MoveNodeResult>(
          context: context,
          builder: (_) => MoveNodeDialog(
            node: node,
            destinations: destinations,
          ),
        );
        if (result == null) return;
        final ok = await _viewModel.moveNode(
          node,
          targetParentId: result.targetParentId,
        );
        if (ok) {
          _showSnack('"${node.name}" ${AppLocalizations.tr('movido com sucesso.')}');
        } else if (_viewModel.errorMessage != null) {
          _showSnack(_viewModel.errorMessage!, isError: true);
        }
      case RepositoryNodeAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('${ctx.t('Excluir')} "${node.name}"?'),
            content: Text(
              node.isFolder
                  ? ctx.t(
                      'Esta pasta e todos os atalhos dentro dela serão removidos do repositório. Os recursos originais não serão apagados.',
                    )
                  : ctx.t(
                      'Este atalho será removido do repositório. O recurso original continuará existindo.',
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(ctx.t('Cancelar')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(ctx.t('Excluir')),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        final ok = await _viewModel.deleteNode(node);
        if (ok) {
          _showSnack('"${node.name}" ${AppLocalizations.tr('removido.')}');
        } else if (_viewModel.errorMessage != null) {
          _showSnack(_viewModel.errorMessage!, isError: true);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final showSidebar = constraints.maxWidth >= 760;
            final showInspector =
                _viewModel.showInspector && constraints.maxWidth >= 1080;

            return Container(
              margin: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.55),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Row(
                children: [
                  if (showSidebar)
                    RepositorySidebar(
                      viewModel: _viewModel,
                      onDropNode: _handleDropNode,
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        RepositoryToolbar(
                          viewModel: _viewModel,
                          onDropNode: _handleDropNode,
                          onCreateFolder: _handleCreateFolder,
                          onLinkResource: _handleLinkResource,
                          onSync: _handleSync,
                        ),
                        if (_viewModel.errorMessage != null)
                          MaterialBanner(
                            content: Text(_viewModel.errorMessage!),
                            backgroundColor: scheme.errorContainer,
                            actions: [
                              TextButton(
                                onPressed: _viewModel.refresh,
                                child: Text(context.t('Tentar novamente')),
                              ),
                            ],
                          ),
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: RepositoryContentPane(
                                  viewModel: _viewModel,
                                  onOpenNode: _handleOpenNode,
                                  onAction: _handleAction,
                                  onDropNode: _handleDropNode,
                                  onCreateFolder: _handleCreateFolder,
                                  onSync: _handleSync,
                                ),
                              ),
                              if (showInspector)
                                RepositoryInspectorPanel(
                                  viewModel: _viewModel,
                                  onOpenNode: _handleOpenNode,
                                  onAction: _handleAction,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

