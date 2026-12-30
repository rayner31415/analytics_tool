import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/widgets/sql_editor.dart';
import 'etl_query_params_editor.dart';
import '../models/data_sync_job.dart';

Future<bool> showDataSyncJobModal(
  BuildContext context, {
  required CoreDjangoClient djangoClient,
  required AnalyticsFastApiClient fastapiClient,
  DataSyncJob? existing,
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (_) => _DataSyncJobModal(
      djangoClient: djangoClient,
      fastapiClient: fastapiClient,
      existing: existing,
    ),
  );
  return res == true;
}

class _DataSyncJobModal extends StatefulWidget {
  const _DataSyncJobModal({
    required this.djangoClient,
    required this.fastapiClient,
    this.existing,
  });

  final CoreDjangoClient djangoClient;
  final AnalyticsFastApiClient fastapiClient;
  final DataSyncJob? existing;

  @override
  State<_DataSyncJobModal> createState() => _DataSyncJobModalState();
}

class _DataSyncJobModalState extends State<_DataSyncJobModal> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _targetTableCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _databaseCtrl;
  late final TextEditingController _usernameCtrl;
  String _sourceQuery = '';
  final List<EtlQueryParam> _queryParams = [];
  final TextEditingController _secretCtrl = TextEditingController();

  late ExternalSourceType _sourceType;
  late int _frequencyMinutes;
  late bool _isActive;
  late bool _cascadeViews;
  late bool _cascadeAnalyses;
  String? _loadedServiceAccountEmail;
  bool _obscurePassword = true;
  bool _saving = false;
  String? _error;

  static const _frequencies = <({int mins, String label})>[
    (mins: 5, label: 'A cada 5 minutos'),
    (mins: 15, label: 'A cada 15 minutos'),
    (mins: 30, label: 'A cada 30 minutos'),
    (mins: 60, label: 'A cada 1 hora'),
    (mins: 360, label: 'A cada 6 horas'),
    (mins: 720, label: 'A cada 12 horas'),
    (mins: 1440, label: 'Diária (24 horas)'),
    (mins: 10080, label: 'Semanal (7 dias)'),
    (mins: 21600, label: 'Quinzenal (15 dias)'),
    (mins: 43200, label: 'Mensal (30 dias)'),
  ];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _sourceType = e?.sourceType ?? ExternalSourceType.bigquery;
    _frequencyMinutes = e?.frequencyMinutes ?? 60;
    _isActive = e?.isActive ?? true;
    _cascadeViews = e?.cascadeViews ?? true;
    _cascadeAnalyses = e?.cascadeAnalyses ?? true;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _targetTableCtrl = TextEditingController(text: e?.targetTable ?? '');
    _hostCtrl = TextEditingController(
      text: (e?.connectionConfig['host'] ?? '').toString(),
    );
    _portCtrl = TextEditingController(
      text: (e?.connectionConfig['port'] ?? '').toString(),
    );
    _databaseCtrl = TextEditingController(
      text: (e?.connectionConfig['database'] ?? '').toString(),
    );
    _usernameCtrl = TextEditingController(
      text: (e?.connectionConfig['username'] ?? '').toString(),
    );
    _sourceQuery = e?.sourceQuery ?? '';
    final rawParams = e?.connectionConfig['query_params'];
    if (rawParams is List) {
      for (final item in rawParams) {
        if (item is Map) {
          _queryParams.add(EtlQueryParam.fromJson(item));
        }
      }
    }
    final existingSaEmail =
        (e?.connectionConfig['service_account_email'] ?? '').toString();
    if (existingSaEmail.isNotEmpty) {
      _loadedServiceAccountEmail = existingSaEmail;
    }
  }

  void _pickBigQueryJsonFile() {
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = '.json,application/json';
    input.onChange.listen((_) async {
      final files = input.files;
      if (files == null || files.length == 0) return;
      final file = files.item(0);
      if (file == null) return;
      try {
        final jsText = await file.text().toDart;
        final raw = jsText.toDart.trim();
        final decoded = jsonDecode(raw);
        if (decoded is! Map ||
            decoded['type'] != 'service_account' ||
            decoded['client_email'] == null ||
            decoded['private_key'] == null) {
          if (mounted) {
            setState(
              () => _error = context.t(
                'JSON inválido: o arquivo deve ser uma Conta de Serviço GCP ("type": "service_account").',
              ),
            );
          }
          return;
        }
        if (!mounted) return;
        setState(() {
          _secretCtrl.text = raw;
          _loadedServiceAccountEmail = decoded['client_email'].toString();
          final projectId = (decoded['project_id'] ?? '').toString();
          if (projectId.isNotEmpty && _hostCtrl.text.trim().isEmpty) {
            _hostCtrl.text = projectId;
          }
          _error = null;
        });
      } catch (e) {
        if (mounted) {
          setState(
            () => _error =
                '${context.t('Erro ao ler arquivo JSON')}: ${AppMessaging.extractMessage(e)}',
          );
        }
      }
    });
    input.click();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _targetTableCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _databaseCtrl.dispose();
    _usernameCtrl.dispose();
    _secretCtrl.dispose();
    super.dispose();
  }

  String _defaultPortHint(ExternalSourceType type) {
    switch (type) {
      case ExternalSourceType.oracle:
        return '1521';
      case ExternalSourceType.sqlserver:
        return '1433';
      case ExternalSourceType.postgres:
        return '5432';
      case ExternalSourceType.mysql:
        return '3306';
      case ExternalSourceType.bigquery:
      case ExternalSourceType.demoCsv:
        return '';
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final payload = <String, Object?>{
      'name': _nameCtrl.text.trim(),
      'source_type': _sourceType.apiValue,
      'target_table': _targetTableCtrl.text.trim(),
      'source_query': _sourceQuery.trim(),
      'connection_config': {
        'host': _hostCtrl.text.trim(),
        if (_sourceType != ExternalSourceType.bigquery &&
            _sourceType != ExternalSourceType.demoCsv &&
            _portCtrl.text.trim().isNotEmpty)
          'port': _portCtrl.text.trim(),
        'database': _databaseCtrl.text.trim(),
        if (_sourceType != ExternalSourceType.bigquery &&
            _sourceType != ExternalSourceType.demoCsv &&
            _usernameCtrl.text.trim().isNotEmpty)
          'username': _usernameCtrl.text.trim(),
        if (_queryParams.any((p) => p.name.trim().isNotEmpty))
          'query_params': _queryParams
              .where((p) => p.name.trim().isNotEmpty)
              .map((p) => p.toJson())
              .toList(),
      },
      if (_secretCtrl.text.trim().isNotEmpty)
        'auth_secret': _secretCtrl.text.trim(),
      'frequency_minutes': _frequencyMinutes,
      'is_active': _isActive,
      'cascade_views': _cascadeViews,
      'cascade_analyses': _cascadeAnalyses,
    };

    try {
      final saved = widget.existing != null
          ? await widget.djangoClient.updateDataSyncJob(
              widget.existing!.id,
              payload,
            )
          : await widget.djangoClient.createDataSyncJob(payload);
      final job = DataSyncJob.fromJson(saved);
      await widget.fastapiClient
          .registerDataSyncJob(job.toFastApiPayload())
          .catchError((_) => <String, Object?>{});
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error =
            '${context.t('Erro ao salvar carga')}: ${AppMessaging.extractMessage(e)}',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isEdit = widget.existing != null;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SizedBox(
        width: 720,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
                      color: _sourceType.color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(_sourceType.icon, color: _sourceType.color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEdit
                              ? context.t('Editar Carga Agendada')
                              : context.t('Nova Carga Externa → DuckDB'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          context.t(
                            'Configure banco de origem, frequência e atualização em cascata.',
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
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: AppDropdownMenu<ExternalSourceType>(
                              initialSelection: _sourceType,
                              labelText: context.t('Banco de Origem'),
                              entries: [
                                for (final s in ExternalSourceType.values)
                                  DropdownMenuEntry(
                                    value: s,
                                    label: context.t(s.label),
                                    leadingIcon: Icon(
                                      s.icon,
                                      size: 17,
                                      color: s.color,
                                    ),
                                  ),
                              ],
                              onSelected: (v) {
                                if (v != null) setState(() => _sourceType = v);
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: AppDropdownMenu<int>(
                              initialSelection: _frequencyMinutes,
                              labelText: context.t('Frequência de Atualização'),
                              entries: [
                                for (final f in _frequencies)
                                  DropdownMenuEntry(
                                    value: f.mins,
                                    label: context.t(f.label),
                                  ),
                              ],
                              onSelected: (v) {
                                if (v != null) {
                                  setState(() => _frequencyMinutes = v);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _nameCtrl,
                              decoration: InputDecoration(
                                labelText: context.t('Nome da Carga'),
                                hintText: context.t('Ex: Vendas BigQuery Diária'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? context.t('Informe o nome.')
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _targetTableCtrl,
                              decoration: InputDecoration(
                                labelText: context.t('Tabela Destino (DuckDB)'),
                                hintText: 'Ex: retail_price',
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? context.t('Informe a tabela destino.')
                                  : null,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              controller: _hostCtrl,
                              decoration: InputDecoration(
                                labelText:
                                    _sourceType == ExternalSourceType.bigquery
                                        ? context.t('Project ID / Endpoint')
                                        : context.t('Host / Servidor'),
                                hintText:
                                    _sourceType == ExternalSourceType.bigquery
                                        ? 'my-gcp-project'
                                        : 'db.empresa.internal',
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          if (_sourceType != ExternalSourceType.bigquery &&
                              _sourceType != ExternalSourceType.demoCsv) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 1,
                              child: TextFormField(
                                controller: _portCtrl,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: context.t('Porta'),
                                  hintText: _defaultPortHint(_sourceType),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _databaseCtrl,
                              decoration: InputDecoration(
                                labelText:
                                    _sourceType == ExternalSourceType.bigquery
                                        ? context.t('Dataset')
                                        : context.t('Database / Schema'),
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_sourceType == ExternalSourceType.bigquery) ...[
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
                                    Icons.key_rounded,
                                    size: 18,
                                    color: _sourceType.color,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      context.t(
                                        'Conta de Serviço BigQuery (JSON)',
                                      ),
                                      style: theme.textTheme.labelLarge?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _pickBigQueryJsonFile,
                                    icon: const Icon(
                                      Icons.upload_file_rounded,
                                      size: 16,
                                    ),
                                    label: Text(context.t('Carregar .json')),
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ),
                                ],
                              ),
                              if (_loadedServiceAccountEmail != null) ...[
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.verified_rounded,
                                      size: 15,
                                      color: Color(0xFF10B981),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        '${context.t('Conta vinculada')}: $_loadedServiceAccountEmail',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: const Color(0xFF10B981),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 8),
                              TextFormField(
                                controller: _secretCtrl,
                                maxLines: 3,
                                decoration: InputDecoration(
                                  labelText: (isEdit && widget.existing!.hasSecret)
                                      ? context.t(
                                          'Cole outro JSON apenas para substituir a chave atual',
                                        )
                                      : context.t(
                                          'Ou cole o conteúdo JSON da Conta de Serviço (write-only)',
                                        ),
                                  hintText:
                                      '{"type": "service_account", "project_id": "...", "client_email": "...", "private_key": "..."}',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else if (_sourceType != ExternalSourceType.demoCsv) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color:
                                  scheme.outlineVariant.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.lock_outline_rounded,
                                    size: 17,
                                    color: _sourceType.color,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${context.t('Credenciais de Conexão')} (${context.t(_sourceType.label)})',
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (isEdit && widget.existing!.hasSecret)
                                    Text(
                                      context.t('Senha salva'),
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        color: const Color(0xFF10B981),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _usernameCtrl,
                                      decoration: InputDecoration(
                                        labelText: context.t('Usuário (User)'),
                                        hintText: 'Ex: etl_readonly',
                                        prefixIcon: const Icon(
                                          Icons.person_outline_rounded,
                                          size: 18,
                                        ),
                                        border: const OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _secretCtrl,
                                      obscureText: _obscurePassword,
                                      decoration: InputDecoration(
                                        labelText:
                                            (isEdit && widget.existing!.hasSecret)
                                                ? context.t(
                                                    'Nova Senha (vazio p/ manter)',
                                                  )
                                                : context.t('Senha (Password)'),
                                        prefixIcon: const Icon(
                                          Icons.password_rounded,
                                          size: 18,
                                        ),
                                        suffixIcon: IconButton(
                                          tooltip: _obscurePassword
                                              ? context.t('Mostrar senha')
                                              : context.t('Ocultar senha'),
                                          onPressed: () => setState(
                                            () => _obscurePassword =
                                                !_obscurePassword,
                                          ),
                                          icon: Icon(
                                            _obscurePassword
                                                ? Icons.visibility_outlined
                                                : Icons.visibility_off_outlined,
                                            size: 18,
                                          ),
                                        ),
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
                      ],
                      const SizedBox(height: 12),
                      Container(
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.outlineVariant.withValues(alpha: 0.45),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.code_rounded,
                                    size: 17,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      context.t(
                                        'Consulta SQL na origem (opcional)',
                                      ),
                                      style: theme.textTheme.labelLarge?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    'SQL (CodeMirror)',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Divider(height: 1),
                            SizedBox(
                              height: 170,
                              child: SqlEditor(
                                value: _sourceQuery,
                                language: 'sql',
                                onChanged: (v) => _sourceQuery = v,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      EtlQueryParamsEditor(
                        params: _queryParams,
                        sourceType: _sourceType.apiValue,
                        onChanged: () => setState(() {}),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.outlineVariant.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          children: [
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                context.t('Cascatear Views & Materialized Views'),
                              ),
                              subtitle: Text(
                                context.t(
                                  'Recalcula automaticamente todas as MVs e Views dependentes em ordem topológica.',
                                ),
                              ),
                              value: _cascadeViews,
                              onChanged: (v) =>
                                  setState(() => _cascadeViews = v),
                            ),
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                context.t(
                                  'Cascatear Análises (Inflação & Estatística)',
                                ),
                              ),
                              subtitle: Text(
                                context.t(
                                  'Reexecuta análises salvas que dependem desta tabela ou de suas MVs.',
                                ),
                              ),
                              value: _cascadeAnalyses,
                              onChanged: (v) =>
                                  setState(() => _cascadeAnalyses = v),
                            ),
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(context.t('Agendamento ativo')),
                              value: _isActive,
                              onChanged: (v) => setState(() => _isActive = v),
                            ),
                          ],
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _error!,
                          style: TextStyle(color: scheme.error, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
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
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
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
                          : context.t('Agendar Carga'),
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

