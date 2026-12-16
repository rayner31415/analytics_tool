import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';

enum ExternalSourceType {
  bigquery('bigquery', 'Google BigQuery', Icons.cloud_queue_rounded, Color(0xFF4285F4)),
  oracle('oracle', 'Oracle Database', Icons.storage_rounded, Color(0xFFEF4444)),
  sqlserver('sqlserver', 'SQL Server', Icons.dns_rounded, Color(0xFF0EA5E9)),
  postgres('postgres', 'PostgreSQL', Icons.dataset_rounded, Color(0xFF6366F1)),
  mysql('mysql', 'MySQL', Icons.table_chart_rounded, Color(0xFFF59E0B)),
  demoCsv('demo_csv', 'CSV / Base Local', Icons.description_rounded, Color(0xFF10B981));

  const ExternalSourceType(this.apiValue, this.label, this.icon, this.color);

  final String apiValue;
  final String label;
  final IconData icon;
  final Color color;

  static ExternalSourceType fromApiValue(String? val) {
    return ExternalSourceType.values.firstWhere(
      (e) => e.apiValue == val,
      orElse: () => ExternalSourceType.bigquery,
    );
  }
}

class DataSyncRunLog {
  const DataSyncRunLog({
    required this.id,
    required this.status,
    required this.rowsLoaded,
    required this.durationMs,
    required this.cascadedMvs,
    required this.cascadedViews,
    required this.cascadedAnalyses,
    required this.errorMessage,
    required this.startedAt,
  });

  final int id;
  final String status;
  final int rowsLoaded;
  final double durationMs;
  final List<String> cascadedMvs;
  final List<String> cascadedViews;
  final List<String> cascadedAnalyses;
  final String errorMessage;
  final DateTime? startedAt;

  factory DataSyncRunLog.fromJson(Map<String, Object?> json) {
    return DataSyncRunLog(
      id: (json['id'] as num?)?.toInt() ?? 0,
      status: (json['status'] ?? 'success').toString(),
      rowsLoaded: (json['rows_loaded'] as num?)?.toInt() ?? 0,
      durationMs: (json['duration_ms'] as num?)?.toDouble() ?? 0.0,
      cascadedMvs: (json['cascaded_mvs'] as List? ?? const [])
          .map((e) => e.toString())
          .toList(),
      cascadedViews: (json['cascaded_views'] as List? ?? const [])
          .map((e) => e.toString())
          .toList(),
      cascadedAnalyses: (json['cascaded_analyses'] as List? ?? const [])
          .map((e) => e.toString())
          .toList(),
      errorMessage: (json['error_message'] ?? '').toString(),
      startedAt: DateTime.tryParse('${json['started_at'] ?? ''}'),
    );
  }
}

class DataSyncJob {
  const DataSyncJob({
    required this.id,
    required this.name,
    required this.sourceType,
    required this.connectionConfig,
    required this.hasSecret,
    required this.sourceQuery,
    required this.targetTable,
    required this.frequencyMinutes,
    required this.isActive,
    required this.cascadeViews,
    required this.cascadeAnalyses,
    required this.lastStatus,
    required this.lastDurationMs,
    required this.lastRowsLoaded,
    required this.lastError,
    required this.lastRunAt,
    required this.nextRunAt,
    required this.recentLogs,
  });

  final int id;
  final String name;
  final ExternalSourceType sourceType;
  final Map<String, Object?> connectionConfig;
  final bool hasSecret;
  final String sourceQuery;
  final String targetTable;
  final int frequencyMinutes;
  final bool isActive;
  final bool cascadeViews;
  final bool cascadeAnalyses;
  final String lastStatus;
  final double lastDurationMs;
  final int lastRowsLoaded;
  final String lastError;
  final DateTime? lastRunAt;
  final DateTime? nextRunAt;
  final List<DataSyncRunLog> recentLogs;

  String get frequencyLabel {
    if (frequencyMinutes == 43200) return AppLocalizations.tr('Mensal (30 dias)');
    if (frequencyMinutes == 21600) return AppLocalizations.tr('Quinzenal (15 dias)');
    if (frequencyMinutes == 10080) return AppLocalizations.tr('Semanal (7 dias)');
    if (frequencyMinutes == 1440) return AppLocalizations.tr('Diária (24h)');
    if (frequencyMinutes % 1440 == 0) {
      final d = frequencyMinutes ~/ 1440;
      return '${AppLocalizations.tr('A cada')} $d ${AppLocalizations.tr('dias')}';
    }
    if (frequencyMinutes < 60) {
      return '${AppLocalizations.tr('A cada')} $frequencyMinutes min';
    }
    if (frequencyMinutes == 60) return AppLocalizations.tr('A cada 1 hora');
    if (frequencyMinutes % 60 == 0) {
      final h = frequencyMinutes ~/ 60;
      return '${AppLocalizations.tr('A cada')} ${h}h';
    }
    return '${AppLocalizations.tr('A cada')} $frequencyMinutes min';
  }

  Map<String, Object?> toFastApiPayload() => {
        'id': id,
        'name': name,
        'source_type': sourceType.apiValue,
        'target_table': targetTable,
        'source_query': sourceQuery,
        'connection_config': connectionConfig,
        'frequency_minutes': frequencyMinutes,
        'is_active': isActive,
        'cascade_views': cascadeViews,
        'cascade_analyses': cascadeAnalyses,
      };

  factory DataSyncJob.fromJson(Map<String, Object?> json) {
    return DataSyncJob(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString(),
      sourceType: ExternalSourceType.fromApiValue(
        json['source_type']?.toString(),
      ),
      connectionConfig: json['connection_config'] is Map
          ? (json['connection_config'] as Map).cast<String, Object?>()
          : const {},
      hasSecret: json['has_secret'] == true,
      sourceQuery: (json['source_query'] ?? '').toString(),
      targetTable: (json['target_table'] ?? '').toString(),
      frequencyMinutes: (json['frequency_minutes'] as num?)?.toInt() ?? 60,
      isActive: json['is_active'] != false,
      cascadeViews: json['cascade_views'] != false,
      cascadeAnalyses: json['cascade_analyses'] != false,
      lastStatus: (json['last_status'] ?? 'idle').toString(),
      lastDurationMs: (json['last_duration_ms'] as num?)?.toDouble() ?? 0.0,
      lastRowsLoaded: (json['last_rows_loaded'] as num?)?.toInt() ?? 0,
      lastError: (json['last_error'] ?? '').toString(),
      lastRunAt: DateTime.tryParse('${json['last_run_at'] ?? ''}'),
      nextRunAt: DateTime.tryParse('${json['next_run_at'] ?? ''}'),
      recentLogs: (json['recent_logs'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => DataSyncRunLog.fromJson(e.cast<String, Object?>()))
          .toList(),
    );
  }
}

