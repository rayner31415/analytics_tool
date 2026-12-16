import 'package:flutter/foundation.dart';

import '../../domain/models/organization_account.dart';
import '../services/accounts_service.dart';

/// Manages organization accounts and tracks the currently active workspace.
class AccountsRepository extends ChangeNotifier {
  AccountsRepository({required AccountsService accountsService})
      : _accountsService = accountsService;

  final AccountsService _accountsService;

  List<OrganizationAccount> _accounts = const [];
  List<OrganizationAccount> get accounts => _accounts;

  String? _activeAccountId;
  OrganizationAccount? get activeAccount {
    if (_accounts.isEmpty) return null;
    if (_activeAccountId == null) return _accounts.first;
    for (final account in _accounts) {
      if (account.id == _activeAccountId) return account;
    }
    return _accounts.first;
  }

  Future<List<OrganizationAccount>> getAccounts({bool forceRefresh = false}) async {
    if (_accounts.isNotEmpty && !forceRefresh) {
      return _accounts;
    }
    _accounts = await _accountsService.fetchAccounts();
    if (_activeAccountId == null && _accounts.isNotEmpty) {
      _activeAccountId = _accounts.first.id;
    }
    notifyListeners();
    return _accounts;
  }

  OrganizationAccount? findById(String id) {
    for (final account in _accounts) {
      if (account.id == id) return account;
    }
    return null;
  }

  void selectActiveAccount(String accountId) {
    if (_activeAccountId == accountId) return;
    _activeAccountId = accountId;
    notifyListeners();
  }

  Future<OrganizationAccount> createAccount({
    required String name,
    required String ownerEmail,
    required AccountPlan plan,
    required String region,
  }) async {
    final created = await _accountsService.createAccount(
      name: name,
      ownerEmail: ownerEmail,
      plan: plan,
      region: region,
    );
    _accounts = [created, ..._accounts];
    notifyListeners();
    return created;
  }

  Future<OrganizationAccount> updateStatus({
    required String accountId,
    required AccountStatus status,
  }) async {
    final updated = await _accountsService.updateAccountStatus(
      accountId: accountId,
      status: status,
    );
    _accounts = [
      for (final item in _accounts) item.id == accountId ? updated : item,
    ];
    notifyListeners();
    return updated;
  }
}

