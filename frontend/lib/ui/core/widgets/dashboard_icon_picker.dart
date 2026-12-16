import 'package:flutter/material.dart';

/// Modular registry of Material icons available for dashboards.
const Map<String, IconData> kDashboardIcons = {
  'dashboard': Icons.dashboard_rounded,
  'bar_chart': Icons.bar_chart_rounded,
  'pie_chart': Icons.pie_chart_rounded,
  'show_chart': Icons.show_chart_rounded,
  'analytics': Icons.analytics_rounded,
  'table_chart': Icons.table_chart_rounded,
  'insights': Icons.insights_rounded,
  'trending_up': Icons.trending_up_rounded,
  'attach_money': Icons.attach_money_rounded,
  'store': Icons.store_rounded,
};

IconData dashboardIconFor(Object? iconName) {
  final key = (iconName ?? '').toString();
  return kDashboardIcons[key] ?? Icons.dashboard_rounded;
}

class DashboardIconPicker extends StatelessWidget {
  const DashboardIconPicker({
    super.key,
    required this.selectedIcon,
    required this.onSelected,
  });

  final String selectedIcon;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: kDashboardIcons.entries.map((entry) {
        final isSelected = entry.key == selectedIcon;
        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => onSelected(entry.key),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: isSelected
                  ? theme.colorScheme.primary.withValues(alpha: 0.16)
                  : theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outlineVariant,
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Icon(
              entry.value,
              size: 20,
              color: isSelected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      }).toList(),
    );
  }
}

