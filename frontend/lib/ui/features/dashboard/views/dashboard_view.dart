import 'package:flutter/material.dart';

import '../../../../domain/models/dashboard_metrics.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/analytics_charts.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/kpi_card.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/section_card.dart';
import '../view_models/dashboard_view_model.dart';

import '../../../core/l10n/app_localizations.dart';
/// Main analytical dashboard screen.
class DashboardView extends StatefulWidget {
  const DashboardView({
    super.key,
    required this.viewModel,
  });

  final DashboardViewModel viewModel;

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  @override
  void initState() {
    super.initState();
    if (widget.viewModel.overview == null && !widget.viewModel.isLoading) {
      widget.viewModel.load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final vm = widget.viewModel;
        final overview = vm.overview;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < AppTokens.compactMaxWidth;
            final pagePadding = isCompact
                ? AppTokens.pagePaddingCompact
                : AppTokens.pagePaddingWide;

            return SingleChildScrollView(
              padding: pagePadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeader(
                    title: AppLocalizations.tr('Visão Geral Analítica'),
                    subtitle: overview == null
                        ? 'Acompanhe métricas de engajamento, conversão e eventos'
                        : 'Workspace ativo: ${overview.accountName} • Período: ${vm.selectedRange.label}',
                    actions: [
                      SegmentedButton<DateRangePreset>(
                        segments: [
                          for (final preset in DateRangePreset.values)
                            ButtonSegment<DateRangePreset>(
                              value: preset,
                              label: Text(preset.label),
                            ),
                        ],
                        selected: {vm.selectedRange},
                        onSelectionChanged: vm.isLoading
                            ? null
                            : (selection) => vm.setDateRange(selection.first),
                      ),
                      OutlinedButton.icon(
                        onPressed: vm.isLoading
                            ? null
                            : () => vm.load(forceRefresh: true),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(AppLocalizations.tr('Atualizar')),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.space24),
                  if (vm.isLoading && overview == null)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: AppTokens.space48),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (vm.errorMessage != null && overview == null)
                    EmptyStateView(
                      icon: Icons.cloud_off_rounded,
                      title: AppLocalizations.tr('Falha ao carregar dashboard'),
                      message: vm.errorMessage!,
                      actionLabel: 'Tentar novamente',
                      onAction: () => vm.load(forceRefresh: true),
                    )
                  else if (overview != null) ...[
                    if (vm.isLoading) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: AppTokens.space16),
                    ],
                    _KpiGrid(
                      kpis: overview.kpis,
                      availableWidth: constraints.maxWidth -
                          (isCompact ? AppTokens.space32 : AppTokens.space48),
                    ),
                    const SizedBox(height: AppTokens.space20),
                    _ChartsSection(
                      overview: overview,
                      isWide: constraints.maxWidth >= 920,
                    ),
                    const SizedBox(height: AppTokens.space20),
                    _TopEventsCard(events: overview.topEvents),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({
    required this.kpis,
    required this.availableWidth,
  });

  final List<KpiMetric> kpis;
  final double availableWidth;

  @override
  Widget build(BuildContext context) {
    final columns = availableWidth >= 1040
        ? 4
        : availableWidth >= 560
            ? 2
            : 1;
    final spacing = AppTokens.space16;
    final cardWidth = (availableWidth - spacing * (columns - 1)) / columns;

    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [
        for (final kpi in kpis)
          SizedBox(
            width: cardWidth > 180 ? cardWidth : availableWidth,
            child: KpiCard(metric: kpi),
          ),
      ],
    );
  }
}

class _ChartsSection extends StatelessWidget {
  const _ChartsSection({
    required this.overview,
    required this.isWide,
  });

  final DashboardOverview overview;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final trafficCard = SectionCard(
      title: AppLocalizations.tr('Tendência de Tráfego e Retenção'),
      subtitle: AppLocalizations.tr('Sessões e usuários recorrentes ao longo do período'),
      child: TrafficAreaChart(points: overview.trafficSeries),
    );

    final channelsCard = SectionCard(
      title: AppLocalizations.tr('Aquisição por Canal'),
      subtitle: AppLocalizations.tr('Participação de sessões e taxa de conversão'),
      child: _ChannelsBreakdownList(channels: overview.channels),
    );

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 7, child: trafficCard),
          const SizedBox(width: AppTokens.space16),
          Expanded(flex: 5, child: channelsCard),
        ],
      );
    }

    return Column(
      children: [
        trafficCard,
        const SizedBox(height: AppTokens.space16),
        channelsCard,
      ],
    );
  }
}

class _ChannelsBreakdownList extends StatelessWidget {
  const _ChannelsBreakdownList({required this.channels});

  final List<ChannelMetric> channels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;

    return Column(
      children: [
        for (var i = 0; i < channels.length; i++) ...[
          if (i > 0) const SizedBox(height: AppTokens.space16),
          Builder(
            builder: (context) {
              final channel = channels[i];
              final barColor =
                  semantic.chartPalette[i % semantic.chartPalette.length];

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          channel.channel,
                          style: theme.textTheme.labelLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: AppTokens.space8),
                      Text(
                        '${channel.sharePercent.toStringAsFixed(0)}% • conv. ${channel.conversionRate.toStringAsFixed(1)}%',
                        style: AppTypography.tabular(theme.textTheme.bodySmall),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.space8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                    child: LinearProgressIndicator(
                      value: (channel.sharePercent / 100).clamp(0, 1),
                      minHeight: 8,
                      backgroundColor: semantic.surfaceSubtle,
                      valueColor: AlwaysStoppedAnimation<Color>(barColor),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

class _TopEventsCard extends StatelessWidget {
  const _TopEventsCard({required this.events});

  final List<AnalyticsEventRow> events;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SectionCard(
      title: AppLocalizations.tr('Principais Eventos Rastreados'),
      subtitle: AppLocalizations.tr('Volume processado, latência média e taxa de conclusão'),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 640),
          child: DataTable(
            headingRowHeight: 40,
            columns: [
              DataColumn(label: Text(AppLocalizations.tr('Evento'))),
              DataColumn(label: Text(AppLocalizations.tr('Origem'))),
              DataColumn(label: Text(AppLocalizations.tr('Volume')), numeric: true),
              DataColumn(label: Text(AppLocalizations.tr('Latência')), numeric: true),
              DataColumn(label: Text(AppLocalizations.tr('Conversão')), numeric: true),
            ],
            rows: [
              for (final row in events)
                DataRow(
                  cells: [
                    DataCell(
                      Text(
                        row.eventName,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                    DataCell(Text(row.source)),
                    DataCell(
                      Text(
                        '${row.volume}',
                        style: AppTypography.tabular(theme.textTheme.bodyMedium),
                      ),
                    ),
                    DataCell(
                      Text(
                        '${row.avgLatencyMs} ms',
                        style: AppTypography.tabular(theme.textTheme.bodyMedium),
                      ),
                    ),
                    DataCell(
                      Text(
                        '${row.conversionPercent.toStringAsFixed(1)}%',
                        style: AppTypography.tabular(theme.textTheme.labelLarge),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
