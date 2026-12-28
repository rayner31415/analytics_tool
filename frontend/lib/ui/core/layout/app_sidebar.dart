import 'package:flutter/material.dart';

import '../../../domain/models/organization_account.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'app_navigation_item.dart';

/// Gmail-inspired left navigation rail/drawer with Compose CTA and Workspace labels.
class AppSidebar extends StatelessWidget {
  const AppSidebar({
    super.key,
    required this.selectedIndex,
    required this.collapsed,
    required this.onSelectIndex,
    required this.onComposePressed,
    this.accounts = const [],
    this.activeAccountId,
    this.onSelectAccount,
    this.onOpenAccounts,
    this.badgeCounts = const {},
    this.orderedItems,
  });

  final int selectedIndex;
  final bool collapsed;
  final ValueChanged<int> onSelectIndex;
  final VoidCallback onComposePressed;
  final List<OrganizationAccount> accounts;
  final String? activeAccountId;
  final ValueChanged<String>? onSelectAccount;
  final VoidCallback? onOpenAccounts;
  final Map<int, int> badgeCounts;

  /// Optional custom display order. When omitted, uses [appNavigationOrder].
  final List<OrderedNavEntry>? orderedItems;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;
    final width = collapsed
        ? AppTokens.sidebarCollapsedWidth
        : AppTokens.sidebarExpandedWidth;

    return AnimatedContainer(
      duration: AppTokens.fastAnimation,
      curve: Curves.easeOutCubic,
      width: width,
      color: Colors.transparent, //semantic.shellBackdrop.withAlpha(0),
      child: Column(
        crossAxisAlignment: collapsed
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              collapsed ? AppTokens.space8 : AppTokens.space12,
              AppTokens.space8,
              collapsed ? AppTokens.space8 : AppTokens.space12,
              AppTokens.space16,
            ),
            child: _GmailComposeButton(
              collapsed: collapsed,
              onPressed: onComposePressed,
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.symmetric(
                horizontal: collapsed ? AppTokens.space8 : AppTokens.space12,
              ),
              children: [
                for (final entry in (orderedItems ?? buildOrderedNavigationItems()))
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppTokens.space4),
                    child: _GmailNavPill(
                      item: entry.item,
                      selected: entry.branchIndex == selectedIndex,
                      collapsed: collapsed,
                      badgeCount: badgeCounts[entry.branchIndex],
                      onTap: () => onSelectIndex(entry.branchIndex),
                    ),
                  ),
                if (!collapsed && accounts.isNotEmpty) ...[
                  const SizedBox(height: AppTokens.space20),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.space12,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          context.t('Workspaces'),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (onOpenAccounts != null)
                          IconButton(
                            tooltip: context.t('Gerenciar contas'),
                            visualDensity: VisualDensity.compact,
                            onPressed: onOpenAccounts,
                            icon: const Icon(Icons.add_rounded, size: 18),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTokens.space4),
                  for (var i = 0; i < accounts.length; i++)
                    _WorkspaceLabelTile(
                      account: accounts[i],
                      dotColor: semantic
                          .chartPalette[i % semantic.chartPalette.length],
                      selected: accounts[i].id == activeAccountId,
                      onTap: () => onSelectAccount?.call(accounts[i].id),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GmailComposeButton extends StatelessWidget {
  const _GmailComposeButton({required this.collapsed, required this.onPressed});

  final bool collapsed;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;
    final theme = Theme.of(context);

    final button = Material(
      color: semantic.composeContainer,
      elevation: 1,
      shadowColor: Colors.black.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(AppTokens.radiusLg),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        child: Container(
          height: 56,
          padding: EdgeInsets.symmetric(
            horizontal: collapsed ? 0 : AppTokens.space20,
          ),
          alignment: collapsed ? Alignment.center : Alignment.centerLeft,
          child: collapsed
              ? Icon(
                  Icons.add_chart_rounded,
                  color: semantic.composeForeground,
                  size: 24,
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add_chart_rounded,
                      color: semantic.composeForeground,
                      size: 22,
                    ),
                    const SizedBox(width: AppTokens.space12),
                    Text(
                      context.t('Nova ação'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: semantic.composeForeground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );

    return collapsed
        ? SizedBox(
            width: 56,
            child: Tooltip(message: context.t('Nova ação'), child: button),
          )
        : button;
  }
}

class _GmailNavPill extends StatelessWidget {
  const _GmailNavPill({
    required this.item,
    required this.selected,
    required this.collapsed,
    required this.onTap,
    this.badgeCount,
  });

  final AppNavigationItem item;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;
  final int? badgeCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;

    final backgroundColor = selected
        ? semantic.activeNavPill
        : Colors.transparent;
    final foregroundColor = selected
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurfaceVariant;

    final pill = Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        child: Container(
          height: 40,
          padding: EdgeInsets.symmetric(
            horizontal: collapsed ? 0 : AppTokens.space16,
          ),
          child: Row(
            mainAxisAlignment: collapsed
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              Icon(
                selected ? item.selectedIcon : item.icon,
                color: foregroundColor,
                size: 20,
              ),
              if (!collapsed) ...[
                const SizedBox(width: AppTokens.space12),
                Expanded(
                  child: Text(
                    context.t(item.label),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: foregroundColor,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (badgeCount != null && badgeCount! > 0)
                  Text(
                    '$badgeCount',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: foregroundColor,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );

    return collapsed
        ? SizedBox(
            width: 48,
            child: Tooltip(message: context.t(item.label), child: pill),
          )
        : pill;
  }
}

class _WorkspaceLabelTile extends StatelessWidget {
  const _WorkspaceLabelTile({
    required this.account,
    required this.dotColor,
    required this.selected,
    required this.onTap,
  });

  final OrganizationAccount account;
  final Color dotColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.space2),
      child: Material(
        color: selected
            ? semantic.activeNavPill.withValues(alpha: 0.55)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.space16),
            child: Row(
              children: [
                Icon(Icons.label_rounded, size: 16, color: dotColor),
                const SizedBox(width: AppTokens.space12),
                Expanded(
                  child: Text(
                    account.name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: selected
                          ? theme.colorScheme.onPrimaryContainer
                          : theme.colorScheme.onSurfaceVariant,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
