import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/core_django_client.dart';
import '../models/api_endpoint_source.dart';

class ApiSourcesViewModel extends ChangeNotifier {
  ApiSourcesViewModel({required CoreDjangoClient authClient})
      : _authClient = authClient;

  final CoreDjangoClient _authClient;

  List<ApiEndpointSource> _endpoints = const [];
  ApiEndpointSource? _selected;
  List<Map<String, Object?>> _rows = const [];
  final List<Map<String, Object?>> _wsBuffer = [];

  web.WebSocket? _socket;
  Timer? _wsFlushTimer;
  bool _wsDirty = false;
  bool _wsConnected = false;

  bool _loadingList = false;
  bool _loadingData = false;
  bool _truncated = false;
  int _wsMessagesCount = 0;
  String? _statusMessage;
  String? _error;

  List<ApiEndpointSource> get endpoints => _endpoints;
  ApiEndpointSource? get selected => _selected;
  List<Map<String, Object?>> get rows => _rows;
  bool get wsConnected => _wsConnected;
  bool get loadingList => _loadingList;
  bool get loadingData => _loadingData;
  bool get truncated => _truncated;
  int get wsMessagesCount => _wsMessagesCount;
  String? get statusMessage => _statusMessage;
  String? get error => _error;

  Future<void> loadEndpoints({String? search}) async {
    if (!_authClient.isAuthenticated) return;
    _loadingList = true;
    _error = null;
    notifyListeners();
    try {
      final raw = await _authClient.listApiEndpoints(search: search);
      _endpoints = raw.map(ApiEndpointSource.fromJson).toList();
      if (_selected != null) {
        final match = _endpoints.where((e) => e.id == _selected!.id);
        _selected = match.isNotEmpty ? match.first : null;
      }
      _selected ??= _endpoints.isNotEmpty ? _endpoints.first : null;
    } catch (e) {
      _error = 'Erro ao carregar endpoints: $e';
    } finally {
      _loadingList = false;
      notifyListeners();
    }
  }

  void selectEndpoint(ApiEndpointSource source) {
    if (_selected?.id == source.id) return;
    disconnectWebSocket();
    _selected = source;
    _rows = const [];
    _wsBuffer.clear();
    _wsMessagesCount = 0;
    _truncated = false;
    _error = null;
    _statusMessage = null;
    notifyListeners();
  }

  Future<void> deleteEndpoint(ApiEndpointSource source) async {
    try {
      if (_selected?.id == source.id) {
        disconnectWebSocket();
        _selected = null;
        _rows = const [];
      }
      await _authClient.deleteApiEndpoint(source.id);
      await loadEndpoints();
    } catch (e) {
      _error = 'Erro ao excluir endpoint: $e';
      notifyListeners();
    }
  }

