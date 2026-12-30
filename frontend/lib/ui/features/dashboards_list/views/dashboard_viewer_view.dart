import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:sliver_dashboard/sliver_dashboard.dart';
import 'package:web/web.dart' as web;

import '../../../../app/router/app_routes.dart';
import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/permissions/access_policy.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../dashboard_canvas/widgets/kpi_canvas_widget.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../dashboard_canvas/widgets/carousel_canvas_widget.dart';
import '../../dashboard_canvas/widgets/multi_tab_canvas_widget.dart';
import '../../dashboard_canvas/view_models/dashboard_canvas_view_model.dart';
import '../../notebooks/models/notebook_models.dart';
import '../../notebooks/widgets/notebook_output_renderer.dart';

import '../../../core/l10n/app_localizations.dart';

extension _FullscreenDocumentExt on web.Document {
  @JS('fullscreenElement')
  external JSAny? get jsFullscreenElement;
  @JS('exitFullscreen')
  external void jsExitFullscreen();
}

extension _FullscreenElementExt on web.Element {
  @JS('requestFullscreen')
  external void jsRequestFullscreen();
}

/// Read-only dashboard presentation view without reports sidebar or edit controls.
class DashboardViewerView extends StatefulWidget {
  const DashboardViewerView({
    super.key,
    required this.authClient,
    required this.dashboardId,
  });

  final CoreDjangoClient authClient;
  final int? dashboardId;

  @override
  State<DashboardViewerView> createState() => _DashboardViewerViewState();
}

