import 'package:flutter/material.dart';

/// Design tokens for spacing, border radii, elevation, and layout breakpoints.
abstract final class AppTokens {
  // Spacing scale (4px base unit)
  static const double space2 = 2;
  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;
  static const double space32 = 32;
  static const double space40 = 40;
  static const double space48 = 48;

  // Border radii (Gmail Material 3 rounded containers & pills)
  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
  static const double radiusXl = 24;
  static const double radiusPill = 999;

  // Adaptive breakpoints (window width in logical pixels)
  static const double compactMaxWidth = 600;
  static const double mediumMaxWidth = 1024;
  static const double wideUtilityMinWidth = 1240;
  static const double maxContentWidth = 1520;

  // Gmail-inspired shell dimensions
  static const double sidebarExpandedWidth = 256;
  static const double sidebarCollapsedWidth = 72;
  static const double rightUtilityWidth = 56;
  static const double rightPanelWidth = 296;
  static const double topBarHeight = 64;

  // Durations
  static const Duration fastAnimation = Duration(milliseconds: 180);
  static const Duration normalAnimation = Duration(milliseconds: 260);

  // Common paddings
  static const EdgeInsets pagePaddingCompact = EdgeInsets.all(space16);
  static const EdgeInsets pagePaddingWide = EdgeInsets.all(space24);
  static const EdgeInsets cardPadding = EdgeInsets.all(space20);
}
