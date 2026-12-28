import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/markdown_editor_widget.dart';
import '../../../core/widgets/sql_editor.dart';
import '../models/notebook_models.dart';
import 'notebook_output_renderer.dart';

/// Single JupyterLab-style notebook cell (Code or Markdown) with execution
/// gutter, CodeMirror 6 editor, action toolbar, and rich output renderer.
class NotebookCellWidget extends StatefulWidget {
  const NotebookCellWidget({
    super.key,
    required this.cell,
    required this.kernel,
    required this.isActive,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onSelect,
    required this.onChanged,
    required this.onRun,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onToggleType,
    required this.onInsertBelow,
    required this.onClearOutput,
    required this.onDelete,
    this.onWidgetEvent,
    this.onComplete,
    this.onWidgetTitleChanged,
  });

  final NotebookCell cell;
  final String kernel; // python | r
  final bool isActive;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onSelect;
  final ValueChanged<String> onChanged;
  final VoidCallback onRun;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onToggleType;
  final ValueChanged<String> onInsertBelow; // 'code' | 'markdown'
  final VoidCallback onClearOutput;
  final VoidCallback onDelete;
  final NotebookWidgetEventHandler? onWidgetEvent;
  final Future<String> Function(String code, int cursorPos)? onComplete;
  final ValueChanged<String>? onWidgetTitleChanged;

  @override
  State<NotebookCellWidget> createState() => _NotebookCellWidgetState();
}

class _NotebookCellWidgetState extends State<NotebookCellWidget> {
  late final TextEditingController _mdController;
  late final TextEditingController _widgetTitleController;
  bool _editingMarkdown = false;
  bool _outputCollapsed = false;
  bool _completionOpen = false;
  int _lineCount = 1;

  int _countLines(String src) =>
      src.isEmpty ? 1 : '\n'.allMatches(src).length + 1;

  @override
  void initState() {
    super.initState();
    _mdController = TextEditingController(text: widget.cell.source);
    _widgetTitleController =
        TextEditingController(text: widget.cell.widgetTitle);
    _lineCount = _countLines(widget.cell.source);
    _editingMarkdown =
        widget.cell.cellType == 'markdown' && widget.cell.source.trim().isEmpty;
  }

