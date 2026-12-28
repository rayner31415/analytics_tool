import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// Animated left-to-right shimmer placeholder block that adapts to the active
/// [ColorScheme] (Light and Dark modes).
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height = 16,
    this.borderRadius = AppTokens.radiusSm,
  });

  final double? width;
  final double height;
  final double borderRadius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final base = isDark
        ? scheme.surfaceContainerHighest.withValues(alpha: 0.55)
        : scheme.surfaceContainerHighest;
    final highlight = isDark
        ? scheme.surfaceContainerHigh.withValues(alpha: 0.95)
        : scheme.surfaceContainerLowest;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final slide = _controller.value * 2.0 - 1.0; // -1.0 -> +1.0
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            gradient: LinearGradient(
              begin: Alignment(slide - 1.0, 0),
              end: Alignment(slide + 1.0, 0),
              colors: [base, highlight, base],
              stops: const [0.1, 0.5, 0.9],
            ),
          ),
        );
      },
    );
  }
}

/// Tabular shimmer skeleton placeholder matching data tables and Perspective grids.
class TableSkeleton extends StatelessWidget {
  const TableSkeleton({
    super.key,
    this.rows = 7,
    this.columns = 5,
    this.padding = const EdgeInsets.all(AppTokens.space16),
  });

  final int rows;
  final int columns;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (var c = 0; c < columns; c++) ...[
                const Expanded(child: SkeletonBox(height: 18)),
                if (c < columns - 1) const SizedBox(width: AppTokens.space12),
              ],
            ],
          ),
          const SizedBox(height: AppTokens.space16),
          const Divider(height: 1),
          const SizedBox(height: AppTokens.space12),
          Expanded(
            child: ListView.separated(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: rows,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: AppTokens.space12),
              itemBuilder: (context, rowIndex) => Row(
                children: [
                  for (var c = 0; c < columns; c++) ...[
                    Expanded(
                      child: SkeletonBox(
                        height: 14,
                        width: rowIndex.isEven ? null : 80,
                      ),
                    ),
                    if (c < columns - 1)
                      const SizedBox(width: AppTokens.space12),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// List-item shimmer skeleton (leading avatar/icon + title + subtitle).
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({
    super.key,
    this.itemCount = 6,
    this.showLeading = true,
    this.leadingCircle = true,
    this.showTrailing = false,
    this.dense = false,
    this.padding = const EdgeInsets.all(12),
  });

  final int itemCount;
  final bool showLeading;
  final bool leadingCircle;
  final bool showTrailing;
  final bool dense;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      itemCount: itemCount,
      separatorBuilder: (_, _) => SizedBox(height: dense ? 10 : 14),
      itemBuilder: (_, idx) => Row(
        children: [
          if (showLeading) ...[
            SkeletonBox(
              width: dense ? 26 : 36,
              height: dense ? 26 : 36,
              borderRadius: leadingCircle ? 999 : AppTokens.radiusSm,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(
                  widthFactor: idx.isEven ? 0.72 : 0.54,
                  child: SkeletonBox(height: dense ? 11 : 13),
                ),
                const SizedBox(height: 6),
                FractionallySizedBox(
                  widthFactor: idx.isEven ? 0.45 : 0.62,
                  child: SkeletonBox(height: dense ? 9 : 11),
                ),
              ],
            ),
          ),
          if (showTrailing) ...[
            const SizedBox(width: 10),
            const SkeletonBox(width: 48, height: 22, borderRadius: 999),
          ],
        ],
      ),
    );
  }
}

/// Tree / folder hierarchy shimmer skeleton for sidebars and pickers.
class TreeSkeleton extends StatelessWidget {
  const TreeSkeleton({
    super.key,
    this.itemCount = 8,
    this.padding = const EdgeInsets.all(12),
  });

