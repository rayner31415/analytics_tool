import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_tokens.dart';

/// Single option item for [SearchableMultiSelect].
class SearchableMultiSelectOption<T> {
  const SearchableMultiSelectOption({
    required this.value,
    required this.label,
    this.avatar,
  });

  final T value;
  final String label;
  final Widget? avatar;
}

/// Reusable multi-selection chip group with live text search, selected counter,
/// clear-all shortcut, and bounded scroll height.
class SearchableMultiSelect<T> extends StatefulWidget {
  const SearchableMultiSelect({
    super.key,
    required this.options,
    required this.selectedValues,
    required this.onChanged,
    this.searchHint,
    this.emptyText,
    this.maxHeight = 220,
    this.showClearButton = true,
  });

  final List<SearchableMultiSelectOption<T>> options;
  final Set<T> selectedValues;
  final ValueChanged<Set<T>> onChanged;
  final String? searchHint;
  final String? emptyText;
  final double maxHeight;
  final bool showClearButton;

  @override
  State<SearchableMultiSelect<T>> createState() =>
      _SearchableMultiSelectState<T>();
}

class _SearchableMultiSelectState<T> extends State<SearchableMultiSelect<T>> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (widget.options.isEmpty) {
      return Text(
        widget.emptyText ?? context.t('Nenhuma opção disponível.'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      );
    }

    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.options
        : widget.options
            .where(
              (o) =>
                  o.label.toLowerCase().contains(q) ||
                  o.value.toString().toLowerCase().contains(q),
            )
            .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: widget.searchHint ?? context.t('Filtrar...'),
                  prefixIcon: const Icon(Icons.search_rounded, size: 17),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: context.t('Limpar busca'),
                          icon: const Icon(Icons.close_rounded, size: 16),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${widget.selectedValues.length}/${widget.options.length}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (widget.showClearButton && widget.selectedValues.isNotEmpty) ...[
              const SizedBox(width: 4),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => widget.onChanged(<T>{}),
                child: Text(context.t('Limpar')),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppTokens.space8),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              context.t('Nenhum item encontrado'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          )
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.maxHeight),
            child: SingleChildScrollView(
              child: Wrap(
                spacing: AppTokens.space8,
                runSpacing: AppTokens.space4,
                children: [
                  for (final option in filtered)
                    FilterChip(
                      avatar: widget.selectedValues.contains(option.value)
                          ? null
                          : option.avatar,
                      label: Text(option.label),
                      selected: widget.selectedValues.contains(option.value),
                      onSelected: (isSelected) {
                        final next = Set<T>.from(widget.selectedValues);
                        if (isSelected) {
                          next.add(option.value);
                        } else {
                          next.remove(option.value);
                        }
                        widget.onChanged(next);
                      },
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

