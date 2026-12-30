import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/messaging/app_messaging.dart';
import '../models/api_endpoint_source.dart';

/// Opens a modal dialog to create or edit an [ApiEndpointSource] (GET or WebSocket)
/// with server-side SSRF validation, write-only secret support, and live test.
Future<bool> showApiEndpointModal(
  BuildContext context, {
  required CoreDjangoClient authClient,
  ApiEndpointSource? existing,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _ApiEndpointModal(
      authClient: authClient,
      existing: existing,
    ),
  );
  return result == true;
}

class _ApiEndpointModal extends StatefulWidget {
  const _ApiEndpointModal({
    required this.authClient,
    this.existing,
  });

  final CoreDjangoClient authClient;
  final ApiEndpointSource? existing;

  @override
  State<_ApiEndpointModal> createState() => _ApiEndpointModalState();
}

class _ApiEndpointModalState extends State<_ApiEndpointModal> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _authHeaderCtrl;
  final TextEditingController _authSecretCtrl = TextEditingController();
  late final TextEditingController _dataPathCtrl;
  late final TextEditingController _maxRowsCtrl;
  late final TextEditingController _headersJsonCtrl;
  late final TextEditingController _paramsJsonCtrl;
  late final TextEditingController _wsSubCtrl;

  late ApiEndpointType _endpointType;
  late ApiAuthType _authType;
  bool _obscureSecret = true;
  bool _saving = false;
  bool _testing = false;
  String? _feedback;
  bool _feedbackIsError = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _endpointType = e?.endpointType ?? ApiEndpointType.get;
    _authType = e?.authType ?? ApiAuthType.none;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _urlCtrl = TextEditingController(text: e?.url ?? '');
    _authHeaderCtrl = TextEditingController(
      text: e?.authHeaderName ?? 'X-API-Key',
    );
    _dataPathCtrl = TextEditingController(text: e?.dataPath ?? '');
    _maxRowsCtrl = TextEditingController(text: '${e?.maxRows ?? 2000}');
    _headersJsonCtrl = TextEditingController(
      text: (e != null && e.customHeaders.isNotEmpty)
          ? jsonEncode(e.customHeaders)
          : '',
    );
    _paramsJsonCtrl = TextEditingController(
      text: (e != null && e.queryParams.isNotEmpty)
          ? jsonEncode(e.queryParams)
          : '',
    );
    _wsSubCtrl = TextEditingController(text: e?.wsSubscribeMessage ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _urlCtrl.dispose();
    _authHeaderCtrl.dispose();
    _authSecretCtrl.dispose();
    _dataPathCtrl.dispose();
    _maxRowsCtrl.dispose();
    _headersJsonCtrl.dispose();
    _paramsJsonCtrl.dispose();
    _wsSubCtrl.dispose();
    super.dispose();
  }

  Map<String, Object?>? _parseOptionalJsonMap(String raw, String fieldLabel) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const {};
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        return decoded.cast<String, Object?>();
      }
      setState(() {
        _feedback =
            '$fieldLabel ${context.t('deve ser um objeto JSON (ex: {"chave": "valor"}).')}';
        _feedbackIsError = true;
      });
      return null;
    } catch (_) {
      setState(() {
        _feedback = '$fieldLabel ${context.t('contém JSON inválido.')}';
        _feedbackIsError = true;
      });
      return null;
    }
  }

  Map<String, Object?>? _buildPayload() {
    if (!_formKey.currentState!.validate()) return null;
    final headers = _parseOptionalJsonMap(_headersJsonCtrl.text, 'Headers');
    if (headers == null) return null;
    final params = _parseOptionalJsonMap(_paramsJsonCtrl.text, 'Query Params');
    if (params == null) return null;

    final maxRows = int.tryParse(_maxRowsCtrl.text.trim()) ?? 2000;
    return {
      'name': _nameCtrl.text.trim(),
      'description': _descCtrl.text.trim(),
      'url': _urlCtrl.text.trim(),
      'endpoint_type': _endpointType.apiValue,
      'auth_type': _endpointType == ApiEndpointType.get
          ? _authType.apiValue
          : ApiAuthType.none.apiValue,
      'auth_header_name': _authHeaderCtrl.text.trim().isEmpty
          ? 'Authorization'
          : _authHeaderCtrl.text.trim(),
      if (_authSecretCtrl.text.trim().isNotEmpty)
        'auth_secret': _authSecretCtrl.text.trim(),
      'custom_headers': headers,
      'query_params': params,
      'data_path': _dataPathCtrl.text.trim(),
      'ws_subscribe_message': _wsSubCtrl.text.trim(),
      'max_rows': maxRows.clamp(1, 10000),
    };
  }

  Future<void> _testEndpoint() async {
    final payload = _buildPayload();
    if (payload == null) return;
    setState(() {
      _testing = true;
      _feedback = null;
    });
    try {
      final res = await widget.authClient.testApiEndpoint(payload);
      if (!mounted) return;
      if (_endpointType == ApiEndpointType.websocket) {
        setState(() {
          _feedback = context.t('URL WebSocket validada pela política anti-SSRF!');
          _feedbackIsError = false;
        });
      } else {
        final count = res['row_count'] ?? 0;
        final status = res['status_code'] ?? 200;
        setState(() {
          _feedback =
              '${context.t('Conexão OK')} (HTTP $status) • $count ${context.t('registros encontrados.')}';
          _feedbackIsError = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _feedback = '${context.t('Falha no teste')}: $e';
        _feedbackIsError = true;
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    final payload = _buildPayload();
    if (payload == null) return;
    setState(() {
      _saving = true;
      _feedback = null;
    });
    try {
      if (widget.existing != null) {
        await widget.authClient.updateApiEndpoint(widget.existing!.id, payload);
      } else {
        await widget.authClient.createApiEndpoint(payload);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _feedback =
            '${context.t('Erro ao salvar endpoint')}: ${AppMessaging.extractMessage(e)}';
        _feedbackIsError = true;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isEdit = widget.existing != null;
    final isWs = _endpointType == ApiEndpointType.websocket;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SizedBox(
        width: 640,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 14, 14),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                border: Border(
                  bottom: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.api_rounded, color: scheme.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEdit
                              ? context.t('Editar Endpoint de API')
                              : context.t('Cadastrar Endpoint de API'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          context.t(
                            'Proteção anti-SSRF ativa • Credenciais armazenadas apenas no servidor.',
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),

            // Form body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Protocol selector (GET vs WebSocket)
                      SegmentedButton<ApiEndpointType>(
                        segments: [
                          ButtonSegment(
                            value: ApiEndpointType.get,
                            icon: const Icon(Icons.http_rounded, size: 18),
                            label: Text(context.t('HTTP GET (Proxy Seguro)')),
                          ),
                          ButtonSegment(
                            value: ApiEndpointType.websocket,
                            icon: const Icon(Icons.bolt_rounded, size: 18),
                            label: Text(context.t('WebSocket (Tempo Real)')),
                          ),
                        ],
                        selected: {_endpointType},
                        onSelectionChanged: (s) =>
                            setState(() => _endpointType = s.first),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _nameCtrl,
                              decoration: InputDecoration(
                                labelText: context.t('Nome da Fonte'),
                                hintText: context.t(
                                  'Ex: Cotações Cripto / API Vendas',
                                ),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? context.t('Informe o nome.')
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 150,
                            child: TextFormField(
                              controller: _maxRowsCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: context.t('Máx. linhas'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _urlCtrl,
                        decoration: InputDecoration(
                          labelText: isWs
                              ? context.t('URL WebSocket (wss://...)')
                              : context.t('URL do Endpoint (https://...)'),
                          hintText: isWs
                              ? 'wss://stream.binance.com:9443/ws/btcusdt@trade'
                              : 'https://jsonplaceholder.typicode.com/posts',
                          prefixIcon: Icon(
                            isWs ? Icons.bolt_rounded : Icons.link_rounded,
                            size: 18,
                          ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        validator: (v) {
                          final val = (v ?? '').trim();
                          if (val.isEmpty) return context.t('Informe a URL.');
                          if (isWs &&
                              !val.startsWith('ws://') &&
                              !val.startsWith('wss://')) {
                            return context.t(
                              'URL WebSocket deve iniciar com ws:// ou wss://',
                            );
                          }
                          if (!isWs &&
                              !val.startsWith('http://') &&
                              !val.startsWith('https://')) {
                            return context.t(
                              'URL GET deve iniciar com http:// ou https://',
                            );
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _dataPathCtrl,
                              decoration: InputDecoration(
                                labelText: context.t('Caminho JSON (opcional)'),
                                hintText: 'Ex: data.items / results',
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _descCtrl,
                              decoration: InputDecoration(
                                labelText: context.t('Descrição (opcional)'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Security / Authentication section (for GET)
                      if (!isWs) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: scheme.outlineVariant.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.shield_outlined,
                                    size: 17,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    context.t(
                                      'Autenticação & Segurança (Proxy Server-Side)',
                                    ),
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              AppDropdownMenu<ApiAuthType>(
                                initialSelection: _authType,
                                labelText: context.t('Tipo de Autenticação'),
                                entries: [
                                  for (final t in ApiAuthType.values)
                                    DropdownMenuEntry(
                                      value: t,
                                      label: context.t(t.label),
                                    ),
                                ],
                                onSelected: (v) => setState(
                                  () => _authType = v ?? ApiAuthType.none,
                                ),
                              ),
                              if (_authType != ApiAuthType.none) ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    if (_authType == ApiAuthType.apiKey) ...[
                                      SizedBox(
                                        width: 170,
                                        child: TextFormField(
                                          controller: _authHeaderCtrl,
                                          decoration: const InputDecoration(
                                            labelText: 'Header',
                                            hintText: 'X-API-Key',
                                            border: OutlineInputBorder(),
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    Expanded(
                                      child: TextFormField(
                                        controller: _authSecretCtrl,
                                        obscureText: _obscureSecret,
                                        decoration: InputDecoration(
                                          labelText: (isEdit &&
                                                  widget.existing!.hasSecret)
                                              ? context.t(
                                                  'Novo Token/Chave (deixe vazio p/ manter)',
                                                )
                                              : context.t(
                                                  'Token / Chave Secreta',
                                                ),
                                          border: const OutlineInputBorder(),
                                          isDense: true,
                                          suffixIcon: IconButton(
                                            icon: Icon(
                                              _obscureSecret
                                                  ? Icons.visibility_outlined
                                                  : Icons.visibility_off_outlined,
                                              size: 18,
                                            ),
                                            onPressed: () => setState(
                                              () => _obscureSecret = !_obscureSecret,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _headersJsonCtrl,
                                      decoration: InputDecoration(
                                        labelText:
                                            context.t('Headers JSON (opcional)'),
                                        hintText: '{"Accept-Language": "pt-BR"}',
                                        border: const OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _paramsJsonCtrl,
                                      decoration: InputDecoration(
                                        labelText: context.t(
                                          'Query Params JSON (opcional)',
                                        ),
                                        hintText: '{"limit": "100"}',
                                        border: const OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        TextFormField(
                          controller: _wsSubCtrl,
                          maxLines: 2,
                          decoration: InputDecoration(
                            labelText: context.t(
                              'Mensagem inicial de inscrição JSON (opcional)',
                            ),
                            hintText:
                                '{"method": "SUBSCRIBE", "params": ["btcusdt@trade"], "id": 1}',
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ],

                      if (_feedback != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: (_feedbackIsError
                                    ? scheme.errorContainer
                                    : scheme.primaryContainer)
                                .withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _feedback!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: _feedbackIsError
                                  ? scheme.onErrorContainer
                                  : scheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            // Footer actions
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                border: Border(
                  top: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
              ),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _testing || _saving ? null : _testEndpoint,
                    icon: _testing
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.verified_user_outlined, size: 17),
                    label: Text(context.t('Testar & Validar')),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text(context.t('Cancelar')),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_rounded, size: 18),
                    label: Text(
                      isEdit
                          ? context.t('Salvar Alterações')
                          : context.t('Cadastrar Endpoint'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

