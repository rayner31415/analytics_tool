import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import '../ui/core/l10n/app_localizations.dart';
import '../ui/core/theme/app_theme.dart';
import 'app_dependencies.dart';
import 'router/app_router.dart';

/// Root application widget wiring theme system and declarative routing.
class AnalyticsApp extends StatefulWidget {
  const AnalyticsApp({
    super.key,
    required this.dependencies,
  });

  final AppDependencies dependencies;

  @override
  State<AnalyticsApp> createState() => _AnalyticsAppState();
}

class _AnalyticsAppState extends State<AnalyticsApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createAppRouter(widget.dependencies);
    widget.dependencies.themeController.loadAvailableBackgrounds();
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.dependencies.themeController,
        widget.dependencies.localeController,
      ]),
      builder: (context, _) {
        final themeController = widget.dependencies.themeController;
        final localeController = widget.dependencies.localeController;
        return MaterialApp.router(
          title: 'Pulse Analytics',
          debugShowCheckedModeBanner: false,
          locale: localeController.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.light(colorScheme: themeController.lightColorScheme),
          darkTheme: AppTheme.dark(colorScheme: themeController.darkColorScheme),
          themeMode: themeController.themeMode,
          routerConfig: _router,
        );
      },
    );
  }
}

