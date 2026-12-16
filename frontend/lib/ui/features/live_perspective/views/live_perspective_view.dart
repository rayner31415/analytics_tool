import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/core_django_client.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';

import '../../../core/l10n/app_localizations.dart';
/// Page that connects to `analytics_fastapi` via WebSocket (`/ws/perspective`)
/// and streams query results into [PerspectiveViewerWidget].
class LivePerspectiveView extends StatefulWidget {
  const LivePerspectiveView({
    super.key,
    required this.authClient,
    this.wsBaseUrl = const String.fromEnvironment(
      'ANALYTICS_WS_URL',
      defaultValue: 'ws://localhost:8001',
    ),
  });

  final CoreDjangoClient authClient;
  final String wsBaseUrl;

  @override
  State<LivePerspectiveView> createState() => _LivePerspectiveViewState();
}

class _LivePerspectiveViewState extends State<LivePerspectiveView> {
  final TextEditingController _sqlController = TextEditingController(
    text: 'SELECT * FROM base_praca_programa_preco LIMIT 200;',
  );

  web.WebSocket? _socket;
  bool _connected = false;
  bool _loading = false;
  bool _sentInitialQuery = false;
  String? _statusMessage;
  String? _error;
  List<Map<String, Object?>> _rows = const [];
  final List<Map<String, Object?>> _pendingRows = [];

  @override
  void initState() {
    super.initState();
    if (widget.authClient.isAuthenticated) {
      _connect();
    }
  }

  @override
  void dispose() {
    _disconnect();
    _sqlController.dispose();
    super.dispose();
  }

  void _connect() {
    final token = widget.authClient.accessToken;
    if (token == null || token.isEmpty) {
      setState(() {
        _error = 'Faça login primeiro para conectar via WebSocket.';
      });
      return;
    }

    _disconnect();
    setState(() {
      _error = null;
      _statusMessage = 'Conectando...';
    });

    final encodedToken = Uri.encodeQueryComponent(token);
    final uri = '${widget.wsBaseUrl}/ws/perspective?token=$encodedToken';
    final ws = web.WebSocket(uri);
    _socket = ws;
    _sentInitialQuery = false;

    ws.onOpen.listen((_) {
      if (!mounted) return;
      setState(() {
        _connected = true;
        _statusMessage = 'Conectado';
      });
    });

    ws.onMessage.listen((web.MessageEvent event) {
      if (!mounted) return;
      final raw = event.data.dartify()?.toString();
      if (raw == null) return;

      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final type = decoded['type'] as String?;
        if (type == 'ready') {
          final defaultTable = decoded['default_table'] as String?;
          final tables = (decoded['tables'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList();
          if (defaultTable != null &&
              defaultTable.isNotEmpty &&
              !tables.contains('base_praca_programa_preco') &&
              _sqlController.text.contains('base_praca_programa_preco')) {
            _sqlController.text = 'SELECT * FROM $defaultTable LIMIT 200;';
          }
          setState(() {
            _statusMessage = defaultTable != null
                ? 'Sessão pronta (tabela padrão: $defaultTable)'
                : 'Sessão pronta';
          });
          if (!_sentInitialQuery) {
            _sentInitialQuery = true;
            _sendQuery();
          }
        } else if (type == 'data_start') {
          _pendingRows.clear();
          setState(() {
            _loading = true;
            _error = null;
            _statusMessage = 'Recebendo dados via WebSocket...';
          });
        } else if (type == 'data_chunk') {
          final chunk = (decoded['rows'] as List<dynamic>? ?? const [])
              .map((e) => (e as Map).cast<String, Object?>())
              .toList();
          _pendingRows.addAll(chunk);
          setState(() {
            _statusMessage = 'Recebendo dados (${_pendingRows.length} linhas)...';
          });
        } else if (type == 'data_end') {
          final total =
              (decoded['total_rows'] as num?)?.toInt() ?? _pendingRows.length;
          setState(() {
            _rows = List<Map<String, Object?>>.from(_pendingRows);
            _loading = false;
            _statusMessage = 'Conectado ($total linhas recebidas)';
          });
        } else if (type == 'data') {
          final rows = (decoded['rows'] as List<dynamic>? ?? const [])
              .map((e) => (e as Map).cast<String, Object?>())
              .toList();
          setState(() {
            _rows = rows;
            _loading = false;
            _statusMessage = 'Conectado (${rows.length} linhas recebidas)';
          });
        } else if (type == 'error') {
          setState(() {
            _error = decoded['detail']?.toString() ?? 'Erro no WebSocket.';
            _loading = false;
            _statusMessage = 'Conectado (erro na consulta)';
          });
        }
      } catch (e) {
        setState(() {
          _error = 'Erro ao processar mensagem WebSocket: $e';
          _loading = false;
        });
      }
    });

    ws.onError.listen((_) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _loading = false;
        _statusMessage = 'Erro de conexão';
        _error = 'Não foi possível conectar ao WebSocket em ${widget.wsBaseUrl}.';
      });
    });

    ws.onClose.listen((_) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _loading = false;
        _statusMessage = 'Desconectado';
      });
    });
  }

  void _disconnect() {
    _socket?.close();
    _socket = null;
    _connected = false;
  }

  void _sendQuery() {
    final ws = _socket;
    if (ws == null || !_connected) {
      _connect();
      return;
    }
    final sql = _sqlController.text.trim();
    if (sql.isEmpty) return;

    setState(() {
      _loading = true;
      _error = null;
    });
    ws.send(jsonEncode({'action': 'query', 'sql': sql}).toJS);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: AppTokens.pagePaddingWide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.tr('Perspective Live (WebSocket)'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      _statusMessage ??
                          'Conecte-se ao /ws/perspective para streaming em tempo real.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Chip(
                avatar: Icon(
                  Icons.circle,
                  size: 12,
                  color: _connected ? Colors.green : theme.colorScheme.error,
                ),
                label: Text(_connected ? 'Online' : 'Offline'),
              ),
              const SizedBox(width: AppTokens.space8),
              if (!_connected)
                FilledButton.icon(
                  onPressed: _connect,
                  icon: const Icon(Icons.bolt_rounded, size: 18),
                  label: Text(AppLocalizations.tr('Conectar')),
                )
              else
                OutlinedButton.icon(
                  onPressed: () {
                    _disconnect();
                    setState(() => _statusMessage = 'Desconectado');
                  },
                  icon: const Icon(Icons.link_off_rounded, size: 18),
                  label: Text(AppLocalizations.tr('Desconectar')),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: AppTokens.space8),
            Text(
              _error!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: AppTokens.space12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _sqlController,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.tr('Consulta SQL via WebSocket'),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _sendQuery(),
                ),
              ),
              const SizedBox(width: AppTokens.space8),
              FilledButton.icon(
                onPressed: _loading ? null : _sendQuery,
                icon: const Icon(Icons.send_rounded, size: 18),
                label: Text(AppLocalizations.tr('Enviar')),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space12),
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: _loading
                  ? const TableSkeleton()
                  : _rows.isEmpty
                      ? Center(
                          child: Text(
                            AppLocalizations.tr('Conecte-se e envie uma consulta para visualizar os dados.'),
                          ),
                        )
                      : PerspectiveViewerWidget(data: _rows),
            ),
          ),
        ],
      ),
    );
  }
}

