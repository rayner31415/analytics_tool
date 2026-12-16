import 'package:flutter/foundation.dart';

import '../../../../data/repositories/accounts_repository.dart';
import '../../../../data/repositories/users_repository.dart';
import '../../../../domain/models/managed_user.dart';

/// MVVM ViewModel for user directory, filtering, invitations, and permissions.
class UsersViewModel extends ChangeNotifier {
  UsersViewModel({
    required UsersRepository usersRepository,
    required AccountsRepository accountsRepository,
  })  : _usersRepository = usersRepository,
        _accountsRepository = accountsRepository;

  final UsersRepository _usersRepository;
  final AccountsRepository _accountsRepository;

  List<ManagedUser> _allUsers = const [];

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  UserRole? _roleFilter;
  UserRole? get roleFilter => _roleFilter;

  UserStatus? _statusFilter;
  UserStatus? get statusFilter => _statusFilter;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isMutating = false;
  bool get isMutating => _isMutating;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  List<ManagedUser> get filteredUsers {
    final query = _searchQuery.trim().toLowerCase();
    return _allUsers.where((user) {
      if (_roleFilter != null && user.role != _roleFilter) return false;
      if (_statusFilter != null && user.status != _statusFilter) return false;
      if (query.isNotEmpty) {
        final matchesName = user.name.toLowerCase().contains(query);
        final matchesEmail = user.email.toLowerCase().contains(query);
        final matchesAccount = user.accountName.toLowerCase().contains(query);
        if (!matchesName && !matchesEmail && !matchesAccount) return false;
      }
      return true;
    }).toList(growable: false);
  }

  int get totalCount => _allUsers.length;
  int get activeCount =>
      _allUsers.where((u) => u.status == UserStatus.active).length;
  int get invitedCount =>
      _allUsers.where((u) => u.status == UserStatus.invited).length;
  int get suspendedCount =>
      _allUsers.where((u) => u.status == UserStatus.suspended).length;

  ManagedUser? findById(String id) {
    for (final user in _allUsers) {
      if (user.id == id) return user;
    }
    return _usersRepository.findById(id);
  }

  Future<void> load({bool forceRefresh = false}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _accountsRepository.getAccounts();
      _allUsers = await _usersRepository.getUsers(forceRefresh: forceRefresh);
    } catch (_) {
      _errorMessage = 'Não foi possível carregar os usuários.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setRoleFilter(UserRole? role) {
    _roleFilter = role;
    notifyListeners();
  }

  void setStatusFilter(UserStatus? status) {
    _statusFilter = status;
    notifyListeners();
  }

  void clearFilters() {
    _searchQuery = '';
    _roleFilter = null;
    _statusFilter = null;
    notifyListeners();
  }

  Future<bool> inviteUser({
    required String name,
    required String email,
    required UserRole role,
  }) async {
    _isMutating = true;
    notifyListeners();

    try {
      final activeAccount = _accountsRepository.activeAccount;
      final created = await _usersRepository.inviteUser(
        name: name,
        email: email,
        role: role,
        accountId: activeAccount?.id ?? 'acc_01',
        accountName: activeAccount?.name ?? 'Conta Principal',
      );
      _allUsers = [created, ..._allUsers];
      return true;
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  Future<void> updateUserRole(String userId, UserRole role) async {
    _isMutating = true;
    notifyListeners();
    try {
      final updated = await _usersRepository.updateUser(
        userId: userId,
        role: role,
      );
      _replaceUser(updated);
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  Future<void> toggleUserStatus(ManagedUser user) async {
    final nextStatus = user.status == UserStatus.suspended
        ? UserStatus.active
        : UserStatus.suspended;
    _isMutating = true;
    notifyListeners();
    try {
      final updated = await _usersRepository.updateUser(
        userId: user.id,
        status: nextStatus,
      );
      _replaceUser(updated);
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  void _replaceUser(ManagedUser updated) {
    _allUsers = [
      for (final item in _allUsers) item.id == updated.id ? updated : item,
    ];
  }
}
