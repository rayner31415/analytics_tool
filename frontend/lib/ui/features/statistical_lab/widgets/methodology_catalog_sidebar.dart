import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../data/builtin_methodologies.dart';

/// MetricGate-style left catalog sidebar listing built-in and user-created
/// statistical methodologies, grouped with category filters and search.
class MethodologyCatalogSidebar extends StatefulWidget {
  const MethodologyCatalogSidebar({
    super.key,
    required this.methodologies,
    required this.selected,
    required this.selectedCategory,
    required this.searchQuery,
    required this.onCategoryChanged,
    required this.onSearchChanged,
    required this.onSelect,
    required this.onCreateNew,
    this.onDelete,
  });

  final List<StatisticalMethodologyItem> methodologies;
  final StatisticalMethodologyItem selected;
  final String selectedCategory;
  final String searchQuery;
  final ValueChanged<String> onCategoryChanged;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<StatisticalMethodologyItem> onSelect;
  final VoidCallback onCreateNew;
  final ValueChanged<StatisticalMethodologyItem>? onDelete;

  @override
  State<MethodologyCatalogSidebar> createState() =>
      _MethodologyCatalogSidebarState();
}

class _MethodologyCatalogSidebarState extends State<MethodologyCatalogSidebar> {
  final ScrollController _categoryScrollCtrl = ScrollController();

  @override
  void dispose() {
    _categoryScrollCtrl.dispose();
    super.dispose();
  }

  void _scrollCategories(double delta) {
    if (!_categoryScrollCtrl.hasClients) return;
    final pos = _categoryScrollCtrl.position;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    _categoryScrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final q = widget.searchQuery.trim().toLowerCase();
    final filtered = widget.methodologies.where((m) {
      if (widget.selectedCategory != 'all' &&
          m.category != widget.selectedCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      return m.name.toLowerCase().contains(q) ||
          m.summary.toLowerCase().contains(q) ||
          m.category.toLowerCase().contains(q);
    }).toList();

    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      padding: const EdgeInsets.all(AppTokens.space12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.menu_book_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.t('Metodologias'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: widget.onCreateNew,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: Text(context.t('Nova')),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            onChanged: widget.onSearchChanged,
            decoration: InputDecoration(
              hintText: context.t('Buscar metodologia...'),
              prefixIcon: const Icon(Icons.search_rounded, size: 18),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              IconButton(
                tooltip: context.t('Rolar para esquerda'),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 26, minHeight: 28),
                iconSize: 18,
                onPressed: () => _scrollCategories(-140),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _categoryScrollCtrl,
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: methodologyCategories.entries.map((entry) {
                      final active = widget.selectedCategory == entry.key;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(context.t(entry.value)),
                          selected: active,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              widget.onCategoryChanged(entry.key),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              IconButton(
                tooltip: context.t('Rolar para direita'),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 26, minHeight: 28),
                iconSize: 18,
                onPressed: () => _scrollCategories(140),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                context.t('Nenhuma metodologia encontrada.'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            )
          else
            ...filtered.map((item) {
              final isSelected = item.isBuiltin
                  ? (widget.selected.isBuiltin &&
                      widget.selected.builtinType == item.builtinType)
                  : (!widget.selected.isBuiltin &&
                      widget.selected.id == item.id);
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: isSelected
                      ? colors.primaryContainer.withValues(alpha: 0.75)
                      : colors.surface.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => widget.onSelect(item),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.name,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: item.isBuiltin
                                      ? colors.secondaryContainer
                                      : colors.tertiaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  item.isBuiltin
                                      ? context.t('Nativo')
                                      : item.engine.toUpperCase(),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (!item.isBuiltin && widget.onDelete != null)
                                IconButton(
                                  tooltip: context.t('Excluir metodologia'),
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 16,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 24,
                                    minHeight: 24,
                                  ),
                                  onPressed: () => widget.onDelete!(item),
                                  icon: const Icon(Icons.delete_outline_rounded),
                                ),
                            ],
                          ),
                          if (item.summary.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              item.summary,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

