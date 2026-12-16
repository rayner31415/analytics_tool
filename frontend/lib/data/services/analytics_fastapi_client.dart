import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;

import 'core_django_client.dart';

/// HTTP client for `analytics_fastapi` (DuckDB + Perspective) using the JWT
/// issued by `core_django`.
class AnalyticsFastApiClient {
  AnalyticsFastApiClient({
    required CoreDjangoClient authClient,
    String baseUrl = const String.fromEnvironment(
      'ANALYTICS_FASTAPI_URL',
      defaultValue: 'http://localhost:8001',
    ),
  })  : _authClient = authClient,
        _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 30),
            headers: {'Content-Type': 'application/json'},
          ),
        ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final token = _authClient.accessToken;
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
      ),
    );
  }

  final CoreDjangoClient _authClient;
  final Dio _dio;

  bool get isAuthenticated => _authClient.isAuthenticated;

  Future<List<Map<String, Object?>>> getTables() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/tables');
    final tables = (response.data?['tables'] as List<dynamic>? ?? const []);
    return tables.map((e) => (e as Map).cast<String, Object?>()).toList();
  }

  Future<List<Map<String, Object?>>> executeQuery(String sql) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/query',
      data: {'sql': sql},
    );
    final rows = (response.data?['rows'] as List<dynamic>? ?? const []);
    return rows.map((e) => (e as Map).cast<String, Object?>()).toList();
  }

  Future<Map<String, Object?>> uploadCsv({
    required String fileName,
    required List<int> bytes,
    String? tableName,
  }) async {
    final formData = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: fileName),
      if (tableName != null && tableName.trim().isNotEmpty)
        'table_name': tableName.trim(),
    });
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/upload-csv',
      data: formData,
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> renameTempTable(
    String oldName,
    String newName,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/tables/$oldName',
      data: {'new_name': newName},
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<void> deleteTempTable(String tableName) async {
    await _dio.delete<void>('/api/tables/$tableName');
  }

  Future<Map<String, Object?>> getDashboardReport(String clientCode) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/reports/dashboard',
      queryParameters: {'client_code': clientCode},
    );
    return (response.data ?? const {}).cast<String, Object?>();
  }

  Future<String> askGemma(
    String question, {
    String? selectedTable,
    String? activeQuery,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/chat',
      data: {
        'question': question,
        'selected_table': ?selectedTable,
        'active_query': ?activeQuery,
      },
    );
    return (response.data?['answer'] as String?) ?? '';
  }

  Stream<String> askGemmaStream(
    String question, {
    List<Map<String, String>> history = const [],
    String? selectedTable,
    String? activeQuery,
  }) async* {
    final uri = Uri.parse('${_dio.options.baseUrl}/api/chat/stream');
    final request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({
        'question': question,
        'history': history,
        'selected_table': ?selectedTable,
        'active_query': ?activeQuery,
      });

    final token = _authClient.accessToken;
    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }

    final client = http.Client();
    try {
      final response = await client.send(request);
      if (response.statusCode >= 400) {
        final body = await response.stream.bytesToString();
        throw Exception('HTTP ${response.statusCode}: $body');
      }
      await for (final chunk in response.stream.transform(utf8.decoder)) {
        yield chunk;
      }
    } finally {
      client.close();
    }
  }

  Future<Map<String, Object?>> _systemGet(String path) async {
    final uri = Uri.parse('${_dio.options.baseUrl}$path');
    final token = _authClient.accessToken;
    final resp = await http.get(
      uri,
      headers: {
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    );
    if (resp.statusCode >= 400) {
      throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
    }
    return (jsonDecode(resp.body) as Map).cast<String, Object?>();
  }

  Future<Map<String, Object?>> _systemPost(
    String path,
    Map<String, Object?> body,
  ) async {
    final uri = Uri.parse('${_dio.options.baseUrl}$path');
    final token = _authClient.accessToken;
    final resp = await http.post(
      uri,
      headers: {
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    );
    if (resp.statusCode >= 400) {
      throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
    }
    return (jsonDecode(resp.body) as Map).cast<String, Object?>();
  }

  Future<Map<String, Object?>> getSystemMetrics() =>
      _systemGet('/api/system/metrics');

  Future<Map<String, Object?>> updateLlmTokens(int maxTokens) =>
      _systemPost('/api/system/llm-tokens', {'max_tokens': maxTokens});

  Future<Map<String, Object?>> blockIp(String ip) =>
      _systemPost('/api/system/block-ip', {'ip': ip});

  Future<Map<String, Object?>> unblockIp(String ip) =>
      _systemPost('/api/system/unblock-ip', {'ip': ip});

  Future<Map<String, Object?>> hardReset() =>
      _systemPost('/api/system/hard-reset', const {});

  Future<Map<String, Object?>> persistCsvTable(String tableName) =>
      _systemPost('/api/tables/$tableName/persist', const {});

  Future<Map<String, Object?>> getQuickInsights({
    String tableName = 'retail_price',
  }) =>
      _systemPost('/api/insights/quick', {'table_name': tableName});

  Future<Uint8List> executeQueryArrow(String sql) async {
    final uri = Uri.parse('${_dio.options.baseUrl}/api/query/arrow');
    final token = _authClient.accessToken;
    final resp = await http.post(
      uri,
      headers: {
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'sql': sql}),
    );
    if (resp.statusCode >= 400) {
      throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
    }
    return resp.bodyBytes;
  }

  Future<Map<String, Object?>> buildInflationMv({
    required String tableName,
    required List<String> matchColumns,
    List<String> descriptiveColumns = const [],
    required String yearColumn,
    required String monthColumn,
    String? metricColumn,
    List<String> metricColumns = const [],
    required String mvName,
    String aggregation = 'AVG',
    String missingDataStrategy = 'ignore',
    int? ytdAnchorYear,
    int? ytdAnchorMonth,
  }) {
    final resolvedMetrics = metricColumns.isNotEmpty
        ? metricColumns
        : (metricColumn != null && metricColumn.isNotEmpty
            ? [metricColumn]
            : const <String>[]);
    return _systemPost('/api/inflation/build-mv', {
      'table_name': tableName,
      'match_columns': matchColumns,
      'descriptive_columns': descriptiveColumns,
      'year_column': yearColumn,
      'month_column': monthColumn,
      if (resolvedMetrics.isNotEmpty) 'metric_column': resolvedMetrics.first,
      'metric_columns': resolvedMetrics,
      'aggregation': aggregation,
      'missing_data_strategy': missingDataStrategy,
      'ytd_anchor_year': ?ytdAnchorYear,
      'ytd_anchor_month': ?ytdAnchorMonth,
      'mv_name': mvName,
    });
  }

  Future<Map<String, Object?>> runStatisticalAnalysis({
    required String analysisType,
    required String tableName,
    String? targetColumn,
    List<String> featureColumns = const [],
    List<String> descriptiveColumns = const [],
    String? orderColumn,
    int p = 1,
    int d = 1,
    int q = 1,
    int seasonalPeriod = 12,
    int forecastSteps = 12,
    int nComponents = 2,
    int gridPoints = 80,
    String? saveAsTable,
  }) =>
      _systemPost('/api/statistics/run', {
        'analysis_type': analysisType,
        'table_name': tableName,
        'target_column': ?targetColumn,
        'feature_columns': featureColumns,
        'descriptive_columns': descriptiveColumns,
        'order_column': ?orderColumn,
        'p': p,
        'd': d,
        'q': q,
        'seasonal_period': seasonalPeriod,
        'forecast_steps': forecastSteps,
        'n_components': nComponents,
        'grid_points': gridPoints,
        'save_as_table': ?saveAsTable,
      });

  Future<Map<String, Object?>> runCustomMethodology({
    required String engine,
    required String codeTemplate,
    required String tableName,
    String? targetColumn,
    List<String> featureColumns = const [],
    List<String> descriptiveColumns = const [],
    String? orderColumn,
    Map<String, Object?> params = const {},
    String? saveAsTable,
  }) =>
      _systemPost('/api/statistics/run-custom', {
        'engine': engine,
        'code_template': codeTemplate,
        'table_name': tableName,
        'target_column': ?targetColumn,
        'feature_columns': featureColumns,
        'descriptive_columns': descriptiveColumns,
        'order_column': ?orderColumn,
        'params': params,
        'save_as_table': ?saveAsTable,
      });

  Future<Map<String, Object?>> getDataSyncStatus() async {
    final resp = await _dio.get<Map<String, dynamic>>('/api/data-sync/status');
    return (resp.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> registerDataSyncJob(
    Map<String, Object?> payload,
  ) =>
      _systemPost('/api/data-sync/register', payload);

  Future<void> unregisterDataSyncJob(int jobId) async {
    await _dio.delete<void>('/api/data-sync/unregister/$jobId');
  }

  Future<Map<String, Object?>> runDataSyncJob(
    Map<String, Object?> payload,
  ) =>
      _systemPost('/api/data-sync/run', payload);
}