  Future<void> fetchSelectedGet() async {
    final source = _selected;
    if (source == null || source.isWebSocket) return;
    _loadingData = true;
    _error = null;
    _truncated = false;
    _statusMessage = 'Consultando API via proxy seguro...';
    notifyListeners();

    try {
      final result = await _authClient.fetchApiEndpoint(source.id);
      final rawRows = (result['rows'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, Object?>())
          .toList();
      _rows = rawRows;
      _truncated = result['truncated'] == true;
      final status = result['status_code'] ?? 200;
      _statusMessage =
          'HTTP $status • ${_rows.length} registros${_truncated ? ' (truncado em ${source.maxRows})' : ''}';
    } catch (e) {
      _error = 'Erro ao consultar endpoint: $e';
      _statusMessage = 'Falha na consulta';
    } finally {
      _loadingData = false;
      notifyListeners();
    }
  }

  void connectSelectedWebSocket() {
    final source = _selected;
    if (source == null || !source.isWebSocket) return;

    // Defense-in-depth client-side scheme check
    final uri = Uri.tryParse(source.url.trim());
    if (uri == null ||
        (uri.scheme != 'ws' && uri.scheme != 'wss') ||
        uri.host.isEmpty) {
      _error = 'URL WebSocket inválida. Utilize ws:// ou wss://.';
      notifyListeners();
      return;
    }

    disconnectWebSocket();
    _wsBuffer.clear();
    _rows = const [];
    _wsMessagesCount = 0;
    _error = null;
    _statusMessage = 'Conectando ao WebSocket...';
    notifyListeners();

    try {
      final ws = web.WebSocket(source.url.trim());
      _socket = ws;

      ws.onOpen.listen((_) {
        _wsConnected = true;
        _statusMessage = 'Conectado (aguardando mensagens...)';
        final subMsg = source.wsSubscribeMessage.trim();
        if (subMsg.isNotEmpty) {
          ws.send(subMsg.toJS);
        }
        _wsFlushTimer = Timer.periodic(
          const Duration(milliseconds: 350),
          (_) {
            if (_wsDirty) {
              _wsDirty = false;
              _rows = List<Map<String, Object?>>.from(_wsBuffer);
              _statusMessage =
                  'Ao vivo • $_wsMessagesCount msgs • ${_rows.length} linhas';
              notifyListeners();
            }
          },
        );
        notifyListeners();
      });

      ws.onMessage.listen((web.MessageEvent event) {
        final raw = event.data.dartify()?.toString();
        if (raw == null || raw.isEmpty) return;
        _wsMessagesCount++;
        try {
          final decoded = jsonDecode(raw);
          final extracted = _extractRows(decoded, source.dataPath);
          if (extracted.isNotEmpty) {
            _wsBuffer.addAll(extracted);
            final cap = source.maxRows.clamp(50, 10000);
            if (_wsBuffer.length > cap) {
              _wsBuffer.removeRange(0, _wsBuffer.length - cap);
            }
            _wsDirty = true;
          }
        } catch (_) {
          _wsBuffer.add({
            'timestamp': DateTime.now().toIso8601String(),
            'message': raw,
          });
          _wsDirty = true;
        }
      });

      ws.onError.listen((_) {
        _wsConnected = false;
        _error = 'Erro de conexão com o WebSocket (${source.url}).';
        _statusMessage = 'Erro de conexão';
        _wsFlushTimer?.cancel();
        notifyListeners();
      });

      ws.onClose.listen((_) {
        _wsConnected = false;
        _wsFlushTimer?.cancel();
        if (_wsDirty) {
          _wsDirty = false;
          _rows = List<Map<String, Object?>>.from(_wsBuffer);
        }
        _statusMessage = 'Desconectado (${_rows.length} linhas mantidas)';
        notifyListeners();
      });
    } catch (e) {
      _error = 'Não foi possível abrir o WebSocket: $e';
      notifyListeners();
    }
  }

  void disconnectWebSocket() {
    _wsFlushTimer?.cancel();
    _wsFlushTimer = null;
    _socket?.close();
    _socket = null;
    _wsConnected = false;
  }

  void clearBuffer() {
    _wsBuffer.clear();
    _rows = const [];
    _wsMessagesCount = 0;
    _wsDirty = false;
    notifyListeners();
  }

  List<Map<String, Object?>> _extractRows(Object? payload, String dataPath) {
    Object? target = payload;
    if (dataPath.trim().isNotEmpty) {
      for (final part in dataPath.trim().split('.')) {
        if (target is Map && target.containsKey(part)) {
          target = target[part];
        } else {
          return const [];
        }
      }
    }
    if (target is List) {
      return target.map(_flattenRow).toList();
    }
    if (target is Map) {
      return [_flattenRow(target)];
    }
    return [
      {'value': target},
    ];
  }

  Map<String, Object?> _flattenRow(Object? item, [String prefix = '']) {
    if (item is! Map) return {'value': item};
    final flat = <String, Object?>{};
    item.forEach((k, v) {
      final key = prefix.isEmpty ? '$k' : '$prefix.$k';
      if (v is Map) {
        flat.addAll(_flattenRow(v, key));
      } else if (v is List) {
        flat[key] = jsonEncode(v);
      } else {
        flat[key] = v;
      }
    });
    return flat;
  }

  @override
  void dispose() {
    disconnectWebSocket();
    super.dispose();
  }
}

