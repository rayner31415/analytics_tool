import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/core_django_client.dart';
import '../models/api_endpoint_source.dart';
import '../../../core/messaging/app_messaging.dart';

class ApiSourcesViewModel extends ChangeNotifier {
  ApiSourcesViewModel({required CoreDjangoClient authClient})
      : _authClient = authClient;

  final CoreDjangoClient _authClient;

  List<ApiEndpointSource> _endpoints = const [];
  ApiEndpointSource? _selected;
  List<Map<String, Object?>> _rows = const [];
  final List<Map<String, Object?>> _wsBuffer = [];
  final List<Map<String, Object?>> _pendingBatch = [];

  /// Optional callback invoked with incremental rows so Perspective can call
  /// `appendData(batch)` instead of replacing the entire table on every tick.
  void Function(List<Map<String, Object?>> batch)? onAppendRows;

  web.WebSocket? _socket;
  Timer? _wsFlushTimer;
  Timer? _reconnectTimer;
  bool _manualDisconnect = false;
  bool _wsDirty = false;
  bool _wsBufferTrimmed = false;
  bool _wsConnected = false;

  int _maxCap(ApiEndpointSource source) => source.maxRows.clamp(1, 10000);

  void _pushWsRows(List<Map<String, Object?>> incoming, int cap) {
    if (incoming.isEmpty) return;
    _wsBuffer.addAll(incoming);
    _pendingBatch.addAll(incoming);
    if (_wsBuffer.length > cap) {
      _wsBuffer.removeRange(0, _wsBuffer.length - cap);
      _wsBufferTrimmed = true;
    }
    if (_pendingBatch.length > cap) {
      _pendingBatch.removeRange(0, _pendingBatch.length - cap);
    }
    _wsDirty = true;
  }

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
      _error = 'Erro ao carregar endpoints: ${AppMessaging.extractMessage(e)}';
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
      _error = 'Erro ao excluir endpoint: ${AppMessaging.extractMessage(e)}';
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
      var rawRows = (result['rows'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, Object?>())
          .toList();
      final cap = _maxCap(source);
      var wasTruncated = result['truncated'] == true;
      if (rawRows.length > cap) {
        rawRows = rawRows.sublist(0, cap);
        wasTruncated = true;
      }
      _rows = rawRows;
      _truncated = wasTruncated;
      final status = result['status_code'] ?? 200;
      _statusMessage =
          'HTTP $status • ${_rows.length} registros${_truncated ? ' (truncado em ${source.maxRows})' : ''}';
    } catch (e) {
      _error = 'Erro ao consultar endpoint: ${AppMessaging.extractMessage(e)}';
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
    _manualDisconnect = false;
    _wsBufferTrimmed = false;
    _reconnectTimer?.cancel();
    _wsMessagesCount = 0;
    _pendingBatch.clear();
    _error = null;
    _statusMessage = 'Conectando ao WebSocket...';
    notifyListeners();

    try {
      final ws = web.WebSocket(source.url.trim());
      _socket = ws;

      ws.onOpen.listen((_) {
        _wsConnected = true;
        _statusMessage = 'Ao vivo • Conectado (aguardando mensagens...)';
        final subMsg = source.wsSubscribeMessage.trim();
        if (subMsg.isNotEmpty) {
          ws.send(subMsg.toJS);
        }
        _wsFlushTimer?.cancel();
        _wsFlushTimer = Timer.periodic(
          const Duration(milliseconds: 250),
          (_) {
            if (_wsDirty) {
              _wsDirty = false;
              final needsReplace =
                  _rows.isEmpty || _wsBufferTrimmed || onAppendRows == null;
              _wsBufferTrimmed = false;
              final batch = List<Map<String, Object?>>.from(_pendingBatch);
              _pendingBatch.clear();
              if (needsReplace || batch.isEmpty) {
                _rows = List<Map<String, Object?>>.from(_wsBuffer);
              } else {
                // Keep snapshot reference identical so PerspectiveViewerWidget
                // doesn't full-replace the table on every WebSocket flush.
                _rows = _wsBuffer;
                onAppendRows!(batch);
              }
              _statusMessage =
                  'Ao vivo • $_wsMessagesCount msgs • ${_wsBuffer.length}/${_maxCap(source)} linhas';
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
        final cap = _maxCap(source);
        try {
          final decoded = jsonDecode(raw);
          final extracted = _extractRows(decoded, source.dataPath);
          _pushWsRows(extracted, cap);
        } catch (_) {
          _pushWsRows(
            [
              {
                'timestamp': DateTime.now().toIso8601String(),
                'message': raw,
              },
            ],
            cap,
          );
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
          _pendingBatch.clear();
          _rows = List<Map<String, Object?>>.from(_wsBuffer);
        }
        if (!_manualDisconnect && _selected?.id == source.id) {
          _statusMessage =
              'Reconectando ao WebSocket... (${_rows.length} linhas mantidas)';
          notifyListeners();
          _reconnectTimer?.cancel();
          _reconnectTimer = Timer(const Duration(seconds: 2), () {
            if (!_manualDisconnect && _selected?.id == source.id) {
              connectSelectedWebSocket();
            }
          });
          return;
        }
        _statusMessage = 'Desconectado (${_rows.length} linhas mantidas)';
        notifyListeners();
      });
    } catch (e) {
      _error =
          'Não foi possível abrir o WebSocket: ${AppMessaging.extractMessage(e)}';
      notifyListeners();
    }
  }

  void disconnectWebSocket() {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _wsFlushTimer?.cancel();
    _wsFlushTimer = null;
    _socket?.close();
    _socket = null;
    _wsConnected = false;
  }

  void clearBuffer() {
    _wsBuffer.clear();
    _pendingBatch.clear();
    _rows = const [];
    _wsMessagesCount = 0;
    _wsDirty = false;
    _wsBufferTrimmed = false;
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

