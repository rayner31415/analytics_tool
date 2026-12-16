import 'package:flutter/foundation.dart';

enum UserRole {
  admin('Administrador'),
  analyst('Analista'),
  viewer('Visualizador');

  const UserRole(this.label);
  final String label;
}

enum UserStatus {
  active('Ativo'),
  invited('Convidado'),
  suspended('Suspenso');

  const UserStatus(this.label);
  final String label;
}

/// Domain model for a user managed within the analytics platform.
@immutable
class ManagedUser {
  const ManagedUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.status,
    required this.accountId,
    required this.accountName,
    required this.lastActiveLabel,
    required this.createdAt,
    this.lastLogin,
  });

  final String id;
  final String name;
  final String email;
  final UserRole role;
  final UserStatus status;
  final String accountId;
  final String accountName;
  final String lastActiveLabel;
  final DateTime createdAt;
  final DateTime? lastLogin;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  ManagedUser copyWith({
    String? id,
    String? name,
    String? email,
    UserRole? role,
    UserStatus? status,
    String? accountId,
    String? accountName,
    String? lastActiveLabel,
    DateTime? createdAt,
  }) {
    return ManagedUser(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      role: role ?? this.role,
      status: status ?? this.status,
      accountId: accountId ?? this.accountId,
      accountName: accountName ?? this.accountName,
      lastActiveLabel: lastActiveLabel ?? this.lastActiveLabel,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

