import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_tokens.dart';
import 'app_typography.dart';

/// Centralized Light and Dark [ThemeData] styled after Gmail Material 3.
abstract final class AppTheme {
  static ThemeData light({ColorScheme? colorScheme}) {
    final scheme = colorScheme ??
        const ColorScheme.light(
          primary: AppColors.primary,
          onPrimary: Colors.white,
          primaryContainer: AppColors.lightActiveNavPill,
          onPrimaryContainer: AppColors.lightComposeForeground,
          secondary: AppColors.secondary,
          onSecondary: Colors.white,
          secondaryContainer: AppColors.lightComposeContainer,
          onSecondaryContainer: AppColors.lightComposeForeground,
          surface: AppColors.lightSurface,
          onSurface: AppColors.lightTextPrimary,
          surfaceContainerHighest: AppColors.lightSurfaceSubtle,
          onSurfaceVariant: AppColors.lightTextSecondary,
          outline: AppColors.lightBorder,
          error: AppColors.dangerLight,
          onError: Colors.white,
        );

    final semantic = colorScheme != null
        ? _semanticFromScheme(colorScheme, isDark: false)
        : AppSemanticColors.light;

    return _buildTheme(
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackground:
          colorScheme != null ? semantic.shellBackdrop : AppColors.lightShellBackdrop,
      semanticColors: semantic,
      textPrimary: scheme.onSurface,
      textSecondary: scheme.onSurfaceVariant,
    );
  }

  static ThemeData dark({ColorScheme? colorScheme}) {
    final scheme = colorScheme ??
        const ColorScheme.dark(
          primary: AppColors.primaryDark,
          onPrimary: Color(0xFF062E6F),
          primaryContainer: AppColors.darkActiveNavPill,
          onPrimaryContainer: AppColors.darkComposeForeground,
          secondary: AppColors.secondaryDark,
          onSecondary: Color(0xFF003355),
          secondaryContainer: AppColors.darkComposeContainer,
          onSecondaryContainer: AppColors.darkComposeForeground,
          surface: AppColors.darkSurface,
          onSurface: AppColors.darkTextPrimary,
          surfaceContainerHighest: AppColors.darkSurfaceSubtle,
          onSurfaceVariant: AppColors.darkTextSecondary,
          outline: AppColors.darkBorder,
          error: AppColors.dangerDark,
          onError: Color(0xFF601410),
        );

    final semantic = colorScheme != null
        ? _semanticFromScheme(colorScheme, isDark: true)
        : AppSemanticColors.dark;

    return _buildTheme(
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackground:
          colorScheme != null ? semantic.shellBackdrop : AppColors.darkShellBackdrop,
      semanticColors: semantic,
      textPrimary: scheme.onSurface,
      textSecondary: scheme.onSurfaceVariant,
    );
  }

  static AppSemanticColors _semanticFromScheme(
    ColorScheme scheme, {
    required bool isDark,
  }) {
    final base = isDark ? AppSemanticColors.dark : AppSemanticColors.light;
    return AppSemanticColors(
      shellBackdrop: scheme.surfaceContainerLowest,
      searchSurface: scheme.surfaceContainerHigh,
      activeNavPill: scheme.secondaryContainer,
      composeContainer: scheme.primaryContainer,
      composeForeground: scheme.onPrimaryContainer,
      success: base.success,
      successContainer: base.successContainer,
      warning: base.warning,
      warningContainer: base.warningContainer,
      danger: scheme.error,
      dangerContainer: scheme.errorContainer,
      info: scheme.primary,
      infoContainer: scheme.primaryContainer,
      surfaceSubtle: scheme.surfaceContainerLow,
      borderSubtle: scheme.outlineVariant,
      textMuted: scheme.onSurfaceVariant,
      chartPalette: [
        scheme.primary,
        scheme.secondary,
        scheme.tertiary,
        base.success,
        base.warning,
      ],
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required ColorScheme colorScheme,
    required Color scaffoldBackground,
    required AppSemanticColors semanticColors,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final textTheme = AppTypography.buildTextTheme(
      primaryColor: textPrimary,
      secondaryColor: textSecondary,
    );

    final borderSide = BorderSide(color: semanticColors.borderSubtle, width: 1);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackground,
      textTheme: textTheme,
      extensions: [semanticColors],
      dividerTheme: DividerThemeData(
        color: semanticColors.borderSubtle,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
          side: borderSide,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: semanticColors.shellBackdrop,
        foregroundColor: textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: semanticColors.surfaceSubtle,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppTokens.space16,
          vertical: AppTokens.space12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: borderSide,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: borderSide,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: BorderSide(color: colorScheme.error, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.space20,
            vertical: AppTokens.space12,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.space16,
            vertical: AppTokens.space12,
          ),
          side: borderSide,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusPill),
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: semanticColors.surfaceSubtle,
        selectedColor: semanticColors.activeNavPill,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        ),
        labelStyle: textTheme.labelMedium,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusXl),
          side: borderSide,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: semanticColors.shellBackdrop,
        indicatorColor: semanticColors.activeNavPill,
        elevation: 0,
      ),
    );
  }
}
