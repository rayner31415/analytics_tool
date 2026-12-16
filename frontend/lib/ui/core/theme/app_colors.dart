import 'package:flutter/material.dart';

/// Gmail / Google Material 3 inspired color palette for Light and Dark modes.
abstract final class AppColors {
  // Google Blue primary + Tonal Compose / Active Pill tokens
  static const Color primary = Color(0xFF0B57D0);
  static const Color primaryDark = Color(0xFFA8C7FA);
  static const Color secondary = Color(0xFF00639B);
  static const Color secondaryDark = Color(0xFF7FCFFF);

  // Gmail Light Shell & Surface hierarchy
  static const Color lightShellBackdrop = Color(0xFFF6F8FC);
  static const Color lightSearchSurface = Color(0xFFEAF1FB);
  static const Color lightActiveNavPill = Color(0xFFD3E3FD);
  static const Color lightComposeContainer = Color(0xFFC2E7FF);
  static const Color lightComposeForeground = Color(0xFF001D35);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceSubtle = Color(0xFFF2F6FC);
  static const Color lightBorder = Color(0xFFE1E3E1);
  static const Color lightTextPrimary = Color(0xFF1F1F1F);
  static const Color lightTextSecondary = Color(0xFF444746);
  static const Color lightTextMuted = Color(0xFF747775);

  // Gmail Dark Shell & Surface hierarchy
  static const Color darkShellBackdrop = Color(0xFF111318);
  static const Color darkSearchSurface = Color(0xFF282A2F);
  static const Color darkActiveNavPill = Color(0xFF394457);
  static const Color darkComposeContainer = Color(0xFF004A77);
  static const Color darkComposeForeground = Color(0xFFC2E7FF);
  static const Color darkSurface = Color(0xFF1B1D22);
  static const Color darkSurfaceSubtle = Color(0xFF24272E);
  static const Color darkBorder = Color(0xFF33363D);
  static const Color darkTextPrimary = Color(0xFFE3E3E3);
  static const Color darkTextSecondary = Color(0xFFC4C7C5);
  static const Color darkTextMuted = Color(0xFF8E918F);

  // Semantic accents
  static const Color successLight = Color(0xFF146C2E);
  static const Color successContainerLight = Color(0xFFC4EED0);
  static const Color successDark = Color(0xFF6DD58C);
  static const Color successContainerDark = Color(0xFF0F5223);

  static const Color warningLight = Color(0xFFB06000);
  static const Color warningContainerLight = Color(0xFFFEF7E0);
  static const Color warningDark = Color(0xFFFDD663);
  static const Color warningContainerDark = Color(0xFF5D3A00);

  static const Color dangerLight = Color(0xFFB3261E);
  static const Color dangerContainerLight = Color(0xFFF9DEDC);
  static const Color dangerDark = Color(0xFFF2B8B5);
  static const Color dangerContainerDark = Color(0xFF8C1D18);

  static const Color infoLight = Color(0xFF0B57D0);
  static const Color infoContainerLight = Color(0xFFD3E3FD);
  static const Color infoDark = Color(0xFFA8C7FA);
  static const Color infoContainerDark = Color(0xFF0842A0);

  // Google-inspired Chart Palette
  static const List<Color> chartPaletteLight = [
    Color(0xFF0B57D0),
    Color(0xFF146C2E),
    Color(0xFFE37400),
    Color(0xFFB3261E),
    Color(0xFF7B1FA2),
  ];

  static const List<Color> chartPaletteDark = [
    Color(0xFFA8C7FA),
    Color(0xFF6DD58C),
    Color(0xFFFDD663),
    Color(0xFFF2B8B5),
    Color(0xFFD0BCFF),
  ];
}

