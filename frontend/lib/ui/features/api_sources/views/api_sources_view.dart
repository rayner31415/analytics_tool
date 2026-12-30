import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../repository_manager/models/repository_node.dart';
import '../../repository_manager/widgets/repository_picker_dialog.dart';
import '../models/api_endpoint_source.dart';
import '../view_models/api_sources_view_model.dart';
import '../../../core/messaging/app_messaging.dart';
import '../widgets/api_endpoint_modal.dart';

/// Page for managing and visualizing external API endpoints (HTTP GET via
/// SSRF-protected backend proxy & live WebSocket streams) inside Perspective.
class ApiSourcesView extends StatefulWidget {
  const ApiSourcesView({super.key, required this.authClient});

  final CoreDjangoClient authClient;

  @override
  State<ApiSourcesView> createState() => _ApiSourcesViewState();
}

class _ApiSourcesViewState extends State<ApiSourcesView> {
  late final ApiSourcesViewModel _viewModel;
  final TextEditingController _searchCtrl = TextEditingController();
  final PerspectiveController _perspectiveController = PerspectiveController();
  Map<String, Object?>? _activeConfig;
  bool _savingVisual = false;

  @override
  void initState() {
    super.initState();
    _viewModel = ApiSourcesViewModel(authClient: widget.authClient)
      ..onAppendRows = (batch) {
        if (_perspectiveController.isAttached) {
          _perspectiveController.appendData(batch);
        }
      }
      ..loadEndpoints();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _viewModel.dispose();
    super.dispose();
  }

