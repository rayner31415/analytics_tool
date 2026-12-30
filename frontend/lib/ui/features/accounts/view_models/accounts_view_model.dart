import 'package:flutter/foundation.dart';

import '../../../../data/repositories/accounts_repository.dart';
import '../../../../domain/models/organization_account.dart';
import '../../../core/messaging/app_messaging.dart';

/// MVVM ViewModel for multi-account / workspace management.
class AccountsViewModel extends ChangeNotifier {
  AccountsViewModel({required AccountsRepository accountsRepository})
      : _accountsRepository = accountsRepository {
    _accountsRepository.addListener(_onRepositoryChanged);
  }

  final AccountsRepository _accountsRepository;

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  AccountStatus? _statusFilter;
  AccountStatus? get statusFilter => _statusFilter;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isMutating = false;
  bool get isMutating => _isMutating;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  List<OrganizationAccount> get allAccounts => _accountsRepository.accounts;
  OrganizationAccount? get activeAccount => _accountsRepository.activeAccount;

  List<OrganizationAccount> get filteredAccounts {
    final query = _searchQuery.trim().toLowerCase();
    return allAccounts.where((account) {
      if (_statusFilter != null && account.status != _statusFilter) return false;
      if (query.isNotEmpty) {
        final matchesName = account.name.toLowerCase().contains(query);
        final matchesSlug = account.slug.toLowerCase().contains(query);
        final matchesOwner = account.ownerEmail.toLowerCase().contains(query);
        if (!matchesName && !matchesSlug && !matchesOwner) return false;
      }
      return true;
    }).toList(growable: false);
  }

  OrganizationAccount? findById(String id) => _accountsRepository.findById(id);

  void _onRepositoryChanged() {
    notifyListeners();
  }

  Future<void> load({bool forceRefresh = false}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _accountsRepository.getAccounts(forceRefresh: forceRefresh);
    } catch (_) {
      _errorMessage = 'Não foi possível carregar as contas.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setStatusFilter(AccountStatus? status) {
    _statusFilter = status;
    notifyListeners();
  }

  void selectActiveAccount(String accountId) {
    _accountsRepository.selectActiveAccount(accountId);
  }

  Future<void> createAccount({
    required String name,
    required String ownerEmail,
    required AccountPlan plan,
    required String region,
  }) async {
    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _accountsRepository.createAccount(
        name: name,
        ownerEmail: ownerEmail,
        plan: plan,
        region: region,
      );
    } catch (e) {
      _errorMessage = 'Não foi possível criar a conta: ${AppMessaging.extractMessage(e)}';
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  Future<void> toggleStatus(OrganizationAccount account) async {
    final nextStatus = account.status == AccountStatus.suspended
        ? AccountStatus.active
        : AccountStatus.suspended;
    _isMutating = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _accountsRepository.updateStatus(
        accountId: account.id,
        status: nextStatus,
      );
    } catch (e) {
      _errorMessage = 'Não foi possível atualizar o status: ${AppMessaging.extractMessage(e)}';
    } finally {
      _isMutating = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _accountsRepository.removeListener(_onRepositoryChanged);
    super.dispose();
  }
}