/// Gmail-inspired shell and analytics semantic tokens via [ThemeExtension].
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.shellBackdrop,
    required this.searchSurface,
    required this.activeNavPill,
    required this.composeContainer,
    required this.composeForeground,
    required this.success,
    required this.successContainer,
    required this.warning,
    required this.warningContainer,
    required this.danger,
    required this.dangerContainer,
    required this.info,
    required this.infoContainer,
    required this.surfaceSubtle,
    required this.borderSubtle,
    required this.textMuted,
    required this.chartPalette,
  });

  final Color shellBackdrop;
  final Color searchSurface;
  final Color activeNavPill;
  final Color composeContainer;
  final Color composeForeground;
  final Color success;
  final Color successContainer;
  final Color warning;
  final Color warningContainer;
  final Color danger;
  final Color dangerContainer;
  final Color info;
  final Color infoContainer;
  final Color surfaceSubtle;
  final Color borderSubtle;
  final Color textMuted;
  final List<Color> chartPalette;

  static const light = AppSemanticColors(
    shellBackdrop: AppColors.lightShellBackdrop,
    searchSurface: AppColors.lightSearchSurface,
    activeNavPill: AppColors.lightActiveNavPill,
    composeContainer: AppColors.lightComposeContainer,
    composeForeground: AppColors.lightComposeForeground,
    success: AppColors.successLight,
    successContainer: AppColors.successContainerLight,
    warning: AppColors.warningLight,
    warningContainer: AppColors.warningContainerLight,
    danger: AppColors.dangerLight,
    dangerContainer: AppColors.dangerContainerLight,
    info: AppColors.infoLight,
    infoContainer: AppColors.infoContainerLight,
    surfaceSubtle: AppColors.lightSurfaceSubtle,
    borderSubtle: AppColors.lightBorder,
    textMuted: AppColors.lightTextMuted,
    chartPalette: AppColors.chartPaletteLight,
  );

  static const dark = AppSemanticColors(
    shellBackdrop: AppColors.darkShellBackdrop,
    searchSurface: AppColors.darkSearchSurface,
    activeNavPill: AppColors.darkActiveNavPill,
    composeContainer: AppColors.darkComposeContainer,
    composeForeground: AppColors.darkComposeForeground,
    success: AppColors.successDark,
    successContainer: AppColors.successContainerDark,
    warning: AppColors.warningDark,
    warningContainer: AppColors.warningContainerDark,
    danger: AppColors.dangerDark,
    dangerContainer: AppColors.dangerContainerDark,
    info: AppColors.infoDark,
    infoContainer: AppColors.infoContainerDark,
    surfaceSubtle: AppColors.darkSurfaceSubtle,
    borderSubtle: AppColors.darkBorder,
    textMuted: AppColors.darkTextMuted,
    chartPalette: AppColors.chartPaletteDark,
  );

  @override
  AppSemanticColors copyWith({
    Color? shellBackdrop,
    Color? searchSurface,
    Color? activeNavPill,
    Color? composeContainer,
    Color? composeForeground,
    Color? success,
    Color? successContainer,
    Color? warning,
    Color? warningContainer,
    Color? danger,
    Color? dangerContainer,
    Color? info,
    Color? infoContainer,
    Color? surfaceSubtle,
    Color? borderSubtle,
    Color? textMuted,
    List<Color>? chartPalette,
  }) {
    return AppSemanticColors(
      shellBackdrop: shellBackdrop ?? this.shellBackdrop,
      searchSurface: searchSurface ?? this.searchSurface,
      activeNavPill: activeNavPill ?? this.activeNavPill,
      composeContainer: composeContainer ?? this.composeContainer,
      composeForeground: composeForeground ?? this.composeForeground,
      success: success ?? this.success,
      successContainer: successContainer ?? this.successContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      danger: danger ?? this.danger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      info: info ?? this.info,
      infoContainer: infoContainer ?? this.infoContainer,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      textMuted: textMuted ?? this.textMuted,
      chartPalette: chartPalette ?? this.chartPalette,
    );
  }

  @override
  AppSemanticColors lerp(covariant AppSemanticColors? other, double t) {
    if (other == null) return this;
    return AppSemanticColors(
      shellBackdrop: Color.lerp(shellBackdrop, other.shellBackdrop, t)!,
      searchSurface: Color.lerp(searchSurface, other.searchSurface, t)!,
      activeNavPill: Color.lerp(activeNavPill, other.activeNavPill, t)!,
      composeContainer: Color.lerp(composeContainer, other.composeContainer, t)!,
      composeForeground: Color.lerp(composeForeground, other.composeForeground, t)!,
      success: Color.lerp(success, other.success, t)!,
      successContainer: Color.lerp(successContainer, other.successContainer, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerContainer: Color.lerp(dangerContainer, other.dangerContainer, t)!,
      info: Color.lerp(info, other.info, t)!,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      chartPalette: t < 0.5 ? chartPalette : other.chartPalette,
    );
  }
}

/// Convenience getter for semantic colors on [BuildContext].
extension AppThemeContext on BuildContext {
  AppSemanticColors get semanticColors =>
      Theme.of(this).extension<AppSemanticColors>() ?? AppSemanticColors.light;
}
