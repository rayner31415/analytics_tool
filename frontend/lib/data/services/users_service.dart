import '../../domain/models/managed_user.dart';
import 'core_django_client.dart';

/// Contract for user directory and access-control API operations.
abstract class UsersService {
  Future<List<ManagedUser>> fetchUsers();

  Future<ManagedUser> inviteUser({
    required String name,
    required String email,
    required UserRole role,
    required String accountId,
    required String accountName,
  });

  Future<ManagedUser> updateUser({
    required String userId,
    UserRole? role,
    UserStatus? status,
  });
}

/// Users service backed by `core_django` `/api/users/`.
class DjangoUsersService implements UsersService {
  DjangoUsersService({required CoreDjangoClient client}) : _client = client;

  final CoreDjangoClient _client;

  @override
  Future<List<ManagedUser>> fetchUsers() async {
    if (!_client.isAuthenticated) return const [];
    final resp = await _client.getUsers();
    return resp.items.map(_mapToManagedUser).toList();
  }

  @override
  Future<ManagedUser> inviteUser({
    required String name,
    required String email,
    required UserRole role,
    required String accountId,
    required String accountName,
  }) async {
    final username = email.split('@').first;
    final agencyId = int.tryParse(accountId);
    final created = await _client.createUser({
      'username': username,
      'email': email,
      'first_name': name,
      'role': _toDjangoRole(role),
      'agency': ?agencyId,
    });
    return _mapToManagedUser(created);
  }

  @override
  Future<ManagedUser> updateUser({
    required String userId,
    UserRole? role,
    UserStatus? status,
  }) async {
    final id = int.tryParse(userId);
    if (id == null) {
      throw ArgumentError('ID de usuário inválido: $userId');
    }
    final payload = <String, Object?>{
      if (role != null) 'role': _toDjangoRole(role),
      if (status != null) 'is_active': status == UserStatus.active,
    };
    final updated = await _client.updateUser(id, payload);
    return _mapToManagedUser(updated);
  }

  ManagedUser _mapToManagedUser(Map<String, Object?> item) {
    final firstName = (item['first_name'] as String?) ?? '';
    final lastName = (item['last_name'] as String?) ?? '';
    final fullName = '$firstName $lastName'.trim();
    final username = (item['username'] as String?) ?? '';
    final active = item['is_active'] != false;

    final lastLogin = DateTime.tryParse('${item['last_login'] ?? ''}');
    final lastLoginLabel = lastLogin == null
        ? 'Nunca acessou'
        : '${lastLogin.day.toString().padLeft(2, '0')}/'
            '${lastLogin.month.toString().padLeft(2, '0')}/'
            '${lastLogin.year} '
            '${lastLogin.hour.toString().padLeft(2, '0')}:'
            '${lastLogin.minute.toString().padLeft(2, '0')}';

    return ManagedUser(
      id: '${item['id']}',
      name: fullName.isNotEmpty ? fullName : username,
      email: '${item['email'] ?? ''}',
      role: _fromDjangoRole('${item['role'] ?? 'analyst'}'),
      status: active ? UserStatus.active : UserStatus.suspended,
      accountId: '${item['agency'] ?? ''}',
      accountName: (item['agency_name'] as String?) ?? 'Global',
      lastActiveLabel: lastLoginLabel,
      createdAt: DateTime.tryParse('${item['date_joined'] ?? ''}') ??
          DateTime.now(),
      lastLogin: lastLogin,
    );
  }

  UserRole _fromDjangoRole(String role) {
    return switch (role) {
      'admin' => UserRole.admin,
      'manager_global' || 'manager_client' || 'analyst' || 'bi' || 'data_scientist' =>
        UserRole.analyst,
      _ => UserRole.viewer,
    };
  }

  String _toDjangoRole(UserRole role) {
    return switch (role) {
      UserRole.admin => 'admin',
      UserRole.analyst => 'analyst',
      UserRole.viewer => 'bi',
    };
  }
}

