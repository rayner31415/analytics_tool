import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

enum BadgeTone { success, warning, danger, info, neutral }

/// Compact semantic status pill used across tables, cards, and detail pages.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  final String label;
  final BadgeTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;
    final theme = Theme.of(context);

    final (Color foreground, Color background) = switch (tone) {
      BadgeTone.success => (semantic.success, semantic.successContainer),
      BadgeTone.warning => (semantic.warning, semantic.warningContainer),
      BadgeTone.danger => (semantic.danger, semantic.dangerContainer),
      BadgeTone.info => (semantic.info, semantic.infoContainer),
      BadgeTone.neutral => (
          theme.colorScheme.onSurfaceVariant,
          semantic.surfaceSubtle,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.space12,
        vertical: AppTokens.space4,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: AppTokens.space4),
          ],
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(color: foreground),
          ),
        ],
      ),
    );
  }
}