  Future<void> _openCreateModal({ApiEndpointSource? existing}) async {
    final saved = await showApiEndpointModal(
      context,
      authClient: widget.authClient,
      existing: existing,
    );
    if (saved && mounted) {
      await _viewModel.loadEndpoints(search: _searchCtrl.text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              existing != null
                  ? context.t('Endpoint atualizado com sucesso!')
                  : context.t('Endpoint cadastrado com sucesso!'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _confirmDelete(ApiEndpointSource source) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${ctx.t('Excluir')} "${source.name}"?'),
        content: Text(
          ctx.t(
            'Esta fonte de API e suas credenciais armazenadas serão removidas.',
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
    if (ok == true) {
      await _viewModel.deleteEndpoint(source);
    }
  }

  Future<void> _saveCurrentVisual() async {
    final selected = _viewModel.selected;
    if (!widget.authClient.isAuthenticated ||
        selected == null ||
        _viewModel.rows.isEmpty) {
      return;
    }

    final selection = await RepositoryPickerDialog.saveAs(
      context,
      authClient: widget.authClient,
      title: AppLocalizations.tr('Salvar Visual no Repositório'),
      nodeType: RepositoryNodeType.visualAi,
      initialName: 'API ${selected.name}',
    );
    if (selection == null || !mounted) return;

    setState(() => _savingVisual = true);
    try {
      final liveConfig = await _perspectiveController.saveConfig();
      final config = liveConfig.isNotEmpty
          ? liveConfig
          : (_activeConfig ?? const <String, Object?>{});
      final tableRef = 'api_source:${selected.id}';
      final snapshotJson = selected.isWebSocket
          ? jsonEncode(_viewModel.rows.take(500).toList())
          : '';
      final saved = await widget.authClient.createSavedAnalysis({
        'kind': 'visual_ai',
        'title': selection.name,
        'table_name': tableRef,
        'sql_query': snapshotJson,
        'perspective_config': config,
      });
      final savedId = saved['id'];
      if (savedId != null) {
        await RepositoryPickerDialog.linkOrUpdateNode(
          authClient: widget.authClient,
          nodeType: RepositoryNodeType.visualAi,
          resourceId: '$savedId',
          name: selection.name,
          parentId: selection.parentId,
          description: selection.description,
          metadata: {
            'table_name': tableRef,
            'source_type': 'api_source',
            'api_source_id': selected.id,
            'endpoint_name': selected.name,
          },
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${AppLocalizations.tr('Visualização')} "${selection.name}" ${AppLocalizations.tr('salva em')} ${selection.folderPath}.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${AppLocalizations.tr('Erro ao salvar visual')}: ${AppMessaging.extractMessage(e)}',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingVisual = false);
    }
  }

  Future<void> _openSavedVisualFromRepository() async {
    if (!widget.authClient.isAuthenticated) return;
    final selectedNode = await RepositoryPickerDialog.openItem(
      context,
      authClient: widget.authClient,
      title: AppLocalizations.tr('Abrir Visualização do Repositório'),
      allowedTypes: const {RepositoryNodeType.visualAi},
    );
    if (selectedNode == null || !mounted) return;

    try {
      final visuals = await widget.authClient.getSavedAnalyses(
        kind: 'visual_ai',
      );
      if (!mounted) return;
      final match = visuals.cast<Map<String, Object?>?>().firstWhere(
        (v) => '${v?['id']}' == selectedNode.resourceId,
        orElse: () => null,
      );
      if (match == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.tr('Visualização não encontrada.'),
            ),
          ),
        );
        return;
      }
      final tableRef = (match['table_name'] ?? '').toString();
      if (!tableRef.startsWith('api_source:')) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.tr(
                'Esta visualização não pertence a uma Fonte de API.',
              ),
            ),
          ),
        );
        return;
      }
      final endpointId = int.tryParse(tableRef.substring('api_source:'.length));
      final endpoint = _viewModel.endpoints.cast<ApiEndpointSource?>().firstWhere(
        (e) => e?.id == endpointId,
        orElse: () => null,
      );
      if (endpoint == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.tr('Endpoint associado não encontrado.'),
            ),
          ),
        );
        return;
      }
      final cfg = (match['perspective_config'] as Map?)?.cast<String, Object?>();
      setState(() {
        _activeConfig = cfg != null ? Map<String, Object?>.from(cfg) : null;
      });
      _viewModel.selectEndpoint(endpoint);
      if (!endpoint.isWebSocket) {
        await _viewModel.fetchSelectedGet();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${AppLocalizations.tr('Erro ao abrir visualização')}: ${AppMessaging.extractMessage(e)}',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        final selected = _viewModel.selected;

        return Padding(
          padding: AppTokens.pagePaddingWide,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Page Header
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.api_rounded, color: scheme.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t('Fontes de API (GET & WebSocket)'),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          context.t(
                            'Conecte endpoints REST ou streams WebSocket e explore os dados no Perspective com proteção anti-SSRF.',
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: widget.authClient.isAuthenticated
                        ? _openSavedVisualFromRepository
                        : null,
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: Text(context.t('Abrir Visual')),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: widget.authClient.isAuthenticated
                        ? () => _openCreateModal()
                        : null,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(context.t('Novo Endpoint')),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.space12),

              // Main split view: left endpoints list + right Perspective viewer
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Left endpoints sidebar
                    SizedBox(
                      width: 290,
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: TextField(
                                controller: _searchCtrl,
                                onSubmitted: (v) =>
                                    _viewModel.loadEndpoints(search: v),
                                decoration: InputDecoration(
                                  hintText: context.t('Filtrar endpoints...'),
                                  prefixIcon: const Icon(
                                    Icons.search_rounded,
                                    size: 18,
                                  ),
                                  isDense: true,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ),
                            const Divider(height: 1),
                            Expanded(
                              child: _viewModel.loadingList
                                  ? const ListSkeleton(
                                      itemCount: 6,
                                      leadingCircle: false,
                                      dense: true,
                                    )
                                  : _viewModel.endpoints.isEmpty
                                      ? Center(
                                          child: Padding(
                                            padding: const EdgeInsets.all(16),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.cloud_off_rounded,
                                                  size: 40,
                                                  color: scheme.onSurfaceVariant
                                                      .withValues(alpha: 0.5),
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  context.t(
                                                    'Nenhum endpoint cadastrado.',
                                                  ),
                                                  textAlign: TextAlign.center,
                                                ),
                                                const SizedBox(height: 10),
                                                OutlinedButton.icon(
                                                  onPressed: () =>
                                                      _openCreateModal(),
                                                  icon: const Icon(
                                                    Icons.add_rounded,
                                                    size: 16,
                                                  ),
                                                  label: Text(
                                                    context.t('Cadastrar'),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        )
                                      : ListView.separated(
                                          padding: const EdgeInsets.all(8),
                                          itemCount: _viewModel.endpoints.length,
                                          separatorBuilder: (_, _) =>
                                              const SizedBox(height: 4),
                                          itemBuilder: (context, index) {
                                            final item =
                                                _viewModel.endpoints[index];
                                            final isSel =
                                                selected?.id == item.id;
                                            final badgeColor = item.isWebSocket
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFF6366F1);
                                            return Material(
                                              color: isSel
                                                  ? scheme.primaryContainer
                                                      .withValues(alpha: 0.55)
                                                  : scheme.surfaceContainerLow,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              child: InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                onTap: () {
                                                  setState(
                                                    () => _activeConfig = null,
                                                  );
                                                  _viewModel.selectEndpoint(
                                                    item,
                                                  );
                                                },
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.fromLTRB(
                                                    10,
                                                    8,
                                                    4,
                                                    8,
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 3,
                                                        ),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: badgeColor
                                                              .withValues(
                                                            alpha: 0.16,
                                                          ),
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                            6,
                                                          ),
                                                        ),
                                                        child: Text(
                                                          item.isWebSocket
                                                              ? 'WS'
                                                              : 'GET',
                                                          style: TextStyle(
                                                            fontSize: 10,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color: badgeColor,
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Expanded(
                                                        child: Column(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: [
                                                            Text(
                                                              item.name,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: theme
                                                                  .textTheme
                                                                  .bodyMedium
                                                                  ?.copyWith(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                            ),
                                                            Text(
                                                              item.url,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: theme
                                                                  .textTheme
                                                                  .labelSmall
                                                                  ?.copyWith(
                                                                color: scheme
                                                                    .onSurfaceVariant,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      IconButton(
                                                        tooltip: context.t('Editar'),
                                                        icon: const Icon(
                                                          Icons.edit_outlined,
                                                          size: 16,
                                                        ),
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        onPressed: () =>
                                                            _openCreateModal(
                                                          existing: item,
                                                        ),
                                                      ),
                                                      IconButton(
                                                        tooltip: context.t('Excluir'),
                                                        icon: const Icon(
                                                          Icons.delete_outline,
                                                          size: 16,
                                                        ),
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        onPressed: () =>
                                                            _confirmDelete(
                                                          item,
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
                    ),
                    const SizedBox(width: AppTokens.space12),

                    // Right Perspective Viewer pane
                    Expanded(
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: selected == null
                            ? Center(
                                child: Text(
                                  context.t(
                                    'Selecione ou cadastre um endpoint de API para visualizar os dados no Perspective.',
                                  ),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Endpoint action bar
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.surfaceContainerLow,
                                      border: Border(
                                        bottom: BorderSide(
                                          color: scheme.outlineVariant
                                              .withValues(alpha: 0.45),
                                        ),
                                      ),
                                    ),
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Icon(
                                          selected.endpointType.icon,
                                          size: 20,
                                          color: scheme.primary,
                                        ),
                                        Text(
                                          selected.name,
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Chip(
                                          avatar: const Icon(
                                            Icons.shield_rounded,
                                            size: 14,
                                          ),
                                          label: Text(
                                            selected.isWebSocket
                                                ? 'WSS / WS'
                                                : context.t('Proxy Anti-SSRF'),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        if (_viewModel.statusMessage != null)
                                          Text(
                                            _viewModel.statusMessage!,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        if (selected.isWebSocket) ...[
                                          if (!_viewModel.wsConnected)
                                            FilledButton.icon(
                                              onPressed: _viewModel
                                                  .connectSelectedWebSocket,
                                              icon: const Icon(
                                                Icons.bolt_rounded,
                                                size: 17,
                                              ),
                                              label: Text(
                                                context.t('Conectar WS'),
                                              ),
                                            )
                                          else
                                            OutlinedButton.icon(
                                              onPressed: _viewModel
                                                  .disconnectWebSocket,
                                              icon: const Icon(
                                                Icons.link_off_rounded,
                                                size: 17,
                                              ),
                                              label: Text(
                                                context.t('Desconectar'),
                                              ),
                                            ),
                                          OutlinedButton.icon(
                                            onPressed: _viewModel.rows.isEmpty
                                                ? null
                                                : _viewModel.clearBuffer,
                                            icon: const Icon(
                                              Icons.cleaning_services_outlined,
                                              size: 16,
                                            ),
                                            label: Text(context.t('Limpar')),
                                          ),
                                        ] else
                                          FilledButton.icon(
                                            onPressed: _viewModel.loadingData
                                                ? null
                                                : _viewModel.fetchSelectedGet,
                                            icon: const Icon(
                                              Icons.play_arrow_rounded,
                                              size: 18,
                                            ),
                                            label: Text(
                                              context.t('Carregar Dados'),
                                            ),
                                          ),
                                        if (_viewModel.rows.isNotEmpty &&
                                            widget.authClient.isAuthenticated)
                                          FilledButton.tonalIcon(
                                            onPressed: _savingVisual
                                                ? null
                                                : _saveCurrentVisual,
                                            icon: _savingVisual
                                                ? const SizedBox(
                                                    width: 15,
                                                    height: 15,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                                  )
                                                : const Icon(
                                                    Icons.bookmark_add_outlined,
                                                    size: 17,
                                                  ),
                                            label: Text(
                                              context.t('Salvar Visual'),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (_viewModel.error != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                      color: scheme.errorContainer
                                          .withValues(alpha: 0.5),
                                      child: Text(
                                        _viewModel.error!,
                                        style: TextStyle(
                                          color: scheme.onErrorContainer,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  Expanded(
                                    child: _viewModel.loadingData
                                        ? const TableSkeleton()
                                        : _viewModel.rows.isEmpty
                                            ? Center(
                                                child: Text(
                                                  selected.isWebSocket
                                                      ? context.t(
                                                          'Clique em "Conectar WS" para receber dados em tempo real.',
                                                        )
                                                      : context.t(
                                                          'Clique em "Carregar Dados" para consultar o endpoint via proxy seguro.',
                                                        ),
                                                  style: theme
                                                      .textTheme.bodyMedium
                                                      ?.copyWith(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                                ),
                                              )
                                            : PerspectiveViewerWidget(
                                                key: ValueKey(
                                                  'api-source-${selected.id}-${_activeConfig?.hashCode ?? 0}',
                                                ),
                                                controller:
                                                    _perspectiveController,
                                                data: _viewModel.rows,
                                                config: _activeConfig,
                                              ),
                                  ),
                                ],
                              ),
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
  }
}

