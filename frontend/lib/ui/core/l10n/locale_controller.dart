import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'app_localizations.dart';

/// Manages the active application [Locale] (`pt`, `en`, `es`) with
/// `localStorage` persistence so the user's choice survives reloads.
class LocaleController extends ChangeNotifier {
  static const String _storageKey = 'app_locale';
  static const List<Locale> supportedLocales = [
    Locale('pt'),
    Locale('en'),
    Locale('es'),
  ];

  LocaleController() : _locale = _loadInitialLocale() {
    AppLocalizations.current = AppLocalizations(_locale);
  }

  Locale _locale;

  Locale get locale => _locale;
  String get languageCode => _locale.languageCode;

  static Locale _loadInitialLocale() {
    try {
      final saved = web.window.localStorage.getItem(_storageKey);
      if (saved == 'en' || saved == 'es' || saved == 'pt') {
        return Locale(saved!);
      }
    } catch (_) {}
    return const Locale('pt');
  }

  void setLocale(Locale locale) {
    final code = locale.languageCode;
    if (code != 'pt' && code != 'en' && code != 'es') return;
    if (_locale.languageCode == code) return;
    _locale = Locale(code);
    AppLocalizations.current = AppLocalizations(_locale);
    try {
      web.window.localStorage.setItem(_storageKey, code);
    } catch (_) {}
    notifyListeners();
  }

  void setLanguageCode(String code) => setLocale(Locale(code));
}

