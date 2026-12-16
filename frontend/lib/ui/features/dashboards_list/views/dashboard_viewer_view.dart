import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sliver_dashboard/sliver_dashboard.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/permissions/access_policy.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../dashboard_canvas/widgets/kpi_canvas_widget.dart';
import '../../dashboard_canvas/widgets/multi_tab_canvas_widget.dart';
import '../../dashboard_canvas/view_models/dashboard_canvas_view_model.dart';

import '../../../core/l10n/app_localizations.dart';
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
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _viewModel = DashboardCanvasViewModel(authClient: widget.authClient)
      ..setEditMode(false);
    widget.authClient.dashboardsRevision.addListener(_onDashboardsMutated);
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
    }
  }

  @override
  void dispose() {
    widget.authClient.dashboardsRevision.removeListener(_onDashboardsMutated);
    _viewModel.dispose();
    super.dispose();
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
                        : CustomScrollView(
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
                                                  'multi_tab'
                                              ? MultiTabCanvasWidget(
                                                  config:
                                                      card.config ?? const {},
                                                  apiClient:
                                                      AnalyticsFastApiClient(
                                                    authClient:
                                                        widget.authClient,
                                                  ),
                                                  isEditing: false,
                                                  onConfigChanged: (_) {},
                                                )
                                              : card.config?['type'] == 'kpi'
                                              ? KpiCanvasWidget(
                                                  config: KpiCardConfig.fromJson(
                                                    card.config ?? const {},
                                                  ),
                                                  apiClient:
                                                      AnalyticsFastApiClient(
                                                    authClient:
                                                        widget.authClient,
                                                  ),
                                                  isEditing: false,
                                                  onConfigChanged: (_) {},
                                                )
                                              : PerspectiveViewerWidget(
                                                  key: ValueKey(
                                                    'viewer-${card.id}',
                                                  ),
                                                  data: card.rows,
                                                  config: card.config,
                                                ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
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

