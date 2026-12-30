import 'package:flutter/material.dart';

import '../../../core/theme/app_tokens.dart';

/// Compact toggle button displaying the active filter count badge.
class DashboardFiltersToggleButton extends StatelessWidget {
  const DashboardFiltersToggleButton({
    super.key,
    required this.isOpen,
    required this.activeCount,
    required this.onPressed,
  });

  final bool isOpen;
  final int activeCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = activeCount > 0 ? 'Filtros ($activeCount)' : 'Filtros';
    final icon = isOpen ? Icons.filter_alt_off_rounded : Icons.tune_rounded;
    if (isOpen || activeCount > 0) {
      return FilledButton.tonalIcon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label),
      );
    }
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }
}

/// Animated right-side overlay drawer containing search, category, and date
/// range filters so charts stay maximized when filters are hidden.
class DashboardFiltersOverlay extends StatelessWidget {
  const DashboardFiltersOverlay({
    super.key,
    required this.isOpen,
    required this.onClose,
    required this.searchController,
    this.availableCategories = const [],
    this.selectedCategory,
    this.onCategoryChanged,
    required this.dateRange,
    required this.onPickDateRange,
    required this.formatDate,
    required this.onApply,
    required this.onClear,
    required this.hasActiveFilters,
    this.dynamicFilters = const [],
    this.selectedDynamicFilters = const {},
    this.onDynamicFilterChanged,
    this.isLoading = false,
  });

  final bool isOpen;
  final VoidCallback onClose;
  final TextEditingController searchController;
  final List<String> availableCategories;
  final String? selectedCategory;
  final ValueChanged<String?>? onCategoryChanged;
  final DateTimeRange? dateRange;
  final VoidCallback onPickDateRange;
  final String Function(DateTime) formatDate;
  final VoidCallback onApply;
  final VoidCallback onClear;
  final bool hasActiveFilters;
  final List<Map<String, Object?>> dynamicFilters;
  final Map<String, String> selectedDynamicFilters;
  final void Function(String column, String? value)? onDynamicFilterChanged;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    const panelWidth = 340.0;

    return IgnorePointer(
      ignoring: !isOpen,
      child: Stack(
        children: [
          // Subtle animated backdrop scrim
          Positioned.fill(
            child: GestureDetector(
              onTap: onClose,
              child: AnimatedOpacity(
                opacity: isOpen ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.28),
                ),
              ),
            ),
          ),
          // Animated sliding filter card
          AnimatedPositioned(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            top: 0,
            bottom: 0,
            right: isOpen ? 0 : -(panelWidth + 24),
            width: panelWidth,
            child: Material(
              elevation: 10,
              color: cs.surface,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.55),
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Drawer header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 20,
                            color: cs.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Filtros e Busca',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Fechar filtros',
                            icon: const Icon(Icons.close_rounded, size: 20),
                            onPressed: onClose,
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    // Scrollable filter fields
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          TextField(
                            controller: searchController,
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: 'Busca',
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 18,
                              ),
                              hintText: 'Buscar categoria ou produto...',
                              border: const OutlineInputBorder(),
                              suffixIcon: searchController.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(
                                        Icons.clear_rounded,
                                        size: 16,
                                      ),
                                      onPressed: () {
                                        searchController.clear();
                                        onApply();
                                      },
                                    )
                                  : null,
                            ),
                            onSubmitted: (_) {
                              onApply();
                              onClose();
                            },
                          ),
                          const SizedBox(height: AppTokens.space16),
                          Text(
                            'Período',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          OutlinedButton.icon(
                            onPressed: onPickDateRange,
                            icon: const Icon(Icons.date_range_rounded, size: 18),
                            label: Text(
                              dateRange == null
                                  ? 'Selecionar período'
                                  : '${formatDate(dateRange!.start)} → ${formatDate(dateRange!.end)}',
                            ),
                          ),
                          if (dynamicFilters.isNotEmpty) ...[
                            const SizedBox(height: AppTokens.space16),
                            const Divider(height: 1),
                            const SizedBox(height: AppTokens.space12),
                            Text(
                              'Filtros configurados do meio',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 10),
                            for (final df in dynamicFilters) ...[
                              DropdownMenu<String>(
                                key: ValueKey(
                                  'df-${df['column']}-${selectedDynamicFilters['${df['column'] ?? ''}'] ?? ''}',
                                ),
                                initialSelection: selectedDynamicFilters[
                                        '${df['column'] ?? ''}'] ??
                                    '',
                                expandedInsets: EdgeInsets.zero,
                                enableSearch: true,
                                enableFilter: true,
                                requestFocusOnTap: true,
                                label: Text('${df['column'] ?? ''}'),
                                hintText: 'Todos',
                                inputDecorationTheme:
                                    const InputDecorationTheme(
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                dropdownMenuEntries: [
                                  const DropdownMenuEntry<String>(
                                    value: '',
                                    label: 'Todos',
                                  ),
                                  for (final opt in ((df['options'] as List?) ??
                                      const []))
                                    DropdownMenuEntry<String>(
                                      value: '$opt',
                                      label: '$opt',
                                    ),
                                ],
                                onSelected: (v) => onDynamicFilterChanged?.call(
                                  '${df['column'] ?? ''}',
                                  (v == null || v.isEmpty) ? null : v,
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                          ],
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    // Drawer footer actions
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          if (hasActiveFilters)
                            TextButton.icon(
                              onPressed: onClear,
                              icon: const Icon(
                                Icons.filter_alt_off_rounded,
                                size: 16,
                              ),
                              label: const Text('Limpar'),
                            ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: isLoading
                                ? null
                                : () {
                                    onApply();
                                    onClose();
                                  },
                            icon: const Icon(
                              Icons.filter_alt_rounded,
                              size: 16,
                            ),
                            label: const Text('Aplicar'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