  @override
  void didUpdateWidget(covariant NotebookCellWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cell.id != widget.cell.id ||
        (widget.cell.source != _mdController.text && !_editingMarkdown)) {
      _mdController.text = widget.cell.source;
    }
    if (oldWidget.cell.id != widget.cell.id ||
        widget.cell.widgetTitle != _widgetTitleController.text) {
      _widgetTitleController.text = widget.cell.widgetTitle;
    }
    final nextLines = _countLines(widget.cell.source);
    if (oldWidget.cell.id != widget.cell.id || nextLines != _lineCount) {
      _lineCount = nextLines;
    }
  }

  @override
  void dispose() {
    _mdController.dispose();
    _widgetTitleController.dispose();
    super.dispose();
  }

  double _estimateEditorHeight(int lines) {
    final base = lines * 18.4 + 10.0;
    final h = _completionOpen ? base + 190.0 : base;
    return h < 32.0 ? 32.0 : h;
  }

  static final RegExp _sqlMagicHeaderRe = RegExp(
    r'^\s*%%sql(?:\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?:<<)?|\s+<<\s+([A-Za-z_][A-Za-z0-9_]*))?\s*$',
    caseSensitive: false,
  );

  bool _isSqlMagicCell(String source) {
    for (final line in source.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      return _sqlMagicHeaderRe.hasMatch(trimmed);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cell = widget.cell;
    final isCode = cell.cellType == 'code';
    final isSqlCell = isCode && _isSqlMagicCell(cell.source);

    return GestureDetector(
      onTap: widget.onSelect,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          border: Border.all(
            color: widget.isActive
                ? cs.primary
                : cs.outlineVariant.withValues(alpha: 0.45),
            width: widget.isActive ? 1.6 : 1,
          ),
          boxShadow: widget.isActive
              ? [
                  BoxShadow(
                    color: cs.primary.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left JupyterLab execution gutter (no IntrinsicHeight so PlatformViews
            // and MarkdownEditorWidget never fail intrinsic layout checks)
            Container(
              width: 72,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
              decoration: BoxDecoration(
                color: widget.isActive
                    ? cs.primaryContainer.withValues(alpha: 0.35)
                    : cs.surfaceContainerLowest,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(AppTokens.radiusMd),
                  bottomLeft: Radius.circular(AppTokens.radiusMd),
                ),
              ),
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    if (isCode)
                      IconButton(
                        tooltip: context.t('Executar célula (Ctrl+Enter)'),
                        onPressed: cell.isRunning ? null : widget.onRun,
                        iconSize: 20,
                        visualDensity: VisualDensity.compact,
                        icon: cell.isRunning
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: cs.primary,
                                ),
                              )
                            : Icon(
                                Icons.play_arrow_rounded,
                                color: cs.primary,
                              ),
                      )
                    else
                      IconButton(
                        tooltip: _editingMarkdown
                            ? context.t('Visualizar Markdown')
                            : context.t('Editar Markdown'),
                        onPressed: () => setState(
                          () => _editingMarkdown = !_editingMarkdown,
                        ),
                        iconSize: 18,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          _editingMarkdown
                              ? Icons.visibility_outlined
                              : Icons.edit_outlined,
                          color: cs.secondary,
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      isCode
                          ? (cell.isRunning
                              ? '[*]'
                              : '[${cell.executionCount?.toString() ?? ' '}]')
                          : 'MD',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: isCode
                            ? (cell.isRunning ? cs.primary : cs.onSurfaceVariant)
                            : cs.secondary,
                      ),
                    ),
                    if (isCode && cell.durationMs != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        cell.durationMs! >= 1000
                            ? '${(cell.durationMs! / 1000).toStringAsFixed(1)}s'
                            : '${cell.durationMs!.toStringAsFixed(0)}ms',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Main cell body: toolbar + editor + outputs
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: cs.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Compact cell toolbar
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isSqlCell
                                  ? cs.tertiaryContainer.withValues(alpha: 0.7)
                                  : isCode
                                      ? cs.primaryContainer.withValues(alpha: 0.5)
                                      : cs.secondaryContainer.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              isSqlCell
                                  ? 'SQL'
                                  : isCode
                                      ? (widget.kernel == 'r' ? 'R' : 'Python')
                                      : 'Markdown',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: isSqlCell
                                    ? cs.onTertiaryContainer
                                    : isCode
                                        ? cs.onPrimaryContainer
                                        : cs.onSecondaryContainer,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 240,
                            height: 28,
                            child: TextField(
                              controller: _widgetTitleController,
                              onChanged: widget.onWidgetTitleChanged,
                              style: theme.textTheme.labelSmall,
                              decoration: InputDecoration(
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                prefixIcon: const Icon(
                                  Icons.label_outline_rounded,
                                  size: 13,
                                ),
                                prefixIconConstraints: const BoxConstraints(
                                  minWidth: 26,
                                  minHeight: 20,
                                ),
                                hintText: context.t('Nome do widget no Dashboard'),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: context.t('Mover para cima'),
                            icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.canMoveUp ? widget.onMoveUp : null,
                          ),
                          IconButton(
                            tooltip: context.t('Mover para baixo'),
                            icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.canMoveDown ? widget.onMoveDown : null,
                          ),
                          IconButton(
                            tooltip: isCode
                                ? context.t('Converter para Markdown')
                                : context.t('Converter para Código'),
                            icon: Icon(
                              isCode ? Icons.notes_rounded : Icons.code_rounded,
                              size: 16,
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.onToggleType,
                          ),
                          IconButton(
                            tooltip: context.t('Inserir célula de código abaixo'),
                            icon: const Icon(Icons.add_box_outlined, size: 16),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => widget.onInsertBelow('code'),
                          ),
                          if (isCode && cell.outputs.isNotEmpty) ...[
                            IconButton(
                              tooltip: _outputCollapsed
                                  ? context.t('Expandir saída')
                                  : context.t('Recolher saída'),
                              icon: Icon(
                                _outputCollapsed
                                    ? Icons.unfold_more_rounded
                                    : Icons.unfold_less_rounded,
                                size: 16,
                              ),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => setState(
                                () => _outputCollapsed = !_outputCollapsed,
                              ),
                            ),
                            IconButton(
                              tooltip: context.t('Limpar saída'),
                              icon: const Icon(Icons.layers_clear_outlined, size: 16),
                              visualDensity: VisualDensity.compact,
                              onPressed: widget.onClearOutput,
                            ),
                          ],
                          IconButton(
                            tooltip: context.t('Excluir célula'),
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                              color: cs.error,
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.onDelete,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),

                      // Editor / Markdown body
                      if (isCode)
                        SizedBox(
                          height: _estimateEditorHeight(_lineCount),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                            child: SqlEditor(
                              key: ValueKey('nb-ed-${cell.id}-${widget.kernel}'),
                              value: cell.source,
                              language: isSqlCell
                                  ? 'sql'
                                  : (widget.kernel == 'r' ? 'r' : 'python'),
                              onChanged: (val) {
                                widget.onChanged(val);
                                final nextLines = _countLines(val);
                                if (nextLines != _lineCount) {
                                  setState(() => _lineCount = nextLines);
                                }
                              },
                              onComplete: widget.onComplete,
                              onCompletionOpenChange: (isOpen) {
                                if (mounted && _completionOpen != isOpen) {
                                  setState(() => _completionOpen = isOpen);
                                }
                              },
                              onFocus: () {
                                if (!widget.isActive) {
                                  widget.onSelect();
                                }
                              },
                              onExecute: (code) {
                                widget.onChanged(code);
                                widget.onRun();
                              },
                            ),
                          ),
                        )
                      else if (_editingMarkdown)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            MarkdownEditorWidget(
                              controller: _mdController,
                              initialMode: MarkdownViewMode.split,
                              minHeight: 180,
                              onChanged: widget.onChanged,
                            ),
                            const SizedBox(height: 6),
                            TextButton.icon(
                              onPressed: () =>
                                  setState(() => _editingMarkdown = false),
                              icon: const Icon(Icons.check_rounded, size: 16),
                              label: Text(context.t('Visualizar Markdown')),
                            ),
                          ],
                        )
                      else
                        InkWell(
                          onDoubleTap: () =>
                              setState(() => _editingMarkdown = true),
                          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 6,
                              horizontal: 4,
                            ),
                            child: cell.source.trim().isEmpty
                                ? Text(
                                    context.t('Duplo clique para editar Markdown...'),
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: cs.onSurfaceVariant,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  )
                                : SelectionArea(
                                    child: GptMarkdown(
                                      cell.source,
                                      useDollarSignsForLatex: true,
                                    ),
                                  ),
                          ),
                        ),

                      // Rich collapsible outputs (JupyterLab-style)
                      if (isCode && cell.outputs.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: () => setState(
                            () => _outputCollapsed = !_outputCollapsed,
                          ),
                          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHighest
                                  .withValues(alpha: _outputCollapsed ? 0.42 : 0.22),
                              borderRadius: BorderRadius.circular(
                                AppTokens.radiusSm,
                              ),
                              border: Border.all(
                                color: cs.outlineVariant.withValues(alpha: 0.32),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _outputCollapsed
                                      ? Icons.chevron_right_rounded
                                      : Icons.expand_more_rounded,
                                  size: 16,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _outputCollapsed
                                      ? 'Saída recolhida (${cell.outputs.length}) • clique para expandir'
                                      : 'Saída (${cell.outputs.length})',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontStyle: _outputCollapsed
                                        ? FontStyle.italic
                                        : FontStyle.normal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (!_outputCollapsed) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.only(left: 10),
                            decoration: BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: cs.primary.withValues(alpha: 0.45),
                                  width: 3,
                                ),
                              ),
                            ),
                            child: NotebookOutputRenderer(
                              outputs: cell.outputs,
                              onWidgetEvent: widget.onWidgetEvent,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
      ),
    );
  }
}
