import '../../domain/models/dashboard_metrics.dart';
import '../services/dashboard_service.dart';

/// Caches and serves [DashboardOverview] snapshots per account and date range.
class DashboardRepository {
  DashboardRepository({required DashboardService dashboardService})
      : _dashboardService = dashboardService;

  final DashboardService _dashboardService;
  final Map<String, DashboardOverview> _cache = {};

  Future<DashboardOverview> getOverview({
    required String accountId,
    required String accountName,
    required DateRangePreset range,
    bool forceRefresh = false,
  }) async {
    final cacheKey = '$accountId:${range.name}';
    if (!forceRefresh && _cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    final overview = await _dashboardService.fetchOverview(
      accountId: accountId,
      accountName: accountName,
      range: range,
    );
    _cache[cacheKey] = overview;
    return overview;
  }
}

