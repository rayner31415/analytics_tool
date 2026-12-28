import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../models/notebook_models.dart';
import 'notebook_output_renderer.dart';

/// Voilà-style clean presentation view of a [NotebookDoc].
///
/// Hides all code editors and renders only Markdown narratives and rich
/// interactive cell outputs (KPI HTML, Matplotlib/R charts, Plotly charts,
/// DataFrames, and Jupyter widgets) in a responsive 1- or 2-column grid.
class NotebookVoilaView extends StatefulWidget {
  const NotebookVoilaView({
    super.key,
    required this.doc,
    required this.runningAll,
    required this.onRunAll,
    required this.onPublishDashboard,
    required this.onExitVoila,
    this.onWidgetEvent,
  });

  final NotebookDoc doc;
  final bool runningAll;
  final VoidCallback onRunAll;
  final VoidCallback onPublishDashboard;
  final VoidCallback onExitVoila;
  final NotebookWidgetEventHandler? onWidgetEvent;

  @override
  State<NotebookVoilaView> createState() => _NotebookVoilaViewState();
}

class _NotebookVoilaViewState extends State<NotebookVoilaView> {
  int _columns = 1;
  bool _showMarkdown = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final visibleCells = widget.doc.cells.where((cell) {
      if (cell.cellType == 'markdown') {
        return _showMarkdown && cell.source.trim().isNotEmpty;
      }
      return cell.outputs.isNotEmpty || cell.isRunning;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Voilà presentation sub-header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: cs.primaryContainer.withValues(alpha: 0.28),
            border: Border(
              bottom: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.dashboard_customize_outlined, size: 20, color: cs.primary),
              Text(
                '${context.t('Modo Voilà')} · ${widget.doc.title}',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(
                    value: 1,
                    icon: const Icon(Icons.view_agenda_outlined, size: 15),
                    label: Text(context.t('1 Coluna')),
                  ),
                  ButtonSegment(
                    value: 2,
                    icon: const Icon(Icons.grid_view_outlined, size: 15),
                    label: Text(context.t('2 Colunas')),
                  ),
                ],
                selected: {_columns},
                onSelectionChanged: (sel) => setState(() => _columns = sel.first),
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                ),
              ),
              FilterChip(
                selected: _showMarkdown,
                label: Text(context.t('Textos Markdown')),
                onSelected: (v) => setState(() => _showMarkdown = v),
                visualDensity: VisualDensity.compact,
              ),
              FilledButton.tonalIcon(
                onPressed: widget.runningAll ? null : widget.onRunAll,
                icon: widget.runningAll
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 17),
                label: Text(context.t('Atualizar (Voilà)')),
              ),
              FilledButton.icon(
                onPressed: widget.onPublishDashboard,
                icon: const Icon(Icons.publish_rounded, size: 17),
                label: Text(context.t('Publicar Dashboard')),
              ),
              OutlinedButton.icon(
                onPressed: widget.onExitVoila,
                icon: const Icon(Icons.code_rounded, size: 17),
                label: Text(context.t('Voltar ao Editor')),
              ),
            ],
          ),
        ),

        // Rendered Voilà dashboard body
        Expanded(
          child: visibleCells.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_graph_outlined,
                          size: 48,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          context.t('Nenhuma saída renderizada ainda.'),
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: widget.runningAll ? null : widget.onRunAll,
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text(context.t('Executar Tudo')),
                        ),
                      ],
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final effectiveCols =
                        constraints.maxWidth < 920 ? 1 : _columns;
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (effectiveCols == 1)
                          for (final cell in visibleCells)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: _VoilaCellCard(
                                cell: cell,
                                onWidgetEvent: widget.onWidgetEvent,
                              ),
                            )
                        else
                          _buildTwoColumnLayout(visibleCells),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildTwoColumnLayout(List<NotebookCell> cells) {
    final rows = <Widget>[];
    var i = 0;
    while (i < cells.length) {
      final current = cells[i];
      // Markdown headers span full width for clean dashboard sections
      if (current.cellType == 'markdown') {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _VoilaCellCard(
              cell: current,
              onWidgetEvent: widget.onWidgetEvent,
            ),
          ),
        );
        i++;
        continue;
      }
      final next = (i + 1 < cells.length && cells[i + 1].cellType != 'markdown')
          ? cells[i + 1]
          : null;
      if (next != null) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _VoilaCellCard(
                    cell: current,
                    onWidgetEvent: widget.onWidgetEvent,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _VoilaCellCard(
                    cell: next,
                    onWidgetEvent: widget.onWidgetEvent,
                  ),
                ),
              ],
            ),
          ),
        );
        i += 2;
      } else {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _VoilaCellCard(
              cell: current,
              onWidgetEvent: widget.onWidgetEvent,
            ),
          ),
        );
        i++;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _VoilaCellCard extends StatelessWidget {
  const _VoilaCellCard({
    required this.cell,
    this.onWidgetEvent,
  });

  final NotebookCell cell;
  final NotebookWidgetEventHandler? onWidgetEvent;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (cell.cellType == 'markdown') {
      return Card(
        elevation: 0,
        color: cs.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.4)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SelectionArea(
            child: GptMarkdown(
              cell.source,
              useDollarSignsForLatex: true,
            ),
          ),
        ),
      );
    }

    return Card(
      elevation: 0,
      color: cs.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: cell.isRunning
            ? const SizedBox(
                height: 150,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SkeletonBox(height: 14),
                    SizedBox(height: 10),
                    Expanded(
                      child: SkeletonBox(borderRadius: AppTokens.radiusSm),
                    ),
                  ],
                ),
              )
            : NotebookOutputRenderer(
                outputs: cell.outputs,
                onWidgetEvent: onWidgetEvent,
              ),
      ),
    );
  }
}

