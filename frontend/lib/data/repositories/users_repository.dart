import '../../domain/models/managed_user.dart';
import '../services/users_service.dart';

/// Repository responsible for caching and mutating managed platform users.
class UsersRepository {
  UsersRepository({required UsersService usersService})
      : _usersService = usersService;

  final UsersService _usersService;

  List<ManagedUser> _cachedUsers = const [];

  Future<List<ManagedUser>> getUsers({bool forceRefresh = false}) async {
    if (_cachedUsers.isNotEmpty && !forceRefresh) {
      return _cachedUsers;
    }
    _cachedUsers = await _usersService.fetchUsers();
    return _cachedUsers;
  }

  ManagedUser? findById(String id) {
    for (final user in _cachedUsers) {
      if (user.id == id) return user;
    }
    return null;
  }

  Future<ManagedUser> inviteUser({
    required String name,
    required String email,
    required UserRole role,
    required String accountId,
    required String accountName,
  }) async {
    final created = await _usersService.inviteUser(
      name: name,
      email: email,
      role: role,
      accountId: accountId,
      accountName: accountName,
    );
    _cachedUsers = [created, ..._cachedUsers];
    return created;
  }

  Future<ManagedUser> updateUser({
    required String userId,
    UserRole? role,
    UserStatus? status,
  }) async {
    final updated = await _usersService.updateUser(
      userId: userId,
      role: role,
      status: status,
    );
    _cachedUsers = [
      for (final user in _cachedUsers) user.id == userId ? updated : user,
    ];
    return updated;
  }
}