  final int itemCount;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      itemCount: itemCount,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final indent = (idx % 3) * 16.0;
        return Padding(
          padding: EdgeInsets.only(left: indent),
          child: Row(
            children: [
              const SkeletonBox(width: 18, height: 18, borderRadius: 4),
              const SizedBox(width: 8),
              Expanded(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: idx.isEven ? 0.75 : 0.55,
                  child: const SkeletonBox(height: 12),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Responsive card-grid shimmer skeleton matching dashboard/repository galleries.
class CardGridSkeleton extends StatelessWidget {
  const CardGridSkeleton({
    super.key,
    this.itemCount = 6,
    this.minCardWidth = 240,
    this.cardHeight = 132,
    this.padding = const EdgeInsets.all(AppTokens.space16),
  });

  final int itemCount;
  final double minCardWidth;
  final double cardHeight;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cols = (constraints.maxWidth / minCardWidth).floor().clamp(1, 4);
          const spacing = 12.0;
          final width = (constraints.maxWidth - (cols - 1) * spacing) / cols;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              for (var i = 0; i < itemCount; i++)
                Container(
                  width: width,
                  height: cardHeight,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const SkeletonBox(
                            width: 32,
                            height: 32,
                            borderRadius: 8,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SkeletonBox(
                              height: 14,
                              width: i.isEven ? null : 100,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const SkeletonBox(height: 11),
                      const SizedBox(height: 8),
                      const FractionallySizedBox(
                        widthFactor: 0.65,
                        child: SkeletonBox(height: 11),
                      ),
                      const Spacer(),
                      const Row(
                        children: [
                          SkeletonBox(width: 64, height: 20, borderRadius: 999),
                          Spacer(),
                          SkeletonBox(width: 48, height: 12),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Compact KPI card shimmer skeleton matching canvas KPI widgets.
class KpiSkeleton extends StatelessWidget {
  const KpiSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FractionallySizedBox(
            widthFactor: 0.55,
            child: SkeletonBox(height: 12),
          ),
          SizedBox(height: 10),
          FractionallySizedBox(
            widthFactor: 0.72,
            child: SkeletonBox(height: 28),
          ),
          SizedBox(height: 8),
          FractionallySizedBox(
            widthFactor: 0.42,
            child: SkeletonBox(height: 10),
          ),
        ],
      ),
    );
  }
}

/// Full detail-page shimmer skeleton (header + KPI strip + section cards).
class DetailSkeleton extends StatelessWidget {
  const DetailSkeleton({
    super.key,
    this.kpiCount = 3,
    this.showAvatar = true,
  });

  final int kpiCount;
  final bool showAvatar;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppTokens.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (showAvatar) ...[
                const SkeletonBox(width: 52, height: 52, borderRadius: 999),
                const SizedBox(width: 14),
              ],
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FractionallySizedBox(
                      widthFactor: 0.4,
                      child: SkeletonBox(height: 20),
                    ),
                    SizedBox(height: 8),
                    FractionallySizedBox(
                      widthFactor: 0.25,
                      child: SkeletonBox(height: 12),
                    ),
                  ],
                ),
              ),
              const SkeletonBox(width: 96, height: 34, borderRadius: 8),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              for (var i = 0; i < kpiCount; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    height: 86,
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                    child: const KpiSkeleton(),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              child: const TableSkeleton(rows: 5, columns: 4),
            ),
          ),
        ],
      ),
    );
  }
}

/// Notebook cells shimmer skeleton matching JupyterLab cell gutter + editor + output.
class NotebookCellsSkeleton extends StatelessWidget {
  const NotebookCellsSkeleton({
    super.key,
    this.cellCount = 3,
    this.padding = const EdgeInsets.all(16),
  });

  final int cellCount;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      itemCount: cellCount,
      separatorBuilder: (_, _) => const SizedBox(height: 14),
      itemBuilder: (_, idx) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          border: Border.all(
            color: cs.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(
              width: 56,
              child: Column(
                children: [
                  SkeletonBox(width: 32, height: 24, borderRadius: 6),
                  SizedBox(height: 6),
                  SkeletonBox(width: 36, height: 10),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      SkeletonBox(width: 54, height: 20, borderRadius: 999),
                      SizedBox(width: 8),
                      SkeletonBox(width: 140, height: 20, borderRadius: 999),
                      Spacer(),
                      SkeletonBox(width: 80, height: 20),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const SkeletonBox(height: 13),
                  const SizedBox(height: 6),
                  FractionallySizedBox(
                    widthFactor: idx.isEven ? 0.78 : 0.62,
                    child: const SkeletonBox(height: 13),
                  ),
                  const SizedBox(height: 6),
                  const FractionallySizedBox(
                    widthFactor: 0.45,
                    child: SkeletonBox(height: 13),
                  ),
                  if (idx == 0) ...[
                    const SizedBox(height: 14),
                    const SkeletonBox(
                      height: 120,
                      borderRadius: AppTokens.radiusSm,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dashboard page shimmer skeleton (KPI row + chart panel + table panel).
class DashboardSkeleton extends StatelessWidget {
  const DashboardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppTokens.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (var i = 0; i < 4; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    height: 92,
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.35),
                      ),
                    ),
                    child: const KpiSkeleton(),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          const SkeletonBox(height: 200, borderRadius: AppTokens.radiusMd),
          const SizedBox(height: 14),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              child: const TableSkeleton(rows: 5, columns: 5),
            ),
          ),
        ],
      ),
    );
  }
}
