import 'package:flutter/foundation.dart';

import '../../domain/models/auth_session.dart';
import '../services/auth_service.dart';

/// Single source of truth for authentication state across the app and router.
class AuthRepository extends ChangeNotifier {
  AuthRepository({
    required AuthService authService,
    AuthSession initialSession = const AuthSession.unauthenticated(),
  })  : _authService = authService,
        _session = initialSession;

  final AuthService _authService;

  AuthSession _session;
  AuthSession get session => _session;

  bool get isAuthenticated => _session.isAuthenticated;
  AuthUser? get currentUser => _session.user;

  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async {
    final session = await _authService.signIn(
      email: email,
      password: password,
    );
    _session = session;
    notifyListeners();
    return session;
  }

  Future<void> signOut() async {
    await _authService.signOut();
    _session = const AuthSession.unauthenticated();
    notifyListeners();
  }
}

