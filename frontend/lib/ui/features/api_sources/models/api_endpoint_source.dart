import 'package:flutter/material.dart';

enum ApiEndpointType {
  get('get', 'HTTP GET', Icons.http_rounded),
  websocket('websocket', 'WebSocket', Icons.bolt_rounded);

  const ApiEndpointType(this.apiValue, this.label, this.icon);

  final String apiValue;
  final String label;
  final IconData icon;

  static ApiEndpointType fromApiValue(String? val) {
    return ApiEndpointType.values.firstWhere(
      (e) => e.apiValue == val,
      orElse: () => ApiEndpointType.get,
    );
  }
}

enum ApiAuthType {
  none('none', 'Sem autenticação'),
  bearer('bearer', 'Bearer Token'),
  apiKey('api_key', 'API Key (Header)'),
  basic('basic', 'Basic Auth');

  const ApiAuthType(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static ApiAuthType fromApiValue(String? val) {
    return ApiAuthType.values.firstWhere(
      (e) => e.apiValue == val,
      orElse: () => ApiAuthType.none,
    );
  }
}

class ApiEndpointSource {
  const ApiEndpointSource({
    required this.id,
    required this.name,
    required this.description,
    required this.url,
    required this.endpointType,
    required this.authType,
    required this.authHeaderName,
    required this.hasSecret,
    required this.customHeaders,
    required this.queryParams,
    required this.dataPath,
    required this.wsSubscribeMessage,
    required this.maxRows,
    required this.ownerEmail,
  });

  final int id;
  final String name;
  final String description;
  final String url;
  final ApiEndpointType endpointType;
  final ApiAuthType authType;
  final String authHeaderName;
  final bool hasSecret;
  final Map<String, Object?> customHeaders;
  final Map<String, Object?> queryParams;
  final String dataPath;
  final String wsSubscribeMessage;
  final int maxRows;
  final String ownerEmail;

  bool get isWebSocket => endpointType == ApiEndpointType.websocket;

  factory ApiEndpointSource.fromJson(Map<String, Object?> json) {
    return ApiEndpointSource(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      endpointType: ApiEndpointType.fromApiValue(
        json['endpoint_type']?.toString(),
      ),
      authType: ApiAuthType.fromApiValue(json['auth_type']?.toString()),
      authHeaderName: (json['auth_header_name'] ?? 'Authorization').toString(),
      hasSecret: json['has_secret'] == true,
      customHeaders: json['custom_headers'] is Map
          ? (json['custom_headers'] as Map).cast<String, Object?>()
          : const {},
      queryParams: json['query_params'] is Map
          ? (json['query_params'] as Map).cast<String, Object?>()
          : const {},
      dataPath: (json['data_path'] ?? '').toString(),
      wsSubscribeMessage: (json['ws_subscribe_message'] ?? '').toString(),
      maxRows: (json['max_rows'] as num?)?.toInt() ?? 2000,
      ownerEmail: (json['owner_email'] ?? '').toString(),
    );
  }
}