/// In-memory fake implementation for user management.
class FakeUsersService implements UsersService {
  FakeUsersService({this.networkDelay = const Duration(milliseconds: 200)});

  final Duration networkDelay;

  final List<ManagedUser> _users = [
    ManagedUser(
      id: 'usr_001',
      name: 'Marina Alencar',
      email: 'admin@pulseanalytics.io',
      role: UserRole.admin,
      status: UserStatus.active,
      accountId: 'acc_01',
      accountName: 'Varejo Brasil Digital',
      lastActiveLabel: 'Agora mesmo',
      createdAt: DateTime(2025, 3, 14),
    ),
    ManagedUser(
      id: 'usr_002',
      name: 'Rafael Costa',
      email: 'rafael.costa@finpulse.io',
      role: UserRole.admin,
      status: UserStatus.active,
      accountId: 'acc_02',
      accountName: 'FinPulse Pagamentos',
      lastActiveLabel: 'Há 18 min',
      createdAt: DateTime(2025, 8, 3),
    ),
    ManagedUser(
      id: 'usr_003',
      name: 'Beatriz Oliveira',
      email: 'beatriz.oliveira@varejobr.com.br',
      role: UserRole.analyst,
      status: UserStatus.active,
      accountId: 'acc_01',
      accountName: 'Varejo Brasil Digital',
      lastActiveLabel: 'Há 2 horas',
      createdAt: DateTime(2025, 5, 21),
    ),
    ManagedUser(
      id: 'usr_004',
      name: 'Lucas Ferreira',
      email: 'lucas.ferreira@varejobr.com.br',
      role: UserRole.viewer,
      status: UserStatus.active,
      accountId: 'acc_01',
      accountName: 'Varejo Brasil Digital',
      lastActiveLabel: 'Ontem',
      createdAt: DateTime(2025, 9, 10),
    ),
    ManagedUser(
      id: 'usr_005',
      name: 'Camila Nunes',
      email: 'camila.nunes@edutech.edu',
      role: UserRole.analyst,
      status: UserStatus.invited,
      accountId: 'acc_03',
      accountName: 'EduTech Academy',
      lastActiveLabel: 'Convite pendente',
      createdAt: DateTime(2026, 2, 1),
    ),
    ManagedUser(
      id: 'usr_006',
      name: 'Tiago Mendes',
      email: 'tiago.mendes@logitrack.com',
      role: UserRole.viewer,
      status: UserStatus.suspended,
      accountId: 'acc_04',
      accountName: 'LogiTrack Frota',
      lastActiveLabel: 'Há 14 dias',
      createdAt: DateTime(2025, 11, 5),
    ),
  ];

  @override
  Future<List<ManagedUser>> fetchUsers() async {
    if (networkDelay > Duration.zero) {
      await Future<void>.delayed(networkDelay);
    }
    return List<ManagedUser>.unmodifiable(_users);
  }

  @override
  Future<ManagedUser> inviteUser({
    required String name,
    required String email,
    required UserRole role,
    required String accountId,
    required String accountName,
  }) async {
    if (networkDelay > Duration.zero) {
      await Future<void>.delayed(networkDelay);
    }
    final created = ManagedUser(
      id: 'usr_${(_users.length + 1).toString().padLeft(3, '0')}',
      name: name.trim(),
      email: email.trim().toLowerCase(),
      role: role,
      status: UserStatus.invited,
      accountId: accountId,
      accountName: accountName,
      lastActiveLabel: 'Convite enviado',
      createdAt: DateTime.now(),
    );
    _users.insert(0, created);
    return created;
  }

  @override
  Future<ManagedUser> updateUser({
    required String userId,
    UserRole? role,
    UserStatus? status,
  }) async {
    if (networkDelay > Duration.zero) {
      await Future<void>.delayed(networkDelay);
    }
    final index = _users.indexWhere((u) => u.id == userId);
    if (index == -1) {
      throw StateError('Usuário não encontrado: $userId');
    }
    final updated = _users[index].copyWith(role: role, status: status);
    _users[index] = updated;
    return updated;
  }
}

