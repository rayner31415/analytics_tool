import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/messaging/app_messaging.dart';
import '../models/notebook_models.dart';

class _LayoutItemDraft {
  _LayoutItemDraft({
    required this.cell,
    required this.titleController,
    required this.included,
    required this.w,
    required this.h,
  });

  final NotebookCell cell;
  final TextEditingController titleController;
  bool included;
  int w; // 6 (half width) or 12 (full width)
  int h; // 2..8 grid rows
}

/// Modular Voilà-style Dashboard export dialog with custom widget naming,
/// cell inclusion toggles, width/height sizing, reordering, and a live
/// 12-column grid preview (analogous to Report Builder / Canvas).
class PublishNotebookDashboardDialog extends StatefulWidget {
  const PublishNotebookDashboardDialog({
    super.key,
    required this.doc,
    required this.djangoClient,
    required this.onEnsureExecuted,
  });

  final NotebookDoc doc;
  final CoreDjangoClient djangoClient;
  final Future<void> Function() onEnsureExecuted;

  @override
  State<PublishNotebookDashboardDialog> createState() =>
      _PublishNotebookDashboardDialogState();
}

class _PublishNotebookDashboardDialogState
    extends State<PublishNotebookDashboardDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final List<_LayoutItemDraft> _drafts;

  String _category = 'geral';
  bool _runBeforePublish = true;
  bool _publishing = false;
  String? _error;

  static const _categories = [
    ('geral', 'Geral'),
    ('vendas', 'Vendas'),
    ('financeiro', 'Financeiro'),
    ('operacoes', 'Operações'),
    ('estatistica', 'Estatística'),
  ];

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: '${widget.doc.title} (Dashboard)');
    _descCtrl = TextEditingController(
      text: widget.doc.description.isNotEmpty
          ? widget.doc.description
          : 'Dashboard interativo gerado a partir do notebook "${widget.doc.title}" (${widget.doc.kernel.toUpperCase()}).',
    );
    _drafts = [
      for (var i = 0; i < widget.doc.cells.length; i++)
        _LayoutItemDraft(
          cell: widget.doc.cells[i],
          titleController: TextEditingController(
            text: _defaultWidgetTitle(widget.doc.cells[i], i),
          ),
          included: widget.doc.cells[i].exportToDashboard &&
              (widget.doc.cells[i].cellType == 'markdown'
                  ? widget.doc.cells[i].source.trim().isNotEmpty
                  : true),
          w: widget.doc.cells[i].cellType == 'markdown' ? 12 : 6,
          h: _estimateCardHeight(widget.doc.cells[i]),
        ),
    ];
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    for (final d in _drafts) {
      d.titleController.dispose();
    }
    super.dispose();
  }

  String _defaultWidgetTitle(NotebookCell cell, int idx) {
    if (cell.widgetTitle.trim().isNotEmpty) {
      return cell.widgetTitle.trim();
    }
    final lines = cell.source
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty);
    for (final line in lines) {
      if (line.startsWith('#')) {
        final cleaned = line.replaceFirst(RegExp(r'^#+\s*'), '').trim();
        if (cleaned.isNotEmpty) return cleaned;
      }
    }
    return cell.cellType == 'markdown'
        ? 'Seção ${idx + 1}'
        : 'Visualização ${idx + 1}';
  }

  int _estimateCardHeight(NotebookCell cell) {
    if (cell.cellType == 'markdown') {
      return cell.source.split('\n').length <= 4 ? 2 : 3;
    }
    final hasChart = cell.outputs.any((o) {
      final html = o.data['text/html']?.toString() ?? '';
      return o.data.containsKey('image/png') ||
          o.data.containsKey('image/jpeg') ||
          html.contains('plotly');
    });
    return hasChart ? 5 : 4;
  }

  List<Map<String, Object?>> _computeLayoutPayload() {
    final result = <Map<String, Object?>>[];
    var cursorX = 0;
    var cursorY = 0;
    var rowMaxH = 0;
    const totalCols = 12;

    for (final draft in _drafts) {
      if (!draft.included) continue;
      if (draft.cell.cellType == 'code' && draft.cell.outputs.isEmpty) {
        continue;
      }
      final w = draft.w.clamp(1, totalCols);
      final h = draft.h.clamp(1, 12);
      if (cursorX + w > totalCols) {
        cursorY += rowMaxH;
        cursorX = 0;
        rowMaxH = 0;
      }
      result.add({
        'cell_id': draft.cell.id,
        'title': draft.titleController.text.trim().isEmpty
            ? 'Widget'
            : draft.titleController.text.trim(),
        'included': true,
        'x': cursorX,
        'y': cursorY,
        'w': w,
        'h': h,
      });
      cursorX += w;
      if (h > rowMaxH) rowMaxH = h;
    }
    return result;
  }

  void _moveDraft(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _drafts.length) return;
    setState(() {
      final item = _drafts.removeAt(index);
      _drafts.insert(target, item);
    });
  }

  Future<void> _publish() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = context.t('Informe o título do dashboard.'));
      return;
    }

    setState(() {
      _publishing = true;
      _error = null;
    });

    try {
      final hasAnyOutput = widget.doc.cells.any(
        (c) => c.cellType == 'code' && c.outputs.isNotEmpty,
      );
      if (_runBeforePublish && !hasAnyOutput) {
        await widget.onEnsureExecuted();
      }

      // Sync edited widget titles back to the in-memory notebook cells
      for (final d in _drafts) {
        d.cell.widgetTitle = d.titleController.text.trim();
        d.cell.exportToDashboard = d.included;
      }

      final layoutItems = _computeLayoutPayload();
      if (layoutItems.isEmpty) {
        setState(() {
          _publishing = false;
          _error = context.t(
            'Nenhuma célula com saída selecionada. Execute o notebook antes de publicar.',
          );
        });
        return;
      }

      // Ensure latest cell metadata & outputs are persisted on the notebook
      await widget.djangoClient.updateNotebook(
        id: widget.doc.id,
        nbformatJson: widget.doc.toNbformatJson(),
      );

      final created = await widget.djangoClient.exportNotebookToDashboard(
        notebookId: widget.doc.id,
        payload: {
          'title': title,
          'description': _descCtrl.text.trim(),
          'category': _category,
          'layout_items': layoutItems,
        },
      );

      if (!mounted) return;
      final newId = (created['id'] as num?)?.toInt();
      final router = GoRouter.of(context);
      final messenger = ScaffoldMessenger.of(context);
      final okMsg = context.t('Dashboard Voilà publicado em Meus Dashboards!');
      final openLabel = context.t('Abrir Dashboard');

      Navigator.of(context).pop(newId);

      messenger.showSnackBar(
        SnackBar(
          content: Text(okMsg),
          action: newId != null
              ? SnackBarAction(
                  label: openLabel,
                  onPressed: () =>
                      router.go('${AppRoutes.dashboardView}?id=$newId'),
                )
              : null,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _publishing = false;
          _error =
              '${context.t('Erro ao publicar dashboard')}: ${AppMessaging.extractMessage(e)}';
        });
      }
    }
  }

  Widget _buildGridPreview(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final active = _drafts.where((d) => d.included).toList();
    if (active.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
        ),
        child: Text(
          context.t('Selecione ao menos uma célula para visualizar o layout.'),
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      );
    }

    final rows = <List<_LayoutItemDraft>>[];
    var curRow = <_LayoutItemDraft>[];
    var curW = 0;
    for (final d in active) {
      if (curW + d.w > 12 && curRow.isNotEmpty) {
        rows.add(curRow);
        curRow = [];
        curW = 0;
      }
      curRow.add(d);
      curW += d.w;
    }
    if (curRow.isNotEmpty) rows.add(curRow);

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Column(
        children: [
          for (final r in rows) ...[
            Row(
              children: [
                for (var i = 0; i < r.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    flex: r[i].w,
                    child: Container(
                      height: (r[i].h * 11.0).clamp(26.0, 62.0),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: r[i].cell.cellType == 'markdown'
                            ? cs.secondaryContainer.withValues(alpha: 0.55)
                            : cs.primaryContainer.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          r[i].titleController.text.trim().isEmpty
                              ? 'Widget'
                              : r[i].titleController.text.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (r.fold<int>(0, (acc, e) => acc + e.w) < 12)
                  Spacer(flex: 12 - r.fold<int>(0, (acc, e) => acc + e.w)),
              ],
            ),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.dashboard_customize_outlined, color: cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(context.t('Exportar Notebook para Dashboard')),
          ),
        ],
      ),
      content: SizedBox(
        width: 780,
        height: 540,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header metadata row
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _titleCtrl,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: context.t('Título do Dashboard'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownMenu<String>(
                    menuHeight: 300,
                    expandedInsets: EdgeInsets.zero,
                    initialSelection: _category,
                    enableFilter: true,
                    enableSearch: true,
                    label: Text(context.t('Categoria')),
                    inputDecorationTheme: const InputDecorationTheme(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    dropdownMenuEntries: _categories
                        .map(
                          (c) => DropdownMenuEntry(
                            value: c.$1,
                            label: context.t(c.$2),
                          ),
                        )
                        .toList(),
                    onSelected: (v) {
                      if (v != null) setState(() => _category = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _descCtrl,
              decoration: InputDecoration(
                isDense: true,
                labelText: context.t('Descrição (opcional)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              context.t('Prévia do Layout (12 colunas)'),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 165),
              child: SingleChildScrollView(
                child: _buildGridPreview(context),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  context.t('Widgets (nomeie, reordene e defina tamanho)'),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Checkbox(
                  value: _runBeforePublish,
                  onChanged: (v) =>
                      setState(() => _runBeforePublish = v ?? true),
                  visualDensity: VisualDensity.compact,
                ),
                Text(
                  context.t('Auto-executar se vazio'),
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
            Expanded(
              child: ListView.builder(
                itemCount: _drafts.length,
                itemBuilder: (_, idx) {
                  final d = _drafts[idx];
                  final isMd = d.cell.cellType == 'markdown';
                  final hasOut = d.cell.outputs.isNotEmpty;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: d.included
                          ? cs.surface
                          : cs.surfaceContainerHighest.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          value: d.included,
                          onChanged: (v) =>
                              setState(() => d.included = v ?? false),
                          visualDensity: VisualDensity.compact,
                        ),
                        Icon(
                          isMd ? Icons.notes_rounded : Icons.analytics_outlined,
                          size: 16,
                          color: isMd ? cs.secondary : cs.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: d.titleController,
                            onChanged: (_) => setState(() {}),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                              hintText: context.t('Nome do widget'),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (!isMd && !hasOut) ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: context.t('Célula ainda sem saída'),
                            child: Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: Colors.amber.shade700,
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        SegmentedButton<int>(
                          segments: const [
                            ButtonSegment(value: 6, label: Text('½')),
                            ButtonSegment(value: 12, label: Text('1/1')),
                          ],
                          selected: {d.w},
                          onSelectionChanged: (s) =>
                              setState(() => d.w = s.first),
                          style: const ButtonStyle(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                        const SizedBox(width: 6),
                        DropdownButton<int>(
                          value: d.h,
                          isDense: true,
                          underline: const SizedBox.shrink(),
                          items: [2, 3, 4, 5, 6, 8]
                              .map(
                                (hv) => DropdownMenuItem(
                                  value: hv,
                                  child: Text('H:$hv', style: const TextStyle(fontSize: 12)),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => d.h = v);
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                          visualDensity: VisualDensity.compact,
                          onPressed: idx > 0 ? () => _moveDraft(idx, -1) : null,
                        ),
                        IconButton(
                          icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                          visualDensity: VisualDensity.compact,
                          onPressed: idx < _drafts.length - 1
                              ? () => _moveDraft(idx, 1)
                              : null,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _publishing ? null : () => Navigator.of(context).pop(),
          child: Text(context.t('Cancelar')),
        ),
        FilledButton.icon(
          onPressed: _publishing ? null : _publish,
          icon: _publishing
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.publish_rounded, size: 18),
          label: Text(context.t('Publicar Dashboard')),
        ),
      ],
    );
  }
}
