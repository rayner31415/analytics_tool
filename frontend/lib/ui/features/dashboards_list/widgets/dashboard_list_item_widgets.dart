import 'package:flutter/material.dart';

import '../../../core/widgets/dashboard_icon_picker.dart';

import '../../../core/l10n/app_localizations.dart';
/// Animated Card representation of a saved [DashboardCanvas] with central hero
/// icon, hover elevation/scale animation, and animated description reveal.
class DashboardGridCard extends StatefulWidget {
  const DashboardGridCard({
    super.key,
    required this.dashboard,
    required this.index,
    required this.onOpen,
    this.onToggleFavorite,
    this.onShare,
    this.onEdit,
    this.onDuplicate,
    this.onDelete,
  });

  final Map<String, Object?> dashboard;
  final int index;
  final VoidCallback onOpen;
  final VoidCallback? onToggleFavorite;
  final VoidCallback? onShare;
  final VoidCallback? onEdit;
  final VoidCallback? onDuplicate;
  final VoidCallback? onDelete;

  @override
  State<DashboardGridCard> createState() => _DashboardGridCardState();
}

class _DashboardGridCardState extends State<DashboardGridCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final itemsCount = (widget.dashboard['items'] as List?)?.length ?? 0;
    final category = (widget.dashboard['category'] as String?) ?? 'geral';
    final title = '${widget.dashboard['title'] ?? ''}';
    final description =
        ((widget.dashboard['description'] as String?) ?? '').trim();
    final iconData = dashboardIconFor(widget.dashboard['icon_name']);
    final isFavorite = widget.dashboard['is_favorite'] == true;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 220 + (widget.index % 6) * 45),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - value)),
          child: child,
        ),
      ),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _hovered ? -5 : 0, 0),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _hovered
                  ? scheme.primary.withValues(alpha: 0.85)
                  : scheme.outlineVariant.withValues(alpha: 0.45),
              width: _hovered ? 1.6 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: (_hovered ? scheme.primary : Colors.black).withValues(
                  alpha: _hovered ? 0.22 : 0.08,
                ),
                blurRadius: _hovered ? 22 : 10,
                offset: Offset(0, _hovered ? 10 : 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onOpen,
            borderRadius: BorderRadius.circular(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Central hero area with large icon + hover description drawer
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Soft gradient backdrop
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: _hovered
                                ? [
                                    scheme.primary.withValues(alpha: 0.24),
                                    scheme.tertiary.withValues(alpha: 0.16),
                                    scheme.surfaceContainerHighest.withValues(
                                      alpha: 0.45,
                                    ),
                                  ]
                                : [
                                    scheme.primary.withValues(alpha: 0.12),
                                    scheme.secondaryContainer.withValues(
                                      alpha: 0.16,
                                    ),
                                    scheme.surfaceContainerHighest.withValues(
                                      alpha: 0.3,
                                    ),
                                  ],
                          ),
                        ),
                      ),
                      // Central icon visual
                      Center(
                        child: AnimatedScale(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutBack,
                          scale: _hovered ? 1.12 : 1.0,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            width: 82,
                            height: 82,
                            decoration: BoxDecoration(
                              color: scheme.surface.withValues(
                                alpha: _hovered ? 0.9 : 0.72,
                              ),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: scheme.primary.withValues(
                                  alpha: _hovered ? 0.55 : 0.22,
                                ),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: scheme.primary.withValues(
                                    alpha: _hovered ? 0.24 : 0.08,
                                  ),
                                  blurRadius: _hovered ? 18 : 8,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Icon(
                              iconData,
                              size: 42,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ),
                      // Top bar: category pill + action buttons
                      Positioned(
                        top: 10,
                        left: 10,
                        right: 8,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surface.withValues(alpha: 0.82),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: scheme.outlineVariant.withValues(
                                    alpha: 0.4,
                                  ),
                                ),
                              ),
                              child: Text(
                                category.toUpperCase(),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                            const Spacer(),
                            if (widget.onToggleFavorite != null)
                              _CardIconAction(
                                tooltip: isFavorite
                                    ? AppLocalizations.tr(
                                        'Remover dos favoritos',
                                      )
                                    : AppLocalizations.tr('Favoritar'),
                                icon: isFavorite
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                iconColor:
                                    isFavorite ? const Color(0xFFF59E0B) : null,
                                onPressed: widget.onToggleFavorite!,
                              ),
                            if (widget.onShare != null)
                              _CardIconAction(
                                tooltip: AppLocalizations.tr('Compartilhar'),
                                icon: Icons.share_outlined,
                                onPressed: widget.onShare!,
                              ),
                            if (widget.onEdit != null)
                              _CardIconAction(
                                tooltip: AppLocalizations.tr('Editar'),
                                icon: Icons.edit_outlined,
                                onPressed: widget.onEdit!,
                              ),
                            if (widget.onDuplicate != null)
                              _CardIconAction(
                                tooltip: AppLocalizations.tr('Duplicar'),
                                icon: Icons.copy_rounded,
                                onPressed: widget.onDuplicate!,
                              ),
                            if (widget.onDelete != null)
                              _CardIconAction(
                                tooltip: AppLocalizations.tr('Excluir'),
                                icon: Icons.delete_outline,
                                onPressed: widget.onDelete!,
                              ),
                          ],
                        ),
                      ),
                      // Animated hover description overlay (if description exists)
                      if (description.isNotEmpty)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: IgnorePointer(
                            child: AnimatedSlide(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              offset: _hovered
                                  ? Offset.zero
                                  : const Offset(0, 1),
                              child: AnimatedOpacity(
                                duration: const Duration(milliseconds: 180),
                                opacity: _hovered ? 1 : 0,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.surfaceContainerHigh
                                        .withValues(alpha: 0.92),
                                    border: Border(
                                      top: BorderSide(
                                        color: scheme.primary.withValues(
                                          alpha: 0.3,
                                        ),
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    description,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurface,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // Card footer: title + cards count
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    border: Border(
                      top: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$itemsCount ${itemsCount == 1 ? 'card' : 'cards'}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onPrimaryContainer,
                          ),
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

class _CardIconAction extends StatelessWidget {
  const _CardIconAction({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.iconColor,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Material(
        color: scheme.surface.withValues(alpha: 0.78),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
          tooltip: tooltip,
          icon: Icon(icon, size: 16, color: iconColor),
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
          padding: EdgeInsets.zero,
          onPressed: onPressed,
        ),
      ),
    );
  }
}

/// Animated horizontal row representation of a saved [DashboardCanvas] with
/// gradient icon tile, hover animation, and animated description reveal.
class DashboardListRow extends StatefulWidget {
  const DashboardListRow({
    super.key,
    required this.dashboard,
    required this.index,
    required this.onOpen,
    this.onToggleFavorite,
    this.onShare,
    this.onEdit,
    this.onDuplicate,
    this.onDelete,
  });

  final Map<String, Object?> dashboard;
  final int index;
  final VoidCallback onOpen;
  final VoidCallback? onToggleFavorite;
  final VoidCallback? onShare;
  final VoidCallback? onEdit;
  final VoidCallback? onDuplicate;
  final VoidCallback? onDelete;

  @override
  State<DashboardListRow> createState() => _DashboardListRowState();
}

class _DashboardListRowState extends State<DashboardListRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final itemsCount = (widget.dashboard['items'] as List?)?.length ?? 0;
    final category = (widget.dashboard['category'] as String?) ?? 'geral';
    final title = '${widget.dashboard['title'] ?? ''}';
    final description =
        ((widget.dashboard['description'] as String?) ?? '').trim();
    final iconData = dashboardIconFor(widget.dashboard['icon_name']);
    final isFavorite = widget.dashboard['is_favorite'] == true;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 200 + (widget.index % 8) * 35),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(12 * (1 - value), 0),
          child: child,
        ),
      ),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(_hovered ? 4 : 0, 0, 0),
          decoration: BoxDecoration(
            color: _hovered
                ? scheme.surfaceContainer
                : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _hovered
                  ? scheme.primary.withValues(alpha: 0.8)
                  : scheme.outlineVariant.withValues(alpha: 0.45),
              width: _hovered ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: (_hovered ? scheme.primary : Colors.black).withValues(
                  alpha: _hovered ? 0.16 : 0.05,
                ),
                blurRadius: _hovered ? 16 : 6,
                offset: Offset(0, _hovered ? 6 : 2),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onOpen,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  // Gradient hero icon thumbnail
                  AnimatedScale(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutBack,
                    scale: _hovered ? 1.08 : 1.0,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: _hovered
                              ? [
                                  scheme.primary.withValues(alpha: 0.28),
                                  scheme.tertiary.withValues(alpha: 0.2),
                                ]
                              : [
                                  scheme.primary.withValues(alpha: 0.14),
                                  scheme.secondaryContainer.withValues(
                                    alpha: 0.2,
                                  ),
                                ],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: scheme.primary.withValues(
                            alpha: _hovered ? 0.55 : 0.22,
                          ),
                        ),
                      ),
                      child: Icon(
                        iconData,
                        size: 26,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  // Title, badges & animated description reveal
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surface.withValues(alpha: 0.8),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: scheme.outlineVariant.withValues(
                                    alpha: 0.45,
                                  ),
                                ),
                              ),
                              child: Text(
                                category.toUpperCase(),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer.withValues(
                                  alpha: 0.55,
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$itemsCount ${itemsCount == 1 ? 'card' : 'cards'}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (description.isNotEmpty)
                          AnimatedSize(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topLeft,
                            child: _hovered
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                      description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                        height: 1.3,
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  // Circular action buttons
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.onToggleFavorite != null)
                        _CardIconAction(
                          tooltip: isFavorite
                              ? AppLocalizations.tr('Remover dos favoritos')
                              : AppLocalizations.tr('Favoritar'),
                          icon: isFavorite
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          iconColor:
                              isFavorite ? const Color(0xFFF59E0B) : null,
                          onPressed: widget.onToggleFavorite!,
                        ),
                      if (widget.onShare != null)
                        _CardIconAction(
                          tooltip: AppLocalizations.tr('Compartilhar'),
                          icon: Icons.share_outlined,
                          onPressed: widget.onShare!,
                        ),
                      if (widget.onEdit != null)
                        _CardIconAction(
                          tooltip: AppLocalizations.tr('Editar'),
                          icon: Icons.edit_outlined,
                          onPressed: widget.onEdit!,
                        ),
                      if (widget.onDuplicate != null)
                        _CardIconAction(
                          tooltip: AppLocalizations.tr('Duplicar'),
                          icon: Icons.copy_rounded,
                          onPressed: widget.onDuplicate!,
                        ),
                      if (widget.onDelete != null)
                        _CardIconAction(
                          tooltip: AppLocalizations.tr('Excluir'),
                          icon: Icons.delete_outline,
                          onPressed: widget.onDelete!,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

