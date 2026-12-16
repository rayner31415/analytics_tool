import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// Animated pulsing placeholder block that adapts to the active [ColorScheme].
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
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHighest;
    final highlight = scheme.surfaceContainerLow;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(base, highlight, _controller.value),
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
        );
      },
    );
  }
}

/// Tabular skeleton placeholder used in place of [PerspectiveViewerWidget]
/// while waiting for backend query results.
class TableSkeleton extends StatelessWidget {
  const TableSkeleton({
    super.key,
    this.rows = 6,
    this.columns = 5,
  });

  final int rows;
  final int columns;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppTokens.space16),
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

