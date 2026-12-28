import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:sliver_dashboard/sliver_dashboard.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../notebooks/models/notebook_models.dart';
import '../../notebooks/widgets/notebook_output_renderer.dart';
import 'kpi_canvas_widget.dart';
import 'carousel_canvas_widget.dart';
import 'multi_tab_canvas_widget.dart';
import '../view_models/dashboard_canvas_view_model.dart';

import '../../../core/l10n/app_localizations.dart';
/// Individual card rendered inside [SliverDashboard] on [DashboardCanvasView].
/// Listens directly to [viewModel] so `editMode` transitions always rebuild
/// the card even when [SliverDashboard] caches item widgets.
class DashboardCanvasCard extends StatefulWidget {
  const DashboardCanvasCard({
    super.key,
    required this.card,
    required this.viewModel,
    required this.onRemove,
  });

  final CanvasCardData card;
  final DashboardCanvasViewModel viewModel;
  final VoidCallback onRemove;

  @override
  State<DashboardCanvasCard> createState() => _DashboardCanvasCardState();
}

class _DashboardCanvasCardState extends State<DashboardCanvasCard> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final editMode = widget.viewModel.editMode;
        final card = widget.card;

        return Padding(
          padding: EdgeInsets.all(editMode ? AppTokens.space8 : 0),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: editMode
                      ? theme.colorScheme.surfaceContainerHighest
                      : null,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.space8,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      if (editMode) ...[
                        DashboardDragStartListener(
                          itemId: card.id,
                          child: const Icon(
                            Icons.drag_indicator_rounded,
                            size: 16,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          card.title,
                          style: theme.textTheme.titleSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DashboardGestureExclusion(
                        child: IconButton(
                          tooltip: AppLocalizations.tr('Remover'),
                          icon: const Icon(Icons.close_rounded, size: 16),
                          onPressed: widget.onRemove,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: widget.card.config?['type'] == 'notebook_markdown' &&
                          !editMode
                      ? SingleChildScrollView(
                          padding: const EdgeInsets.all(AppTokens.space12),
                          child: SelectionArea(
                            child: GptMarkdown(
                              (widget.card.config?['markdown'] ?? '').toString(),
                              useDollarSignsForLatex: true,
                            ),
                          ),
                        )
                      : widget.card.config?['type'] == 'notebook_output' &&
                              !editMode
                          ? SingleChildScrollView(
                              padding: const EdgeInsets.all(AppTokens.space12),
                              child: NotebookOutputRenderer(
                                outputs: ((widget.card.config?['outputs']
                                            as List?) ??
                                        const [])
                                    .whereType<Map>()
                                    .map(
                                      (o) => NotebookCellOutput.fromJson(
                                        Map<String, dynamic>.from(o),
                                      ),
                                    )
                                    .toList(),
                              ),
                            )
                          : widget.card.config?['type'] == 'carousel'
                      ? DashboardGestureExclusion(
                          child: CarouselCanvasWidget(
                            key: ValueKey('carousel-${widget.card.id}'),
                            config: widget.card.config ?? const {},
                            apiClient: AnalyticsFastApiClient(
                              authClient: widget.viewModel.authClient,
                            ),
                            isEditing: editMode,
                            isDraggingSidebarTab:
                                widget.viewModel.isDraggingSidebarTab,
                            onDropConsumed:
                                widget.viewModel.markDropConsumedByMultiTab,
                            onConfigChanged: (updatedCfg) {
                              widget.viewModel.updateCardConfig(
                                widget.card.id,
                                updatedCfg,
                              );
                            },
                          ),
                        )
                          : widget.card.config?['type'] == 'multi_tab'
                      ? MultiTabCanvasWidget(
                          key: ValueKey('multitab-${widget.card.id}'),
                          config: widget.card.config ?? const {},
                          apiClient: AnalyticsFastApiClient(
                            authClient: widget.viewModel.authClient,
                          ),
                          isEditing: editMode,
                          isDraggingSidebarTab:
                              widget.viewModel.isDraggingSidebarTab,
                          onDropConsumed:
                              widget.viewModel.markDropConsumedByMultiTab,
                          onConfigChanged: (cfg) => widget.viewModel
                              .updateCardConfig(widget.card.id, cfg),
                        )
                      : widget.card.config?['type'] == 'kpi'
                          ? KpiCanvasWidget(
                              config: KpiCardConfig.fromJson(
                                widget.card.config ?? const {},
                              ),
                              apiClient: AnalyticsFastApiClient(
                                authClient: widget.viewModel.authClient,
                              ),
                              isEditing: editMode,
                              onConfigChanged: (cfg) => widget.viewModel
                                  .updateCardConfig(
                                    widget.card.id,
                                    cfg.toJson(),
                                  ),
                            )
                          : editMode
                              ? Center(
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.all(8),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          card.config?['type'] == 'notebook_markdown'
                                              ? Icons.notes_rounded
                                              : card.config?['type'] == 'notebook_output'
                                                  ? Icons.science_outlined
                                                  : Icons.bar_chart_rounded,
                                          size: 32,
                                          color: theme.colorScheme.primary,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          card.title,
                                          style: theme.textTheme.titleSmall,
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          card.tableName,
                                          style: theme.textTheme.bodySmall,
                                          textAlign: TextAlign.center,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : IgnorePointer(
                                  ignoring:
                                      widget.viewModel.isDraggingSidebarTab,
                                  child: PerspectiveViewerWidget(
                                    key: ValueKey('${card.id}-view'),
                                    data: card.rows,
                                    config: card.config,
                                  ),
                                ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
