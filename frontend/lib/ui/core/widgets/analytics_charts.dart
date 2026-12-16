import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/models/dashboard_metrics.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

import '../l10n/app_localizations.dart';
/// Custom vector dual-series area & line chart aligned with [AppSemanticColors].
class TrafficAreaChart extends StatelessWidget {
  const TrafficAreaChart({
    super.key,
    required this.points,
    this.height = 240,
  });

  final List<TimeSeriesPoint> points;
  final double height;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;
    final theme = Theme.of(context);
    final primaryColor = semantic.chartPalette[0];
    final secondaryColor = semantic.chartPalette[1];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppTokens.space16,
          runSpacing: AppTokens.space8,
          children: [
            _LegendItem(color: primaryColor, label: AppLocalizations.tr('Sessões totais (K)')),
            _LegendItem(color: secondaryColor, label: AppLocalizations.tr('Usuários recorrentes (K)')),
          ],
        ),
        const SizedBox(height: AppTokens.space16),
        SizedBox(
          height: height,
          child: CustomPaint(
            painter: _AreaChartPainter(
              points: points,
              primaryColor: primaryColor,
              secondaryColor: secondaryColor,
              gridColor: semantic.borderSubtle,
              labelStyle: theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11),
            ),
          ),
        ),
        const SizedBox(height: AppTokens.space8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final point in points)
              Text(
                point.label,
                style: theme.textTheme.labelSmall,
              ),
          ],
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: AppTokens.space8),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _AreaChartPainter extends CustomPainter {
  const _AreaChartPainter({
    required this.points,
    required this.primaryColor,
    required this.secondaryColor,
    required this.gridColor,
    required this.labelStyle,
  });

  final List<TimeSeriesPoint> points;
  final Color primaryColor;
  final Color secondaryColor;
  final Color gridColor;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;

    const topPadding = 12.0;
    const bottomPadding = 6.0;
    final chartHeight = math.max(size.height - topPadding - bottomPadding, 10.0);

    // Draw horizontal grid lines
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    for (var i = 0; i <= 4; i++) {
      final y = topPadding + (chartHeight / 4) * i;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final maxValue = points
        .map((p) => math.max(p.primaryValue, p.secondaryValue))
        .reduce(math.max);
    final safeMax = math.max(maxValue * 1.15, 1.0);

    List<Offset> mapOffsets(double Function(TimeSeriesPoint p) selector) {
      return List.generate(points.length, (i) {
        final x = (i / (points.length - 1)) * size.width;
        final ratio = selector(points[i]) / safeMax;
        final y = topPadding + chartHeight * (1 - ratio);
        return Offset(x, y);
      });
    }

    final primaryOffsets = mapOffsets((p) => p.primaryValue);
    final secondaryOffsets = mapOffsets((p) => p.secondaryValue);

    _drawSmoothSeries(
      canvas: canvas,
      size: size,
      baselineY: topPadding + chartHeight,
      offsets: primaryOffsets,
      color: primaryColor,
      fillAlpha: 0.16,
    );

    _drawSmoothSeries(
      canvas: canvas,
      size: size,
      baselineY: topPadding + chartHeight,
      offsets: secondaryOffsets,
      color: secondaryColor,
      fillAlpha: 0.08,
    );
  }

  void _drawSmoothSeries({
    required Canvas canvas,
    required Size size,
    required double baselineY,
    required List<Offset> offsets,
    required Color color,
    required double fillAlpha,
  }) {
    final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 0; i < offsets.length - 1; i++) {
      final current = offsets[i];
      final next = offsets[i + 1];
      final midX = (current.dx + next.dx) / 2;
      linePath.cubicTo(midX, current.dy, midX, next.dy, next.dx, next.dy);
    }

    final areaPath = Path.from(linePath)
      ..lineTo(offsets.last.dx, baselineY)
      ..lineTo(offsets.first.dx, baselineY)
      ..close();

    final areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: fillAlpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    canvas.drawPath(areaPath, areaPaint);

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(linePath, strokePaint);

    final dotPaint = Paint()..color = color;
    for (final offset in offsets) {
      canvas.drawCircle(offset, 3.2, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _AreaChartPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.gridColor != gridColor;
  }
}

