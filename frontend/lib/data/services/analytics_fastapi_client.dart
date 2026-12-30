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
            baseUrl: baseUrl.replaceAll(RegExp(r'/+$'), ''),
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

  Future<Map<String, dynamic>> validateBackgroundImage({
    required String filename,
    required String imageBase64,
    required String mimeType,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/system/validate-background-image',
      data: {
        'filename': filename,
        'image_base64': imageBase64,
        'mime_type': mimeType,
      },
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<List<Map<String, dynamic>>> listNotebookKernels() async {
    final resp = await _dio.get<Map<String, dynamic>>('/api/notebooks/kernels');
    final raw = resp.data?['kernels'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  Future<Map<String, dynamic>> executeNotebookCell({
    required String notebookId,
    required String kernel,
    required String code,
    int timeoutSeconds = 60,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/notebooks/execute',
      data: {
        'notebook_id': notebookId,
        'kernel': kernel,
        'code': code,
        'timeout_seconds': timeoutSeconds,
      },
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<Map<String, dynamic>> restartNotebookKernel({
    required String notebookId,
    required String kernel,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/notebooks/restart',
      data: {
        'notebook_id': notebookId,
        'kernel': kernel,
      },
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<Map<String, dynamic>> triggerNotebookWidgetEvent({
    required String notebookId,
    required String widgetId,
    String eventType = 'change',
    dynamic value,
    Map<String, dynamic>? values,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/notebooks/widget-event',
      data: {
        'notebook_id': notebookId,
        'widget_id': widgetId,
        'event_type': eventType,
        'value': value,
        'values': ?values,
      },
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<Map<String, dynamic>> completeNotebookCode({
    required String notebookId,
    required String kernel,
    required String code,
    required int cursorPos,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/notebooks/complete',
      data: {
        'notebook_id': notebookId,
        'kernel': kernel,
        'code': code,
        'cursor_pos': cursorPos,
      },
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<Map<String, dynamic>> getForecastTables() async {
    final resp = await _dio.get<Map<String, dynamic>>('/api/forecast/tables');
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<Map<String, dynamic>> getForecastColumns(String table) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '/api/forecast/columns',
      queryParameters: {'table': table},
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<Map<String, dynamic>> runLstmForecast({
    required String table,
    required String dateCol,
    required String targetCol,
    String agg = 'sum',
    String? groupCol,
    String? groupValue,
    int lookback = 7,
    int horizon = 12,
    int epochs = 35,
    int hiddenSize = 16,
    double learningRate = 0.01,
    double valRatio = 0.2,
    int patience = 12,
    bool useLogTransform = false,
    bool useDifferencing = false,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/forecast/run',
      data: {
        'table': table,
        'date_col': dateCol,
        'target_col': targetCol,
        'agg': agg,
        if (groupCol != null && groupCol.isNotEmpty) 'group_col': groupCol,
        if (groupValue != null && groupValue.isNotEmpty)
          'group_value': groupValue,
        'lookback': lookback,
        'horizon': horizon,
        'epochs': epochs,
        'hidden_size': hiddenSize,
        'learning_rate': learningRate,
        'val_ratio': valRatio,
        'patience': patience,
        'use_log_transform': useLogTransform,
        'use_differencing': useDifferencing,
      },
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<List<Map<String, dynamic>>> listSavedForecastModels() async {
    final resp = await _dio.get<Map<String, dynamic>>('/api/forecast/models');
    final raw = (resp.data?['models'] as List?) ?? const [];
    return raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  }

  Future<Map<String, dynamic>> saveForecastModel(
    Map<String, dynamic> payload,
  ) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/forecast/models',
      data: payload,
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<Map<String, dynamic>> predictWithSavedModel(
    String modelId, {
    int? horizon,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/forecast/models/$modelId/predict',
      data: horizon != null ? {'horizon': horizon} : const {},
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<void> deleteSavedForecastModel(String modelId) async {
    await _dio.delete<void>('/api/forecast/models/$modelId');
  }

  // --- Notebook Scheduled Execution ---

  Future<List<Map<String, dynamic>>> listNotebookSchedules({
    String? notebookId,
  }) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '/api/notebooks/schedules',
      queryParameters: notebookId != null ? {'notebook_id': notebookId} : null,
    );
    final raw = (resp.data?['schedules'] as List?) ?? const [];
    return raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  }

  Future<Map<String, dynamic>> createNotebookSchedule(
    Map<String, dynamic> payload,
  ) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/notebooks/schedules',
      data: payload,
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<Map<String, dynamic>> toggleNotebookSchedule(String scheduleId) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/notebooks/schedules/$scheduleId/toggle',
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<Map<String, dynamic>> runNotebookScheduleNow(String scheduleId) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/notebooks/schedules/$scheduleId/run',
    );
    return Map<String, dynamic>.from(resp.data ?? const {});
  }

  Future<void> deleteNotebookSchedule(String scheduleId) async {
    await _dio.delete<void>('/api/notebooks/schedules/$scheduleId');
  }

  Future<List<Map<String, dynamic>>> listNotebookScheduleRuns({
    String? scheduleId,
    int limit = 50,
  }) async {
    final path = scheduleId != null
        ? '/api/notebooks/schedules/$scheduleId/runs'
        : '/api/notebooks/schedules/runs/all';
    final resp = await _dio.get<Map<String, dynamic>>(
      path,
      queryParameters: {'limit': limit},
    );
    final raw = (resp.data?['runs'] as List?) ?? const [];
    return raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  }

  // ── Media Channels Summary ──────────────────────────────────────────────────

  Future<Map<String, Object?>> getMediaChannelSummary({
    required String channelCode,
    required List<String> tables,
    String? startDate,
    String? endDate,
    String? search,
    String? category,
    Map<String, Object?>? analyticsConfig,
    Map<String, Object?>? dynamicFilters,
  }) async {
    final effectiveTables = tables;
    if ((analyticsConfig != null && analyticsConfig.isNotEmpty) ||
        (dynamicFilters != null && dynamicFilters.isNotEmpty)) {
      final resp = await _dio.post<Map<String, dynamic>>(
        '/api/media/summary',
        data: {
          'channel_code': channelCode,
          'tables': effectiveTables,
          if (startDate != null && startDate.isNotEmpty)
            'start_date': startDate,
          if (endDate != null && endDate.isNotEmpty) 'end_date': endDate,
          if (search != null && search.trim().isNotEmpty)
            'search': search.trim(),
          if (category != null && category.trim().isNotEmpty)
            'category': category.trim(),
          'analytics_config': analyticsConfig ?? const <String, Object?>{},
          'dynamic_filters': dynamicFilters ?? const <String, Object?>{},
        },
      );
      return (resp.data ?? const {}).cast<String, Object?>();
    }

    final params = <String, dynamic>{
      'channel_code': channelCode,
      'tables': effectiveTables.join(','),
    };
    if (startDate != null && startDate.isNotEmpty) {
      params['start_date'] = startDate;
    }
    if (endDate != null && endDate.isNotEmpty) {
      params['end_date'] = endDate;
    }
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }
    if (category != null && category.trim().isNotEmpty) {
      params['category'] = category.trim();
    }
    final resp = await _dio.get<Map<String, dynamic>>(
      '/api/media/summary',
      queryParameters: params,
    );
    return (resp.data ?? const {}).cast<String, Object?>();
  }

  Future<Map<String, Object?>> getMediaPivot({
    required String channelCode,
    required List<String> tables,
    String? startDate,
    String? endDate,
    String? search,
    String? category,
    Map<String, Object?>? analyticsConfig,
    Map<String, Object?>? dynamicFilters,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/media/pivot',
      data: {
        'channel_code': channelCode,
        'tables': tables,
        if (startDate != null && startDate.isNotEmpty) 'start_date': startDate,
        if (endDate != null && endDate.isNotEmpty) 'end_date': endDate,
        if (search != null && search.trim().isNotEmpty)
          'search': search.trim(),
        if (category != null && category.trim().isNotEmpty)
          'category': category.trim(),
        'analytics_config': analyticsConfig ?? const <String, Object?>{},
        'dynamic_filters': dynamicFilters ?? const <String, Object?>{},
      },
    );
    return (resp.data ?? const {}).cast<String, Object?>();
  }

  Future<Uint8List> exportMediaPivot({
    required String channelCode,
    required List<String> tables,
    required String format, // 'csv' or 'xlsx'
    String? startDate,
    String? endDate,
    String? search,
    String? category,
    Map<String, Object?>? analyticsConfig,
    Map<String, Object?>? dynamicFilters,
  }) async {
    final resp = await _dio.post<List<int>>(
      '/api/media/pivot/export',
      queryParameters: {'format': format},
      data: {
        'channel_code': channelCode,
        'tables': tables,
        if (startDate != null && startDate.isNotEmpty) 'start_date': startDate,
        if (endDate != null && endDate.isNotEmpty) 'end_date': endDate,
        if (search != null && search.trim().isNotEmpty)
          'search': search.trim(),
        if (category != null && category.trim().isNotEmpty)
          'category': category.trim(),
        'analytics_config': analyticsConfig ?? const <String, Object?>{},
        'dynamic_filters': dynamicFilters ?? const <String, Object?>{},
      },
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(resp.data ?? const <int>[]);
  }

  /// Fetches a paginated, server-side searched list of distinct filter options.
  Future<({List<String> options, bool hasMore})> getMediaFilterOptions({
    required List<String> tables,
    required String column,
    String? search,
    int offset = 0,
    int limit = 50,
    Map<String, Object?>? analyticsConfig,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/media/filter-options',
      data: {
        'tables': tables,
        'column': column,
        if (search != null && search.trim().isNotEmpty)
          'search': search.trim(),
        'offset': offset,
        'limit': limit,
        'analytics_config': analyticsConfig ?? const <String, Object?>{},
      },
    );
    final data = resp.data ?? const {};
    final options = ((data['options'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    return (options: options, hasMore: data['has_more'] == true);
  }

  /// Returns filtered pivot data as an Apache Arrow IPC binary stream.
  Future<({Uint8List bytes, String table, List<String> columns})>
      getMediaPivotArrow({
    required String channelCode,
    required List<String> tables,
    String? startDate,
    String? endDate,
    String? search,
    String? category,
    Map<String, Object?>? analyticsConfig,
    Map<String, Object?>? dynamicFilters,
  }) async {
    final resp = await _dio.post<List<int>>(
      '/api/media/pivot-data/arrow',
      data: {
        'channel_code': channelCode,
        'tables': tables,
        if (startDate != null && startDate.isNotEmpty) 'start_date': startDate,
        if (endDate != null && endDate.isNotEmpty) 'end_date': endDate,
        if (search != null && search.trim().isNotEmpty)
          'search': search.trim(),
        if (category != null && category.trim().isNotEmpty)
          'category': category.trim(),
        'analytics_config': analyticsConfig ?? const <String, Object?>{},
        'dynamic_filters': dynamicFilters ?? const <String, Object?>{},
      },
      options: Options(responseType: ResponseType.bytes),
    );
    final rawCols = resp.headers.value('x-pivot-columns') ?? '';
    final cols = rawCols
        .split(',')
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    return (
      bytes: Uint8List.fromList(resp.data ?? const <int>[]),
      table: resp.headers.value('x-pivot-table') ?? '',
      columns: cols,
    );
  }

  /// Returns filtered raw rows for the configured Perspective Pivot table.
  Future<List<Map<String, Object?>>> getMediaPivotRows({
    required String channelCode,
    required List<String> tables,
    String? startDate,
    String? endDate,
    String? search,
    String? category,
    Map<String, Object?>? analyticsConfig,
    Map<String, Object?>? dynamicFilters,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/media/pivot-data',
      data: {
        'channel_code': channelCode,
        'tables': tables,
        if (startDate != null && startDate.isNotEmpty) 'start_date': startDate,
        if (endDate != null && endDate.isNotEmpty) 'end_date': endDate,
        if (search != null && search.trim().isNotEmpty)
          'search': search.trim(),
        if (category != null && category.trim().isNotEmpty)
          'category': category.trim(),
        'analytics_config': analyticsConfig ?? const <String, Object?>{},
        'dynamic_filters': dynamicFilters ?? const <String, Object?>{},
      },
    );
    final rows = (resp.data?['rows'] as List<dynamic>? ?? const []);
    return rows.whereType<Map>().map((m) => m.cast<String, Object?>()).toList();
  }

  /// Exports a multi-tab Excel workbook mirroring all dashboard tabs + `Dados`.
  Future<Uint8List> exportMediaExcel({
    required String channelCode,
    required List<String> tables,
    String? startDate,
    String? endDate,
    String? search,
    String? category,
    Map<String, Object?>? analyticsConfig,
    Map<String, Object?>? dynamicFilters,
  }) async {
    final resp = await _dio.post<List<int>>(
      '/api/media/export-excel',
      data: {
        'channel_code': channelCode,
        'tables': tables,
        if (startDate != null && startDate.isNotEmpty) 'start_date': startDate,
        if (endDate != null && endDate.isNotEmpty) 'end_date': endDate,
        if (search != null && search.trim().isNotEmpty)
          'search': search.trim(),
        if (category != null && category.trim().isNotEmpty)
          'category': category.trim(),
        'analytics_config': analyticsConfig ?? const <String, Object?>{},
        'dynamic_filters': dynamicFilters ?? const <String, Object?>{},
      },
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(minutes: 5),
      ),
    );
    return Uint8List.fromList(resp.data ?? const <int>[]);
  }

  /// Streams filtered dataset rows as UTF-8 BOM CSV (supports large 1M+ exports).
  Future<Uint8List> exportMediaCsv({
    required String channelCode,
    required List<String> tables,
    String? startDate,
    String? endDate,
    String? search,
    String? category,
    Map<String, Object?>? analyticsConfig,
    Map<String, Object?>? dynamicFilters,
    int maxRows = 1000000,
  }) async {
    final resp = await _dio.post<List<int>>(
      '/api/media/export-csv',
      queryParameters: {'max_rows': maxRows},
      data: {
        'channel_code': channelCode,
        'tables': tables,
        if (startDate != null && startDate.isNotEmpty) 'start_date': startDate,
        if (endDate != null && endDate.isNotEmpty) 'end_date': endDate,
        if (search != null && search.trim().isNotEmpty)
          'search': search.trim(),
        if (category != null && category.trim().isNotEmpty)
          'category': category.trim(),
        'analytics_config': analyticsConfig ?? const <String, Object?>{},
        'dynamic_filters': dynamicFilters ?? const <String, Object?>{},
      },
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(minutes: 5),
      ),
    );
    return Uint8List.fromList(resp.data ?? const <int>[]);
  }
}

