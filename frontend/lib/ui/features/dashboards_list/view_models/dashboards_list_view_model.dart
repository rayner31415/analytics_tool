import 'package:flutter/foundation.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/messaging/app_messaging.dart';

/// ViewModel for [DashboardsListView] with backend pagination, infinite scroll,
/// search, category filtering, and Card/List view mode toggle.
class DashboardsListViewModel extends ChangeNotifier {
  DashboardsListViewModel({required CoreDjangoClient authClient})
      : _authClient = authClient {
    _authClient.dashboardsRevision.addListener(_onDashboardsMutated);
  }

  final CoreDjangoClient _authClient;

  void _onDashboardsMutated() {
    if (!_isLoading) {
      refresh();
    }
  }

  final List<Map<String, Object?>> _items = [];
  List<Map<String, Object?>> get items => List.unmodifiable(_items);

  int _currentPage = 1;
  bool _hasNext = false;
  bool get hasNext => _hasNext;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isLoadingMore = false;
  bool get isLoadingMore => _isLoadingMore;

  bool _isGridView = true;
  bool get isGridView => _isGridView;

  String _search = '';
  String get search => _search;

  String _category = 'todos';
  String get category => _category;

  bool _onlyFavorites = false;
  bool get onlyFavorites => _onlyFavorites;

  String? _error;
  String? get error => _error;

  void toggleViewMode() {
    _isGridView = !_isGridView;
    notifyListeners();
  }

  void setSearch(String value) {
    _search = value;
    refresh();
  }

  void setCategory(String value) {
    if (_category == value) return;
    _category = value;
    refresh();
  }

  void toggleOnlyFavorites() {
    _onlyFavorites = !_onlyFavorites;
    refresh();
  }

  Future<void> toggleFavorite(int id) async {
    final idx = _items.indexWhere((e) => e['id'] == id);
    if (idx < 0) return;
    final previous = _items[idx]['is_favorite'] == true;
    final updated = Map<String, Object?>.from(_items[idx])
      ..['is_favorite'] = !previous;
    _items[idx] = updated;
    if (_onlyFavorites && !(!previous)) {
      _items.removeAt(idx);
    }
    notifyListeners();

    try {
      final serverFav = await _authClient.toggleDashboardFavorite(id);
      final currentIdx = _items.indexWhere((e) => e['id'] == id);
      if (currentIdx >= 0) {
        _items[currentIdx] = Map<String, Object?>.from(_items[currentIdx])
          ..['is_favorite'] = serverFav;
        if (_onlyFavorites && !serverFav) {
          _items.removeAt(currentIdx);
        }
      }
      _items.sort((a, b) {
        final fa = a['is_favorite'] == true ? 1 : 0;
        final fb = b['is_favorite'] == true ? 1 : 0;
        return fb.compareTo(fa);
      });
      notifyListeners();
    } catch (e) {
      // Rollback on error
      final rollbackIdx = _items.indexWhere((e) => e['id'] == id);
      if (rollbackIdx >= 0) {
        _items[rollbackIdx] = Map<String, Object?>.from(_items[rollbackIdx])
          ..['is_favorite'] = previous;
      }
      _error = 'Erro ao atualizar favorito: ${AppMessaging.extractMessage(e)}';
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    if (!_authClient.isAuthenticated) return;
    _currentPage = 1;
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final resp = await _authClient.getDashboards(
        page: 1,
        search: _search,
        category: _category,
        onlyFavorites: _onlyFavorites,
      );
      _items
        ..clear()
        ..addAll(resp.items);
      _hasNext = resp.hasNext;
    } catch (e) {
      _error = 'Erro ao carregar dashboards: ${AppMessaging.extractMessage(e)}';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadMore() async {
    if (!_hasNext || _isLoadingMore || _isLoading) return;
    _isLoadingMore = true;
    notifyListeners();

    try {
      final nextPage = _currentPage + 1;
      final resp = await _authClient.getDashboards(
        page: nextPage,
        search: _search,
        category: _category,
        onlyFavorites: _onlyFavorites,
      );
      _currentPage = nextPage;
      _items.addAll(resp.items);
      _hasNext = resp.hasNext;
    } catch (e) {
      _error = 'Erro ao carregar mais dashboards: ${AppMessaging.extractMessage(e)}';
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  Future<void> deleteDashboard(int id) async {
    try {
      await _authClient.deleteDashboard(id);
      _items.removeWhere((e) => e['id'] == id);
      notifyListeners();
    } catch (e) {
      _error = 'Erro ao excluir dashboard: ${AppMessaging.extractMessage(e)}';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _authClient.dashboardsRevision.removeListener(_onDashboardsMutated);
    super.dispose();
  }
}

