import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Paginated response returned by DRF `PageNumberPagination`.
class PaginatedResponse {
  const PaginatedResponse({
    required this.items,
    required this.count,
    required this.hasNext,
    required this.hasPrevious,
  });

  final List<Map<String, Object?>> items;
  final int count;
  final bool hasNext;
  final bool hasPrevious;

  factory PaginatedResponse.fromResponse(Object? data) {
    if (data is Map) {
      final results = (data['results'] as List<dynamic>? ?? const [])
          .map((e) => (e as Map).cast<String, Object?>())
          .toList();
      return PaginatedResponse(
        items: results,
        count: (data['count'] as int?) ?? results.length,
        hasNext: data['next'] != null,
        hasPrevious: data['previous'] != null,
      );
    }
    if (data is List) {
      final items = data.map((e) => (e as Map).cast<String, Object?>()).toList();
      return PaginatedResponse(
        items: items,
        count: items.length,
        hasNext: false,
        hasPrevious: false,
      );
    }
    return const PaginatedResponse(
      items: [],
      count: 0,
      hasNext: false,
      hasPrevious: false,
    );
  }
}

/// HTTP client for the `core_django` REST + JWT backend.
class CoreDjangoClient {
  CoreDjangoClient({
    String baseUrl = const String.fromEnvironment(
      'CORE_DJANGO_URL',
      defaultValue: 'http://localhost:8000/api',
    ),
  }) : _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl.replaceAll(RegExp(r'/+$'), ''),
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 10),
            headers: {'Content-Type': 'application/json'},
          ),
        ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final token = _accessToken;
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
        onError: (error, handler) async {
          final status = error.response?.statusCode;
          final alreadyRetried = error.requestOptions.extra['_retried'] == true;
          final isAuthEndpoint =
              error.requestOptions.path.contains('/auth/token');
          if (status == 401 &&
              !alreadyRetried &&
              !isAuthEndpoint &&
              _refreshToken != null &&
              _refreshToken!.isNotEmpty) {
            final ok = await refreshAccessToken();
            if (ok && _accessToken != null && _accessToken!.isNotEmpty) {
              error.requestOptions.extra['_retried'] = true;
              error.requestOptions.headers['Authorization'] =
                  'Bearer $_accessToken';
              try {
                final retryResponse =
                    await _dio.fetch<dynamic>(error.requestOptions);
                handler.resolve(retryResponse);
                return;
              } catch (_) {}
            }
          }
          handler.next(error);
        },
      ),
    );
  }

  final Dio _dio;
  String? _accessToken;
  String? _refreshToken;
  Map<String, Object?>? _currentUser;

  /// Reactive revision counters bumped on mutations so persistent tabs inside
  /// `StatefulShellRoute.indexedStack` refresh automatically without F5.
  final ValueNotifier<int> dashboardsRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> reportsRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> repositoryRevision = ValueNotifier<int>(0);
  Future<bool>? _refreshFuture;

  Future<bool> refreshAccessToken() {
    final existing = _refreshFuture;
    if (existing != null) return existing;
    final future = _doRefreshAccessToken();
    _refreshFuture = future;
    future.whenComplete(() {
      if (identical(_refreshFuture, future)) {
        _refreshFuture = null;
      }
    });
    return future;
  }

  Future<bool> _doRefreshAccessToken() async {
    final refresh = _refreshToken;
    if (refresh == null || refresh.isEmpty) return false;
    try {
      final refreshDio = Dio(
        BaseOptions(
          baseUrl: _dio.options.baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
          headers: {'Content-Type': 'application/json'},
        ),
      );
      final resp = await refreshDio.post<Map<String, dynamic>>(
        '/auth/token/refresh/',
        data: {'refresh': refresh},
      );
      final data = resp.data;
      final newAccess = data?['access'] as String?;
      final newRefresh = data?['refresh'] as String?;
      if (newAccess != null && newAccess.isNotEmpty) {
        _accessToken = newAccess;
        if (newRefresh != null && newRefresh.isNotEmpty) {
          _refreshToken = newRefresh;
        }
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  bool get isAuthenticated => _accessToken != null && _accessToken!.isNotEmpty;
  String? get accessToken => _accessToken;
  Map<String, Object?>? get currentUser => _currentUser;
  String get currentRole => (_currentUser?['role'] as String?) ?? '';
  bool get isAdmin => currentRole == 'admin';
  int? get currentAgencyId => _currentUser?['agency'] as int?;

  Future<Map<String, Object?>> login({
    required String email,
    required String password,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/token/',
      data: {'email': email, 'password': password},
    );
    final data = (response.data ?? const {}).cast<String, Object?>();
    _accessToken = data['access'] as String?;
    _refreshToken = data['refresh'] as String?;
    _currentUser = (data['user'] as Map?)?.cast<String, Object?>();
    return data;
  }

  Future<void> refreshToken() async {
    if (_refreshToken == null) return;
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/token/refresh/',
      data: {'refresh': _refreshToken},
    );
    _accessToken = response.data?['access'] as String?;
  }

  void logout() {
    _accessToken = null;
    _refreshToken = null;
    _currentUser = null;
  }

  Future<PaginatedResponse> getCountries({int page = 1, String search = ''}) async {
    final response = await _dio.get<Object?>(
      '/countries/',
      queryParameters: {
        'page': page,
        if (search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return PaginatedResponse.fromResponse(response.data);
  }

  Future<Map<String, Object?>> createCountry({
    required String name,
    required String code,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/countries/',
      data: {'name': name, 'code': code},
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateCountry(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/countries/$id/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<PaginatedResponse> getAgencies({int page = 1, String search = ''}) async {
    final response = await _dio.get<Object?>(
      '/agencies/',
      queryParameters: {
        'page': page,
        if (search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return PaginatedResponse.fromResponse(response.data);
  }

  Future<Map<String, Object?>> createAgency({
    required String name,
    required String code,
    required int countryId,
    List<int>? clientIds,
    List<String>? allowedTables,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/agencies/',
      data: {
        'name': name,
        'code': code,
        'country': countryId,
        'clients': ?clientIds,
        'allowed_tables': ?allowedTables,
      },
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateAgency(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/agencies/$id/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> assignAgencyClients(
    int agencyId,
    List<int> clientIds,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/agencies/$agencyId/assign_clients/',
      data: {'client_ids': clientIds},
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> assignAgencyUsers(
    int agencyId,
    List<int> userIds,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/agencies/$agencyId/assign_users/',
      data: {'user_ids': userIds},
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<PaginatedResponse> getClients({int page = 1, String search = ''}) async {
    final response = await _dio.get<Object?>(
      '/clients/',
      queryParameters: {
        'page': page,
        if (search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return PaginatedResponse.fromResponse(response.data);
  }

  Future<Map<String, Object?>> createClient({
    required String name,
    required String code,
    int? agencyId,
    List<int>? agencyIds,
    List<String>? allowedTables,
  }) async {
    final ids = agencyIds ?? (agencyId != null ? [agencyId] : const <int>[]);
    final response = await _dio.post<Map<String, dynamic>>(
      '/clients/',
      data: {
        'name': name,
        'code': code,
        if (ids.isNotEmpty) 'agency': ids.first,
        'agencies': ids,
        'allowed_tables': ?allowedTables,
      },
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateClient(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/clients/$id/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<PaginatedResponse> getUsers({int page = 1, String search = ''}) async {
    final response = await _dio.get<Object?>(
      '/users/',
      queryParameters: {
        'page': page,
        if (search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return PaginatedResponse.fromResponse(response.data);
  }

  Future<Map<String, Object?>> createUser(Map<String, Object?> payload) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/users/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateUser(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/users/$id/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> getUserAccess(int userId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/users/$userId/access/',
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateUserAccess(
    int userId, {
    int? agencyId,
    bool includeAgency = false,
    List<int>? reportIds,
    List<int>? dashboardIds,
    List<String>? allowedTables,
    bool canEdit = false,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/users/$userId/access/',
      data: {
        if (includeAgency) 'agency_id': agencyId,
        'report_ids': ?reportIds,
        'dashboard_ids': ?dashboardIds,
        'allowed_tables': ?allowedTables,
        'can_edit': canEdit,
      },
    );
    dashboardsRevision.value++;
    reportsRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<List<Map<String, Object?>>> getChatConversations() async {
    final response = await _dio.get<Object?>('/chat-conversations/');
    return PaginatedResponse.fromResponse(response.data).items;
  }

  Future<Map<String, Object?>> createChatConversation(String topic) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/chat-conversations/',
      data: {'topic': topic},
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> addChatMessage({
    required int conversationId,
    required String role,
    required String content,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/chat-conversations/$conversationId/add_message/',
      data: {'role': role, 'content': content},
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteChatConversation(int id) async {
    await _dio.delete<void>('/chat-conversations/$id/');
  }

  Future<List<Map<String, Object?>>> getSavedAnalyses({String? kind}) async {
    final response = await _dio.get<Object?>(
      '/saved-analyses/',
      queryParameters: {
        'kind': ?kind,
      },
    );
    return PaginatedResponse.fromResponse(response.data).items;
  }

  Future<Map<String, Object?>> createSavedAnalysis(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/saved-analyses/',
      data: payload,
    );
    repositoryRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteSavedAnalysis(int id) async {
    await _dio.delete<void>('/saved-analyses/$id/');
    repositoryRevision.value++;
  }

  Future<List<Map<String, Object?>>> getReports() async {
    final response = await _dio.get<Object?>('/reports/');
    return PaginatedResponse.fromResponse(response.data).items;
  }

  Future<Map<String, Object?>> createReport({
    required String title,
    required List<Map<String, Object?>> tabs,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/reports/',
      data: {'title': title, 'tabs': tabs},
    );
    reportsRevision.value++;
    repositoryRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateReport({
    required int id,
    required String title,
    required List<Map<String, Object?>> tabs,
  }) async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/reports/$id/',
      data: {'title': title, 'tabs': tabs},
    );
    reportsRevision.value++;
    repositoryRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteReport(int id) async {
    await _dio.delete<void>('/reports/$id/');
    reportsRevision.value++;
    repositoryRevision.value++;
  }

  Future<PaginatedResponse> getDashboards({
    int page = 1,
    String search = '',
    String? category,
    bool onlyFavorites = false,
  }) async {
    final response = await _dio.get<Object?>(
      '/dashboards/',
      queryParameters: {
        'page': page,
        if (search.trim().isNotEmpty) 'search': search.trim(),
        if (category != null && category != 'todos') 'category': category,
        if (onlyFavorites) 'favorites': 'true',
      },
    );
    return PaginatedResponse.fromResponse(response.data);
  }

  Future<bool> toggleDashboardFavorite(int id) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/dashboards/$id/toggle_favorite/',
    );
    return response.data?['is_favorite'] == true;
  }

  Future<Map<String, Object?>> getDashboard(int id) async {
    final response = await _dio.get<Map<String, dynamic>>('/dashboards/$id/');
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> createDashboard(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/dashboards/',
      data: payload,
    );
    dashboardsRevision.value++;
    repositoryRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateDashboard(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/dashboards/$id/',
      data: payload,
    );
    dashboardsRevision.value++;
    repositoryRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteDashboard(int id) async {
    await _dio.delete<void>('/dashboards/$id/');
    dashboardsRevision.value++;
    repositoryRevision.value++;
  }

  Future<Map<String, Object?>> shareDashboard({
    required int dashboardId,
    required int userId,
    bool canEdit = false,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/dashboards/$dashboardId/share/',
      data: {'user_id': userId, 'can_edit': canEdit},
    );
    dashboardsRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> unshareDashboard(int dashboardId, int userId) async {
    await _dio.delete<void>('/dashboards/$dashboardId/unshare/$userId/');
    dashboardsRevision.value++;
  }

  Future<PaginatedResponse> getAuditLogs({
    int page = 1,
    int pageSize = 25,
    String search = '',
    String? method,
    String? category,
  }) async {
    final response = await _dio.get<Object?>(
      '/audit/',
      queryParameters: {
        'page': page,
        'page_size': pageSize,
        if (search.trim().isNotEmpty) 'search': search.trim(),
        if (method != null && method != 'ALL') 'method': method,
        if (category != null && category.isNotEmpty && category != 'all')
          'category': category,
      },
    );
    return PaginatedResponse.fromResponse(response.data);
  }

  Future<Map<String, Object?>> getAuditSummary() async {
    final response = await _dio.get<Map<String, dynamic>>('/audit/summary/');
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> getAuditUserActivity(int userId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/audit/user_activity/',
      queryParameters: {'user_id': userId},
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> globalSearch(String query) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/search/',
      queryParameters: {'q': query},
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<List<Map<String, Object?>>> listInflationAnalyses() async {
    final response = await _dio.get<dynamic>('/inflation-analyses/');
    final data = response.data;
    final list = data is Map ? (data['results'] as List? ?? const []) : (data as List? ?? const []);
    return list.map((e) => (e as Map).cast<String, Object?>()).toList();
  }

  Future<Map<String, Object?>> createInflationAnalysis(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/inflation-analyses/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteInflationAnalysis(int id) async {
    await _dio.delete<void>('/inflation-analyses/$id/');
  }

  Future<List<Map<String, Object?>>> listStatisticalAnalyses() async {
    final response = await _dio.get<dynamic>('/statistical-analyses/');
    final data = response.data;
    final list = data is Map ? (data['results'] as List? ?? const []) : (data as List? ?? const []);
    return list.map((e) => (e as Map).cast<String, Object?>()).toList();
  }

  Future<Map<String, Object?>> createStatisticalAnalysis(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/statistical-analyses/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteStatisticalAnalysis(int id) async {
    await _dio.delete<void>('/statistical-analyses/$id/');
  }

  Future<List<Map<String, Object?>>> listStatisticalMethodologies({
    String? category,
  }) async {
    final response = await _dio.get<dynamic>(
      '/statistical-methodologies/',
      queryParameters: {
        if (category != null && category != 'all') 'category': category,
      },
    );
    final data = response.data;
    final list = data is Map
        ? (data['results'] as List? ?? const [])
        : (data as List? ?? const []);
    return list.map((e) => (e as Map).cast<String, Object?>()).toList();
  }

  Future<Map<String, Object?>> createStatisticalMethodology(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/statistical-methodologies/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateStatisticalMethodology(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/statistical-methodologies/$id/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteStatisticalMethodology(int id) async {
    await _dio.delete<void>('/statistical-methodologies/$id/');
  }

  Future<List<Map<String, Object?>>> listRepositoryNodes({
    int? parentId,
    bool rootOnly = false,
    bool flat = false,
    String? nodeType,
    String? search,
    int? ownerId,
  }) async {
    final response = await _dio.get<dynamic>(
      '/repository-nodes/',
      queryParameters: {
        if (flat) 'flat': 'true',
        if (!flat && parentId != null) 'parent_id': '$parentId',
        if (!flat && parentId == null && rootOnly) 'parent_id': 'root',
        if (nodeType != null && nodeType != 'all') 'node_type': nodeType,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (ownerId != null) 'owner_id': '$ownerId',
      },
    );
    final data = response.data;
    final list = data is Map
        ? (data['results'] as List? ?? const [])
        : (data as List? ?? const []);
    return list.map((e) => (e as Map).cast<String, Object?>()).toList();
  }

  Future<Map<String, Object?>> createRepositoryNode(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/repository-nodes/',
      data: payload,
    );
    repositoryRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateRepositoryNode(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/repository-nodes/$id/',
      data: payload,
    );
    repositoryRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteRepositoryNode(int id) async {
    await _dio.delete<void>('/repository-nodes/$id/');
    repositoryRevision.value++;
  }

  Future<Map<String, Object?>> moveRepositoryNode(
    int id, {
    int? targetParentId,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/repository-nodes/$id/move/',
      data: {'target_parent_id': targetParentId},
    );
    repositoryRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<List<Map<String, Object?>>> listRepositoryOwners() async {
    final response = await _dio.get<dynamic>('/repository-nodes/owners/');
    final list = response.data as List? ?? const [];
    return list.map((e) => (e as Map).cast<String, Object?>()).toList();
  }

  Future<List<Map<String, Object?>>> listAvailableRepositoryResources({
    int? ownerId,
  }) async {
    final response = await _dio.get<dynamic>(
      '/repository-nodes/available_resources/',
      queryParameters: {
        if (ownerId != null) 'owner_id': '$ownerId',
      },
    );
    final list = response.data as List? ?? const [];
    return list.map((e) => (e as Map).cast<String, Object?>()).toList();
  }

  Future<int> syncRepositoryNodes() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/repository-nodes/sync/',
    );
    repositoryRevision.value++;
    return (response.data?['synced'] as num?)?.toInt() ?? 0;
  }

  Future<List<Map<String, Object?>>> listApiEndpoints({String? search}) async {
    final response = await _dio.get<Object?>(
      '/api-endpoints/',
      queryParameters: {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return PaginatedResponse.fromResponse(response.data).items;
  }

  Future<Map<String, Object?>> createApiEndpoint(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api-endpoints/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateApiEndpoint(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api-endpoints/$id/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteApiEndpoint(int id) async {
    await _dio.delete<void>('/api-endpoints/$id/');
  }

  Future<Map<String, Object?>> fetchApiEndpoint(int id) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api-endpoints/$id/fetch/',
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> testApiEndpoint(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api-endpoints/test_fetch/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<List<Map<String, Object?>>> listDataSyncJobs() async {
    final response = await _dio.get<Object?>('/data-sync-jobs/');
    return PaginatedResponse.fromResponse(response.data).items;
  }

  Future<Map<String, Object?>> createDataSyncJob(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/data-sync-jobs/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateDataSyncJob(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/data-sync-jobs/$id/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteDataSyncJob(int id) async {
    await _dio.delete<void>('/data-sync-jobs/$id/');
  }

  Future<Map<String, Object?>> recordDataSyncRun(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/data-sync-jobs/$id/record_run/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<List<Map<String, dynamic>>> listNotebooks({String? search}) async {
    final response = await _dio.get<Object?>(
      '/notebooks/',
      queryParameters: {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    return PaginatedResponse.fromResponse(response.data)
        .items
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<Map<String, dynamic>> getNotebook(int id) async {
    final response = await _dio.get<Map<String, dynamic>>('/notebooks/$id/');
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> createNotebook({
    required String title,
    String description = '',
    String kernel = 'python',
    Map<String, dynamic>? nbformatJson,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/notebooks/',
      data: {
        'title': title,
        'description': description,
        'kernel': kernel,
        'nbformat_json': ?nbformatJson,
      },
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> updateNotebook({
    required int id,
    String? title,
    String? description,
    String? kernel,
    Map<String, dynamic>? nbformatJson,
  }) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/notebooks/$id/',
      data: {
        'title': ?title,
        'description': ?description,
        'kernel': ?kernel,
        'nbformat_json': ?nbformatJson,
      },
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<void> deleteNotebook(int id) async {
    await _dio.delete<void>('/notebooks/$id/');
  }

  Future<Map<String, dynamic>> importNotebook({
    required String filename,
    required Map<String, dynamic> nbformatJson,
    String? kernel,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/notebooks/import_ipynb/',
      data: {
        'filename': filename,
        'nbformat_json': nbformatJson,
        'kernel': ?kernel,
      },
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> getMyBackground() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/users/me/background/',
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> updateMyBackground({
    String? assetPath,
    String? customDataUrl,
    String? filename,
  }) async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/users/me/background/',
      data: {
        'asset_path': ?assetPath,
        'custom_data_url': ?customDataUrl,
        'filename': ?filename,
      },
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> toggleUserActive(int userId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/users/$userId/toggle_active/',
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> exportNotebookToDashboard({
    required int notebookId,
    required Map<String, Object?> payload,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/notebooks/$notebookId/export_dashboard/',
      data: payload,
    );
    dashboardsRevision.value++;
    repositoryRevision.value++;
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, Object?>> duplicateReport(
    int id, {
    String? title,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/reports/$id/duplicate/',
      data: {'title': ?title},
    );
    reportsRevision.value++;
    repositoryRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> duplicateDashboard(
    int id, {
    String? title,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/dashboards/$id/duplicate/',
      data: {'title': ?title},
    );
    dashboardsRevision.value++;
    repositoryRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, dynamic>> duplicateNotebook(
    int id, {
    String? title,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/notebooks/$id/duplicate/',
      data: {'title': ?title},
    );
    repositoryRevision.value++;
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, Object?>> duplicateRepositoryNode(
    int nodeId, {
    String? name,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/repository-nodes/$nodeId/duplicate/',
      data: {'name': ?name},
    );
    repositoryRevision.value++;
    reportsRevision.value++;
    dashboardsRevision.value++;
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<List<Map<String, dynamic>>> listNotebookFiles(int notebookId) async {
    final response = await _dio.get<Object?>('/notebooks/$notebookId/files/');
    return PaginatedResponse.fromResponse(response.data)
        .items
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<Map<String, dynamic>> uploadNotebookFile({
    required int notebookId,
    required String filename,
    required List<int> bytes,
  }) async {
    final formData = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
    });
    final response = await _dio.post<Map<String, dynamic>>(
      '/notebooks/$notebookId/files/',
      data: formData,
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<void> deleteNotebookFile({
    required int notebookId,
    required int fileId,
  }) async {
    await _dio.delete<void>('/notebooks/$notebookId/files/$fileId/');
  }

  // --- Access Profiles (Multi-Profile RBAC) ---

  Future<Map<String, dynamic>> getAccessProfileCatalog() async {
    final response =
        await _dio.get<Map<String, dynamic>>('/access-profiles/catalog/');
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> getMyEffectiveAccess() async {
    final response =
        await _dio.get<Map<String, dynamic>>('/access-profiles/my_access/');
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<List<Map<String, dynamic>>> listAccessProfiles() async {
    final response = await _dio.get<Object?>('/access-profiles/');
    return PaginatedResponse.fromResponse(response.data)
        .items
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<Map<String, dynamic>> createAccessProfile(
    Map<String, dynamic> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/access-profiles/',
      data: payload,
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> updateAccessProfile(
    int id,
    Map<String, dynamic> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/access-profiles/$id/',
      data: payload,
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<void> deleteAccessProfile(int id) async {
    await _dio.delete<void>('/access-profiles/$id/');
  }

  Future<Map<String, dynamic>> assignUsersToProfile(
    int profileId,
    List<int> userIds,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/access-profiles/$profileId/assign_users/',
      data: {'user_ids': userIds},
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> setUserAccessProfiles(
    int userId,
    List<int> profileIds,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/access-profiles/set_user_profiles/',
      data: {'user_id': userId, 'profile_ids': profileIds},
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> getUsersWithoutProfile() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/access-profiles/users_without_profile/',
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  // ── Media Channels ──────────────────────────────────────────────────────────

  Future<List<Map<String, Object?>>> listMediaChannels({
    bool? activeOnly,
    String? search,
  }) async {
    final params = <String, dynamic>{};
    if (activeOnly != null) params['active'] = activeOnly ? 'true' : 'false';
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }
    final response = await _dio.get<Object?>(
      '/media-channels/',
      queryParameters: params.isEmpty ? null : params,
    );
    return PaginatedResponse.fromResponse(response.data).items;
  }

  Future<Map<String, Object?>> createMediaChannel(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/media-channels/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateMediaChannel(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/media-channels/$id/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteMediaChannel(int id) async {
    await _dio.delete<void>('/media-channels/$id/');
  }

  // ── Client ↔ Media Channel Links ───────────────────────────────────────────

  Future<List<Map<String, Object?>>> listClientMediaLinks({
    int? clientId,
    int? mediaChannelId,
    bool? activeOnly,
  }) async {
    final params = <String, dynamic>{};
    if (clientId != null) params['client'] = clientId;
    if (mediaChannelId != null) params['media_channel'] = mediaChannelId;
    if (activeOnly != null) params['active'] = activeOnly ? 'true' : 'false';
    final response = await _dio.get<Object?>(
      '/client-media-links/',
      queryParameters: params.isEmpty ? null : params,
    );
    return PaginatedResponse.fromResponse(response.data).items;
  }

  Future<Map<String, Object?>> createClientMediaLink(
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/client-media-links/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> updateClientMediaLink(
    int id,
    Map<String, Object?> payload,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/client-media-links/$id/',
      data: payload,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteClientMediaLink(int id) async {
    await _dio.delete<void>('/client-media-links/$id/');
  }

  Future<Map<String, Object?>> setUserClients(
    int userId,
    List<int> clientIds,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/users/$userId/set-clients/',
      data: {'client_ids': clientIds},
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }
}
