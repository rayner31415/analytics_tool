import 'package:flutter/foundation.dart';

/// Represents the currently authenticated operator/user.
@immutable
class AuthUser {
  const AuthUser({
    required this.id,
    required this.name,
    required this.email,
    required this.roleLabel,
    required this.initials,
  });

  final String id;
  final String name;
  final String email;
  final String roleLabel;
  final String initials;
}

/// Immutable snapshot of the current authentication session.
@immutable
class AuthSession {
  const AuthSession._({
    this.user,
    this.token,
  });

  const AuthSession.unauthenticated() : this._();

  const AuthSession.authenticated({
    required AuthUser user,
    required String token,
  }) : this._(user: user, token: token);

  final AuthUser? user;
  final String? token;

  bool get isAuthenticated => user != null && token != null;
}

