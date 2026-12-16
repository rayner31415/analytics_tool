import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';
import 'sql_editor.dart';

enum MarkdownViewMode { edit, split, preview }

/// Reusable Markdown + LaTeX editor and viewer widget for documenting
/// statistical methodologies, formulas, assumptions, and reports.
class MarkdownEditorWidget extends StatefulWidget {
  const MarkdownEditorWidget({
    super.key,
    required this.controller,
    this.initialMode = MarkdownViewMode.split,
    this.readOnly = false,
    this.minHeight = 360,
    this.hintText,
    this.onChanged,
  });

  final TextEditingController controller;
  final MarkdownViewMode initialMode;
  final bool readOnly;
  final double minHeight;
  final String? hintText;
  final ValueChanged<String>? onChanged;

  @override
  State<MarkdownEditorWidget> createState() => _MarkdownEditorWidgetState();
}

class _MarkdownEditorWidgetState extends State<MarkdownEditorWidget> {
  late MarkdownViewMode _mode;

  @override
  void initState() {
    super.initState();
    _mode = widget.readOnly ? MarkdownViewMode.preview : widget.initialMode;
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant MarkdownEditorWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
    if (widget.readOnly && _mode != MarkdownViewMode.preview) {
      _mode = MarkdownViewMode.preview;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  void _wrapSelection(String prefix, String suffix, String placeholder) {
    if (widget.readOnly) return;
    final ctrl = widget.controller;
    final text = ctrl.text;
    final sel = ctrl.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final selected = start < end ? text.substring(start, end) : placeholder;
    final inserted = '$prefix$selected$suffix';
    final nextText = text.replaceRange(start, end, inserted);
    ctrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: start + prefix.length,
        extentOffset: start + prefix.length + selected.length,
      ),
    );
    widget.onChanged?.call(nextText);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.6),
        ),
        color: colors.surface,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.space12,
              vertical: AppTokens.space8,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!widget.readOnly)
                  Wrap(
                    spacing: 2,
                    children: [
                      _ToolbarIcon(
                        icon: Icons.title_rounded,
                        tooltip: 'Título (H2)',
                        onPressed: () => _wrapSelection('\n## ', '\n', 'Seção'),
                      ),
                      _ToolbarIcon(
                        icon: Icons.format_bold_rounded,
                        tooltip: 'Negrito',
                        onPressed: () => _wrapSelection('**', '**', 'texto'),
                      ),
                      _ToolbarIcon(
                        icon: Icons.format_italic_rounded,
                        tooltip: 'Itálico',
                        onPressed: () => _wrapSelection('*', '*', 'texto'),
                      ),
                      _ToolbarIcon(
                        icon: Icons.format_list_bulleted_rounded,
                        tooltip: 'Lista',
                        onPressed: () => _wrapSelection('\n- ', '', 'item'),
                      ),
                      _ToolbarIcon(
                        icon: Icons.functions_rounded,
                        tooltip: 'Fórmula LaTeX',
                        onPressed: () => _wrapSelection(
                          '\n\$\$\n',
                          '\n\$\$\n',
                          r'\hat{y} = \beta_0 + \beta_1 x',
                        ),
                      ),
                      _ToolbarIcon(
                        icon: Icons.code_rounded,
                        tooltip: 'Bloco de código',
                        onPressed: () =>
                            _wrapSelection('\n```python\n', '\n```\n', 'code'),
                      ),
                      _ToolbarIcon(
                        icon: Icons.table_chart_outlined,
                        tooltip: 'Tabela Markdown',
                        onPressed: () => _wrapSelection(
                          '\n| Parâmetro | Descrição |\n|---|---|\n| ',
                          ' | Valor |\n',
                          'param',
                        ),
                      ),
                    ],
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.menu_book_rounded,
                        size: 16,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        AppLocalizations.tr('Documentação'),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                if (!widget.readOnly)
                  SegmentedButton<MarkdownViewMode>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: [
                      ButtonSegment(
                        value: MarkdownViewMode.edit,
                        icon: const Icon(Icons.edit_outlined, size: 15),
                        label: Text(AppLocalizations.tr('Editar')),
                      ),
                      ButtonSegment(
                        value: MarkdownViewMode.split,
                        icon: const Icon(Icons.vertical_split_outlined, size: 15),
                        label: Text(AppLocalizations.tr('Dividido')),
                      ),
                      ButtonSegment(
                        value: MarkdownViewMode.preview,
                        icon: const Icon(Icons.visibility_outlined, size: 15),
                        label: Text(AppLocalizations.tr('Visualizar')),
                      ),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (sel) =>
                        setState(() => _mode = sel.first),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: widget.minHeight,
            child: switch (_mode) {
              MarkdownViewMode.edit => _buildEditor(theme),
              MarkdownViewMode.preview => _buildPreview(theme),
              MarkdownViewMode.split => Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _buildEditor(theme)),
                  VerticalDivider(
                    width: 1,
                    color: colors.outlineVariant.withValues(alpha: 0.5),
                  ),
                  Expanded(child: _buildPreview(theme)),
                ],
              ),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEditor(ThemeData theme) {
    return SqlEditor(
      value: widget.controller.text,
      language: 'markdown',
      readOnly: widget.readOnly,
      onChanged: (newValue) {
        if (widget.controller.text != newValue) {
          widget.controller.value = TextEditingValue(
            text: newValue,
            selection: TextSelection.collapsed(offset: newValue.length),
          );
        }
        widget.onChanged?.call(newValue);
      },
    );
  }

  Widget _buildPreview(ThemeData theme) {
    final text = widget.controller.text.trim();
    if (text.isEmpty) {
      return Center(
        child: Text(
          AppLocalizations.tr('Nenhuma documentação informada.'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTokens.space16),
      child: SelectionArea(
        child: GptMarkdown(
          text,
          useDollarSignsForLatex: true,
        ),
      ),
    );
  }
}

class _ToolbarIcon extends StatelessWidget {
  const _ToolbarIcon({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      onPressed: onPressed,
      icon: Icon(icon),
    );
  }
}

