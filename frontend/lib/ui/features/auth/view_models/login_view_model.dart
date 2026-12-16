import 'package:flutter/foundation.dart';

import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/services/auth_service.dart';

/// MVVM ViewModel managing the Login screen state, validation, and commands.
class LoginViewModel extends ChangeNotifier {
  LoginViewModel({required AuthRepository authRepository})
      : _authRepository = authRepository;

  final AuthRepository _authRepository;

  String _email = '';
  String get email => _email;

  String _password = '';
  String get password => _password;

  bool _obscurePassword = true;
  bool get obscurePassword => _obscurePassword;

  bool _rememberMe = true;
  bool get rememberMe => _rememberMe;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  String? _emailError;
  String? get emailError => _emailError;

  String? _passwordError;
  String? get passwordError => _passwordError;

  bool get canSubmit =>
      !_isLoading && _email.trim().isNotEmpty && _password.isNotEmpty;

  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  void onEmailChanged(String value) {
    _email = value;
    if (_emailError != null) {
      _emailError = null;
    }
    if (_errorMessage != null) {
      _errorMessage = null;
    }
    notifyListeners();
  }

  void onPasswordChanged(String value) {
    _password = value;
    if (_passwordError != null) {
      _passwordError = null;
    }
    if (_errorMessage != null) {
      _errorMessage = null;
    }
    notifyListeners();
  }

  void togglePasswordVisibility() {
    _obscurePassword = !_obscurePassword;
    notifyListeners();
  }

  void toggleRememberMe(bool? value) {
    _rememberMe = value ?? false;
    notifyListeners();
  }

  /// Populates demo credentials so developers can explore the template quickly.
  void fillDemoCredentials() {
    _email = FakeAuthService.demoEmail;
    _password = FakeAuthService.demoPassword;
    _emailError = null;
    _passwordError = null;
    _errorMessage = null;
    notifyListeners();
  }

  bool _validate() {
    String? nextEmailError;
    String? nextPasswordError;

    final trimmedEmail = _email.trim();
    if (trimmedEmail.isEmpty) {
      nextEmailError = 'Informe seu e-mail corporativo.';
    } else if (!_emailRegex.hasMatch(trimmedEmail)) {
      nextEmailError = 'Informe um endereço de e-mail válido.';
    }

    if (_password.isEmpty) {
      nextPasswordError = 'Informe sua senha.';
    } else if (_password.length < 6) {
      nextPasswordError = 'A senha deve ter ao menos 6 caracteres.';
    }

    _emailError = nextEmailError;
    _passwordError = nextPasswordError;
    notifyListeners();

    return nextEmailError == null && nextPasswordError == null;
  }

  Future<bool> submit() async {
    if (_isLoading) return false;
    if (!_validate()) return false;

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authRepository.signIn(
        email: _email.trim(),
        password: _password,
      );
      return true;
    } on AuthException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Não foi possível concluir o login. Tente novamente.';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
