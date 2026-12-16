import 'package:flutter/material.dart';

class AdminSummaryItem {
  const AdminSummaryItem({
    required this.label,
    required this.count,
    required this.icon,
    required this.color,
    required this.tabIndex,
  });

  final String label;
  final int count;
  final IconData icon;
  final Color color;
  final int tabIndex;
}

class AdminSummaryBar extends StatelessWidget {
  const AdminSummaryBar({
    super.key,
    required this.items,
    required this.activeTabIndex,
    required this.onSelectTab,
  });

  final List<AdminSummaryItem> items;
  final int activeTabIndex;
  final ValueChanged<int> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 720;
        final cards = [
          for (final item in items)
            _SummaryStatCard(
              item: item,
              selected: activeTabIndex == item.tabIndex,
              scheme: scheme,
              theme: theme,
              onTap: () => onSelectTab(item.tabIndex),
            ),
        ];

        if (isCompact) {
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: cards
                .map((c) => SizedBox(width: (constraints.maxWidth - 10) / 2, child: c))
                .toList(),
          );
        }

        return Row(
          children: [
            for (int i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: cards[i]),
            ],
          ],
        );
      },
    );
  }
}

class _SummaryStatCard extends StatefulWidget {
  const _SummaryStatCard({
    required this.item,
    required this.selected,
    required this.scheme,
    required this.theme,
    required this.onTap,
  });

  final AdminSummaryItem item;
  final bool selected;
  final ColorScheme scheme;
  final ThemeData theme;
  final VoidCallback onTap;

  @override
  State<_SummaryStatCard> createState() => _SummaryStatCardState();
}

class _SummaryStatCardState extends State<_SummaryStatCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final active = widget.selected || _hovered;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _hovered ? -3 : 0, 0),
        decoration: BoxDecoration(
          color: widget.selected
              ? item.color.withValues(alpha: 0.14)
              : widget.scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active
                ? item.color.withValues(alpha: 0.75)
                : widget.scheme.outlineVariant.withValues(alpha: 0.45),
            width: widget.selected ? 1.6 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: item.color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(item.icon, color: item.color, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${item.count}',
                        style: widget.theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: widget.theme.textTheme.labelMedium?.copyWith(
                          color: widget.scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