class _DashboardViewerViewState extends State<DashboardViewerView> {
  late final DashboardCanvasViewModel _viewModel;
  late final AnalyticsFastApiClient _fastapiClient;
  bool _loading = true;
  bool _refreshingVoila = false;
  bool _presenting = false;
  JSFunction? _fullscreenListener;
  final Map<String, List<NotebookCellOutput>> _liveNotebookOutputs = {};
  final Map<String, int> _voilaVersion = {};
  final ValueNotifier<int> _voilaTick = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _fastapiClient = AnalyticsFastApiClient(authClient: widget.authClient);
    _viewModel = DashboardCanvasViewModel(authClient: widget.authClient)
      ..setEditMode(false);
    widget.authClient.dashboardsRevision.addListener(_onDashboardsMutated);
    _fullscreenListener = ((web.Event _) {
      if (web.document.jsFullscreenElement == null && _presenting && mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
      }
    }).toJS;
    web.document.addEventListener('fullscreenchange', _fullscreenListener);
    _load();
  }

  void _onDashboardsMutated() {
    if (!mounted || widget.dashboardId == null) return;
    setState(() => _loading = true);
    _load();
  }

  @override
  void didUpdateWidget(covariant DashboardViewerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dashboardId != oldWidget.dashboardId) {
      setState(() => _loading = true);
      _load();
    }
  }

  Future<void> _load() async {
    if (widget.dashboardId != null) {
      await _viewModel.loadDashboard(widget.dashboardId!);
    }
    if (mounted) {
      setState(() => _loading = false);
      if (_hasNotebookCards) {
        // Hydrate live Voilà kernel session immediately so interactive widgets
        // (interact, sliders, buttons) work without manual Refresh.
        await _refreshVoilaCards();
      }
    }
  }

  @override
  void dispose() {
    if (_fullscreenListener != null) {
      web.document.removeEventListener('fullscreenchange', _fullscreenListener);
    }
    if (web.document.jsFullscreenElement != null) {
      try {
        web.document.jsExitFullscreen();
      } catch (_) {}
    }
    widget.authClient.dashboardsRevision.removeListener(_onDashboardsMutated);
    _voilaTick.dispose();
    _viewModel.dispose();
    super.dispose();
  }

  Future<void> _enterPresentationMode() async {
    if (_presenting) return;
    setState(() => _presenting = true);
    try {
      web.document.documentElement?.jsRequestFullscreen();
    } catch (_) {}

    await Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (routeCtx, _, _) {
          final theme = Theme.of(routeCtx);
          final cs = theme.colorScheme;
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () {
                Navigator.of(routeCtx).maybePop();
              },
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                backgroundColor: cs.surface,
                body: Stack(
                  children: [
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.all(AppTokens.space12),
                        child: ListenableBuilder(
                          listenable: _viewModel,
                          builder: (context, _) => _buildDashboardGrid(theme),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Material(
                        color: cs.surface.withValues(alpha: 0.88),
                        elevation: 4,
                        borderRadius: BorderRadius.circular(999),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.slideshow_rounded,
                                size: 16,
                                color: cs.primary,
                              ),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 260),
                                child: Text(
                                  _viewModel.dashboardTitle.isNotEmpty
                                      ? _viewModel.dashboardTitle
                                      : 'Apresentação',
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (_hasNotebookCards) ...[
                                const SizedBox(width: 6),
                                IconButton(
                                  tooltip: AppLocalizations.tr(
                                    'Atualizar (Voilà)',
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  icon: _refreshingVoila
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.refresh_rounded,
                                          size: 17,
                                        ),
                                  onPressed: _refreshingVoila
                                      ? null
                                      : _refreshVoilaCards,
                                ),
                              ],
                              const SizedBox(width: 4),
                              TextButton.icon(
                                onPressed: () =>
                                    Navigator.of(routeCtx).maybePop(),
                                icon: const Icon(
                                  Icons.fullscreen_exit_rounded,
                                  size: 18,
                                ),
                                label: const Text('Sair (Esc)'),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (web.document.jsFullscreenElement != null) {
      try {
        web.document.jsExitFullscreen();
      } catch (_) {}
    }
    if (mounted) {
      setState(() => _presenting = false);
    }
  }

  bool get _hasNotebookCards => _viewModel.cards.values.any(
        (c) => c.config?['type'] == 'notebook_output',
      );

  Future<void> _refreshVoilaCards() async {
    if (_refreshingVoila) return;
    final nbCards = _viewModel.cards.values
        .where((c) => c.config?['type'] == 'notebook_output')
        .toList();
    if (nbCards.isEmpty) return;

    setState(() => _refreshingVoila = true);
    _voilaTick.value++;
    try {
      final warmedNotebooks = <int>{};
      for (final card in nbCards) {
        final cfg = card.config ?? const {};
        final source = (cfg['source'] ?? '').toString();
        if (source.trim().isEmpty) continue;
        final rawNbId = cfg['notebook_id'];
        final notebookIdStr = '${rawNbId ?? widget.dashboardId ?? 'dash'}';
        final notebookPk = rawNbId is int
            ? rawNbId
            : int.tryParse(rawNbId?.toString() ?? '');
        final kernel = (cfg['kernel'] ?? 'python').toString();
        final voilaSessionId = 'voila-$notebookIdStr';

        // Warm up preceding cells from the source notebook once per session so
        // functions/imports/data referenced by the exported widget (e.g. `solve_lorenz`)
        // exist in the `voila-<notebookId>` kernel before running the widget cell.
        if (notebookPk != null && warmedNotebooks.add(notebookPk)) {
          try {
            final nbData = await widget.authClient
                .getNotebook(notebookPk)
                .timeout(const Duration(seconds: 10));
            final nbContent = nbData['nbformat_json'] ?? nbData['content'];
            final rawCells = nbContent is Map ? (nbContent['cells'] as List?) : null;
            if (rawCells != null) {
              for (final rawCell in rawCells) {
                if (rawCell is! Map || rawCell['cell_type'] != 'code') continue;
                final rawSrc = rawCell['source'];
                final cellSrc = rawSrc is List
                    ? rawSrc.map((e) => e.toString()).join()
                    : (rawSrc ?? '').toString();
                if (cellSrc.trim().isEmpty) continue;
                // Stop before running the target card itself twice.
                final targetCellId = cfg['cell_id']?.toString();
                if (targetCellId != null &&
                    targetCellId.isNotEmpty &&
                    rawCell['id']?.toString() == targetCellId) {
                  break;
                }
                final normCell = cellSrc.replaceAll(RegExp(r'\s+'), '');
                final normTarget = source.replaceAll(RegExp(r'\s+'), '');
                if (normCell == normTarget) break;
                await _fastapiClient
                    .executeNotebookCell(
                      notebookId: voilaSessionId,
                      kernel: kernel,
                      code: cellSrc,
                      timeoutSeconds: 15,
                    )
                    .timeout(const Duration(seconds: 16));
              }
            }
          } catch (_) {
            // If notebook was deleted/inaccessible, fall back to running the card source directly.
          }
        }

        final res = await _fastapiClient
            .executeNotebookCell(
              notebookId: voilaSessionId,
              kernel: kernel,
              code: source,
              timeoutSeconds: 20,
            )
            .timeout(const Duration(seconds: 22));
        final rawOutputs = (res['outputs'] as List?) ?? const [];
        final parsed = rawOutputs
            .whereType<Map>()
            .map(
              (o) => NotebookCellOutput.fromJson(Map<String, dynamic>.from(o)),
            )
            .toList();
        if (mounted) {
          setState(() {
            _liveNotebookOutputs[card.id] = parsed;
            _voilaVersion[card.id] = (_voilaVersion[card.id] ?? 0) + 1;
          });
          _voilaTick.value++;
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${AppLocalizations.tr('Erro ao atualizar Voilà')}: ${AppMessaging.extractMessage(e)}',
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _refreshingVoila = false);
        _voilaTick.value++;
      }
    }
  }

  Future<String?> _handleVoilaWidgetEvent(
    CanvasCardData card,
    String widgetId,
    Map<String, dynamic> payload,
  ) async {
    final cfg = card.config ?? const {};
    final notebookId = '${cfg['notebook_id'] ?? widget.dashboardId ?? 'dash'}';
    final res = await _fastapiClient.triggerNotebookWidgetEvent(
      notebookId: 'voila-$notebookId',
      widgetId: widgetId,
      eventType: payload['event_type']?.toString() ?? 'change',
      value: payload['value'],
      values: payload['values'] is Map
          ? Map<String, dynamic>.from(payload['values'] as Map)
          : null,
    );
    if (res['status'] == 'stale') {
      await _refreshVoilaCards();
      final freshId = _extractInteractId(_liveNotebookOutputs[card.id]);
      if (freshId != null && freshId.isNotEmpty) {
        final retry = await _fastapiClient.triggerNotebookWidgetEvent(
          notebookId: 'voila-$notebookId',
          widgetId: freshId,
          eventType: payload['event_type']?.toString() ?? 'change',
          value: payload['value'],
          values: payload['values'] is Map
              ? Map<String, dynamic>.from(payload['values'] as Map)
              : null,
        );
        return retry['html']?.toString();
      }
      return null;
    }
    return res['html']?.toString();
  }

  String? _extractInteractId(List<NotebookCellOutput>? outputs) {
    if (outputs == null) return null;
    final re = RegExp(r'data-interact-root="([^"]+)"');
    for (final out in outputs) {
      final html = out.data['text/html']?.toString();
      if (html != null) {
        final m = re.firstMatch(html);
        if (m != null) return m.group(1);
      }
    }
    return null;
  }

  List<NotebookCellOutput> _outputsForCard(CanvasCardData card) {
    final live = _liveNotebookOutputs[card.id];
    if (live != null) return live;
    final raw = card.config?['outputs'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((o) => NotebookCellOutput.fromJson(Map<String, dynamic>.from(o)))
          .toList();
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        return Padding(
          padding: AppTokens.pagePaddingWide,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: AppLocalizations.tr('Voltar para Meus Dashboards'),
                    onPressed: () => context.go(AppRoutes.dashboardsList),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: AppTokens.space8),
                  Expanded(
                    child: Text(
                      _viewModel.dashboardTitle.isNotEmpty
                          ? _viewModel.dashboardTitle
                          : 'Visualização do Dashboard',
                      style: theme.textTheme.headlineSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_hasNotebookCards) ...[
                    FilledButton.tonalIcon(
                      onPressed: _refreshingVoila ? null : _refreshVoilaCards,
                      icon: _refreshingVoila
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(AppLocalizations.tr('Atualizar (Voilà)')),
                    ),
                    const SizedBox(width: AppTokens.space8),
                  ],
                  FilledButton.tonalIcon(
                    onPressed: _loading ? null : _enterPresentationMode,
                    icon: const Icon(Icons.slideshow_rounded, size: 18),
                    label: Text(AppLocalizations.tr('Apresentar')),
                  ),
                  const SizedBox(width: AppTokens.space8),
                  if (widget.dashboardId != null &&
                      AccessPolicy.canEditDashboards(
                        widget.authClient.currentRole,
                      ))
                    OutlinedButton.icon(
                      onPressed: () => context.go(
                        '${AppRoutes.dashboardCanvas}?id=${widget.dashboardId}',
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(AppLocalizations.tr('Editar')),
                    ),
                ],
              ),
              if (_viewModel.error != null) ...[
                const SizedBox(height: AppTokens.space8),
                Text(
                  _viewModel.error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              const SizedBox(height: AppTokens.space12),
              Expanded(
                child: _loading
                    ? const TableSkeleton()
                    : _viewModel.cards.isEmpty
                        ? Center(
                            child: Text(AppLocalizations.tr('Nenhum card neste dashboard.')),
                          )
                        : _buildDashboardGrid(theme),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDashboardGrid(ThemeData theme) {
    return CustomScrollView(
                            slivers: [
                              SliverDashboard(
                                controller: _viewModel.dashboardController,
                                itemBuilder: (context, item) {
                                  final card = _viewModel.cards[item.id];
                                  if (card == null) {
                                    return const SizedBox.shrink();
                                  }
                                  return Card(
                                    clipBehavior: Clip.antiAlias,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: AppTokens.space12,
                                            vertical: AppTokens.space8,
                                          ),
                                          child: Text(
                                            card.title,
                                            style: theme.textTheme.titleSmall,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const Divider(height: 1),
                                        Expanded(
                                          child: card.config?['type'] ==
                                                  'notebook_markdown'
                                              ? SingleChildScrollView(
                                                  padding: const EdgeInsets.all(
                                                    AppTokens.space12,
                                                  ),
                                                  child: SelectionArea(
                                                    child: GptMarkdown(
                                                      (card.config?['markdown'] ??
                                                              '')
                                                          .toString(),
                                                      useDollarSignsForLatex:
                                                          true,
                                                    ),
                                                  ),
                                                )
                                              : card.config?['type'] ==
                                                  'notebook_output'
                                              ? ValueListenableBuilder<int>(
                                                  valueListenable: _voilaTick,
                                                  builder: (context, _, _) {
                                                    if (_refreshingVoila &&
                                                        !_liveNotebookOutputs
                                                            .containsKey(
                                                          card.id,
                                                        )) {
                                                      return const Center(
                                                        child: Padding(
                                                          padding:
                                                              EdgeInsets.all(
                                                            AppTokens.space16,
                                                          ),
                                                          child: Column(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .min,
                                                            children: [
                                                              CircularProgressIndicator(),
                                                              SizedBox(
                                                                height: 10,
                                                              ),
                                                              Text(
                                                                'Inicializando widget interativo...',
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      );
                                                    }
                                                    return SingleChildScrollView(
                                                      padding:
                                                          const EdgeInsets.all(
                                                        AppTokens.space12,
                                                      ),
                                                      child:
                                                          NotebookOutputRenderer(
                                                        key: ValueKey(
                                                          'nb-out-${card.id}-${_voilaVersion[card.id] ?? 0}',
                                                        ),
                                                        outputs:
                                                            _outputsForCard(
                                                          card,
                                                        ),
                                                        onWidgetEvent:
                                                            (wid, payload) =>
                                                                _handleVoilaWidgetEvent(
                                                          card,
                                                          wid,
                                                          payload,
                                                        ),
                                                      ),
                                                    );
                                                  },
                                                )
                                              : card.config?['type'] ==
                                                  'carousel'
                                              ? CarouselCanvasWidget(
                                                  config:
                                                      card.config ?? const {},
                                                  apiClient: _fastapiClient,
                                                  isEditing: false,
                                                  onConfigChanged: (_) {},
                                                )
                                              : card.config?['type'] ==
                                                  'multi_tab'
                                              ? MultiTabCanvasWidget(
                                                  config:
                                                      card.config ?? const {},
                                                  apiClient: _fastapiClient,
                                                  isEditing: false,
                                                  onConfigChanged: (_) {},
                                                )
                                              : card.config?['type'] == 'kpi'
                                              ? KpiCanvasWidget(
                                                  config: KpiCardConfig.fromJson(
                                                    card.config ?? const {},
                                                  ),
                                                  apiClient: _fastapiClient,
                                                  isEditing: false,
                                                  onConfigChanged: (_) {},
                                                )
                                              : PerspectiveViewerWidget(
                                                  key: ValueKey(
                                                    'viewer-${card.id}',
                                                  ),
                                                  data: card.rows,
                                                  config: card.config,
                                                  defaultSettingsOpen: false,
                                                ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          );
  }
}

