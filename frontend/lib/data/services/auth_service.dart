import 'package:dio/dio.dart';

import '../../domain/models/auth_session.dart';
import 'core_django_client.dart';

/// Exception thrown when authentication fails.
class AuthException implements Exception {
  const AuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Contract for authentication API operations.
abstract class AuthService {
  Future<AuthSession> signIn({
    required String email,
    required String password,
  });

  Future<void> signOut();
}

/// Authentication service backed by `core_django` REST + JWT (`/api/auth/token/`).
class DjangoAuthService implements AuthService {
  DjangoAuthService({required CoreDjangoClient client}) : _client = client;

  final CoreDjangoClient _client;

  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final data = await _client.login(
        email: email.trim(),
        password: password,
      );
      final user = (data['user'] as Map?)?.cast<String, Object?>() ?? const {};
      final username = (user['username'] as String?) ?? email.trim();
      final firstName = (user['first_name'] as String?) ?? '';
      final lastName = (user['last_name'] as String?) ?? '';
      final fullName = '$firstName $lastName'.trim();
      final displayName = fullName.isNotEmpty ? fullName : username;
      final role = (user['role'] as String?) ?? 'analyst';
      final userEmail = (user['email'] as String?) ?? email.trim();
      final initials = displayName
          .split(RegExp(r'\s+'))
          .where((p) => p.isNotEmpty)
          .take(2)
          .map((p) => p[0].toUpperCase())
          .join();

      return AuthSession.authenticated(
        user: AuthUser(
          id: '${user['id'] ?? username}',
          name: displayName,
          email: userEmail,
          roleLabel: role,
          initials: initials.isEmpty ? 'US' : initials,
        ),
        token: (data['access'] as String?) ?? '',
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw const AuthException('Usuário ou senha inválidos.');
      }
      throw AuthException(
        'Não foi possível conectar ao backend Django (${e.message ?? 'erro de rede'}).',
      );
    }
  }

  @override
  Future<void> signOut() async {
    _client.logout();
  }
}

/// Fake authentication service for template development and testing.
class FakeAuthService implements AuthService {
  FakeAuthService({this.networkDelay = const Duration(milliseconds: 280)});

  final Duration networkDelay;

  static const String demoEmail = 'admin@analytics.local';
  static const String demoPassword = 'demo1234';

  @override
  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async {
    if (networkDelay > Duration.zero) {
      await Future<void>.delayed(networkDelay);
    }

    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail == 'blocked@pulseanalytics.io') {
      throw const AuthException(
        'Esta conta está suspensa. Entre em contato com o suporte.',
      );
    }

    if (password.trim().length < 6) {
      throw const AuthException('Credenciais inválidas. Verifique seus dados.');
    }

    // Accepts demo credentials or any valid email with password >= 6 chars
    // so developers testing the template can sign in smoothly.
    final isDemo = normalizedEmail == demoEmail;
    final displayName = isDemo ? 'Marina Alencar' : _nameFromEmail(normalizedEmail);
    final initials = _initialsFromName(displayName);

    return AuthSession.authenticated(
      user: AuthUser(
        id: isDemo ? 'usr_001' : 'usr_custom',
        name: displayName,
        email: normalizedEmail,
        roleLabel: isDemo ? 'Head de Analytics' : 'Administrador',
        initials: initials,
      ),
      token: 'demo_jwt_${normalizedEmail.hashCode}',
    );
  }

  @override
  Future<void> signOut() async {
    if (networkDelay > Duration.zero) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  String _nameFromEmail(String email) {
    final local = email.split('@').first;
    final parts = local
        .split(RegExp(r'[._-]'))
        .where((p) => p.isNotEmpty)
        .map((p) => '${p[0].toUpperCase()}${p.substring(1)}');
    return parts.isEmpty ? 'Usuário' : parts.join(' ');
  }

  String _initialsFromName(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}

