import 'package:flutter/foundation.dart';

import '../../../../data/repositories/accounts_repository.dart';
import '../../../../data/repositories/dashboard_repository.dart';
import '../../../../domain/models/dashboard_metrics.dart';

/// MVVM ViewModel for the analytical overview dashboard.
class DashboardViewModel extends ChangeNotifier {
  DashboardViewModel({
    required DashboardRepository dashboardRepository,
    required AccountsRepository accountsRepository,
  })  : _dashboardRepository = dashboardRepository,
        _accountsRepository = accountsRepository {
    _lastAccountId = _accountsRepository.activeAccount?.id;
    _accountsRepository.addListener(_onAccountChanged);
  }

  final DashboardRepository _dashboardRepository;
  final AccountsRepository _accountsRepository;

  String? _lastAccountId;

  DateRangePreset _selectedRange = DateRangePreset.last30Days;
  DateRangePreset get selectedRange => _selectedRange;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  DashboardOverview? _overview;
  DashboardOverview? get overview => _overview;

  void _onAccountChanged() {
    final currentAccountId = _accountsRepository.activeAccount?.id;
    if (currentAccountId != null && currentAccountId != _lastAccountId) {
      _lastAccountId = currentAccountId;
      load();
    }
  }

  Future<void> load({bool forceRefresh = false}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _accountsRepository.getAccounts();
      final active = _accountsRepository.activeAccount;
      final accountId = active?.id ?? 'acc_01';
      final accountName = active?.name ?? 'Conta Principal';
      _lastAccountId = accountId;

      _overview = await _dashboardRepository.getOverview(
        accountId: accountId,
        accountName: accountName,
        range: _selectedRange,
        forceRefresh: forceRefresh,
      );
    } catch (_) {
      _errorMessage = 'Erro ao carregar os indicadores analíticos.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> setDateRange(DateRangePreset range) async {
    if (_selectedRange == range) return;
    _selectedRange = range;
    await load();
  }

  @override
  void dispose() {
    _accountsRepository.removeListener(_onAccountChanged);
    super.dispose();
  }
}
