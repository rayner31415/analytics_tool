import 'package:flutter/material.dart';

import '../../../../data/repositories/accounts_repository.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../domain/models/auth_session.dart';
import '../../../../domain/models/organization_account.dart';
import '../../../core/l10n/locale_controller.dart';
import '../../../core/theme/theme_controller.dart';

/// MVVM ViewModel for theme/language preferences, active session, and account info.
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel({
    required ThemeController themeController,
    required LocaleController localeController,
    required AuthRepository authRepository,
    required AccountsRepository accountsRepository,
  })  : _themeController = themeController,
        _localeController = localeController,
        _authRepository = authRepository,
        _accountsRepository = accountsRepository {
    _themeController.addListener(notifyListeners);
    _localeController.addListener(notifyListeners);
    _authRepository.addListener(notifyListeners);
    _accountsRepository.addListener(notifyListeners);
  }

  final ThemeController _themeController;
  final LocaleController _localeController;
  final AuthRepository _authRepository;
  final AccountsRepository _accountsRepository;

  ThemeMode get themeMode => _themeController.themeMode;
  Locale get locale => _localeController.locale;
  String get languageCode => _localeController.languageCode;
  AuthUser? get currentUser => _authRepository.currentUser;
  OrganizationAccount? get activeAccount => _accountsRepository.activeAccount;

  void setThemeMode(ThemeMode mode) {
    _themeController.setThemeMode(mode);
  }

  void setLanguageCode(String code) {
    _localeController.setLanguageCode(code);
  }

  Future<void> signOut() => _authRepository.signOut();

  @override
  void dispose() {
    _themeController.removeListener(notifyListeners);
    _localeController.removeListener(notifyListeners);
    _authRepository.removeListener(notifyListeners);
    _accountsRepository.removeListener(notifyListeners);
    super.dispose();
  }
}
