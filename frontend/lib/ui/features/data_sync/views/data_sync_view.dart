import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';
import '../../../core/theme/app_tokens.dart';
import '../models/data_sync_job.dart';
import '../widgets/data_sync_job_modal.dart';

/// Admin-only ETL & Scheduled Cascade Refresh page managing external DB loads
/// (BigQuery, Oracle, SQL Server, PostgreSQL, MySQL, CSV) into DuckDB.
class DataSyncView extends StatefulWidget {
  const DataSyncView({super.key, required this.authClient});

  final CoreDjangoClient authClient;

  @override
  State<DataSyncView> createState() => _DataSyncViewState();
}

class _DataSyncViewState extends State<DataSyncView> {
  late final AnalyticsFastApiClient _fastapi;
  List<DataSyncJob> _jobs = const [];
  Map<String, Object?> _schedulerStatus = const {};
  final Set<int> _runningJobIds = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fastapi = AnalyticsFastApiClient(authClient: widget.authClient);
    if (widget.authClient.isAuthenticated && widget.authClient.isAdmin) {
      _loadAll();
    } else {
      _loading = false;
    }
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.authClient.listDataSyncJobs(),
        _fastapi.getDataSyncStatus().catchError((_) => <String, Object?>{}),
      ]);
      if (!mounted) return;
      final jobs = (results[0] as List<Map<String, Object?>>)
          .map(DataSyncJob.fromJson)
          .toList();
      setState(() {
        _jobs = jobs;
        _schedulerStatus = results[1] as Map<String, Object?>;
      });
      // Ensure FastAPI scheduler knows about persisted active jobs
      for (final j in jobs) {
        _fastapi
            .registerDataSyncJob(j.toFastApiPayload())
            .catchError((_) => <String, Object?>{});
      }
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error =
            '${context.t('Erro ao carregar cargas')}: ${AppMessaging.extractMessage(e)}',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openModal({DataSyncJob? existing}) async {
    final saved = await showDataSyncJobModal(
      context,
      djangoClient: widget.authClient,
      fastapiClient: _fastapi,
      existing: existing,
    );
    if (saved && mounted) {
      await _loadAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              existing != null
                  ? context.t('Carga atualizada no agendador!')
                  : context.t('Nova carga agendada com sucesso!'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _toggleActive(DataSyncJob job, bool active) async {
    try {
      final updated = await widget.authClient.updateDataSyncJob(job.id, {
        'is_active': active,
      });
      final next = DataSyncJob.fromJson(updated);
      await _fastapi
          .registerDataSyncJob(next.toFastApiPayload())
          .catchError((_) => <String, Object?>{});
      await _loadAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${context.t('Erro ao alterar status')}: ${AppMessaging.extractMessage(e)}',
            ),
          ),
        );
      }
    }
  }

  Future<void> _deleteJob(DataSyncJob job) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${ctx.t('Excluir carga')} "${job.name}"?'),
        content: Text(
          ctx.t(
            'O agendamento e o histórico de execuções serão removidos. A tabela no DuckDB não será apagada.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.t('Cancelar')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.t('Excluir')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.authClient.deleteDataSyncJob(job.id);
    await _fastapi.unregisterDataSyncJob(job.id).catchError((_) {});
    await _loadAll();
  }

  Future<void> _runNow(DataSyncJob job) async {
    setState(() => _runningJobIds.add(job.id));
    try {
      final res = await _fastapi.runDataSyncJob(job.toFastApiPayload());
      final mvs = (res['cascaded_mvs'] as List? ?? const [])
          .map((e) => e.toString())
          .toList();
      final views = (res['cascaded_views'] as List? ?? const [])
          .map((e) => e.toString())
          .toList();
      final analyses = (res['cascaded_analyses'] as List? ?? const [])
          .map((e) => e.toString())
          .toList();
      final errors = (res['cascade_errors'] as List? ?? const [])
          .map((e) => e.toString())
          .toList();

      await widget.authClient.recordDataSyncRun(job.id, {
        'status': errors.isEmpty ? 'success' : 'error',
        'rows_loaded': res['rows_loaded'] ?? 0,
        'duration_ms': res['duration_ms'] ?? 0.0,
        'cascaded_mvs': mvs,
        'cascaded_views': views,
        'cascaded_analyses': analyses,
        'error_message': errors.join('; '),
      });

      await _loadAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '"${job.targetTable}" ${context.t('atualizada')} (${res['rows_loaded']} ${context.t('linhas')}) • ${context.t('Cascata')}: ${mvs.length} MVs, ${views.length} Views, ${analyses.length} ${context.t('Análises')}.',
            ),
          ),
        );
      }
    } catch (e) {
      await widget.authClient
          .recordDataSyncRun(job.id, {
            'status': 'error',
            'error_message': AppMessaging.extractMessage(e),
          })
          .catchError((_) => <String, Object?>{});
      await _loadAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${context.t('Falha na carga')} "${job.name}": ${AppMessaging.extractMessage(e)}',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _runningJobIds.remove(job.id));
    }
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '—';
    final l = dt.toLocal();
    return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')} '
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (!widget.authClient.isAdmin) {
      return Center(
        child: Text(
          context.t(
            'Acesso restrito a administradores para gerenciar cargas agendadas.',
          ),
        ),
      );
    }

    final schedulerRunning = _schedulerStatus['running'] == true;
    final activeCount = _jobs.where((j) => j.isActive).length;

    return Padding(
      padding: AppTokens.pagePaddingWide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      scheme.primary.withValues(alpha: 0.25),
                      scheme.tertiary.withValues(alpha: 0.18),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.sync_rounded, color: scheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          context.t('Orquestrador de Cargas & Cascata (ETL)'),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: (schedulerRunning
                                    ? Colors.green
                                    : Colors.orange)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            schedulerRunning
                                ? '${context.t('AGENDADOR ATIVO')} ($activeCount/$_jobsLength)'
                                : context.t('AGENDADOR STAND-BY'),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: schedulerRunning
                                  ? Colors.green
                                  : Colors.orange,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      context.t(
                        'Agende atualizações periódicas de BigQuery, Oracle, SQL Server, Postgres ou MySQL para o DuckDB com cascata automática em Views, MVs e Análises.',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.t('Atualizar'),
                onPressed: _loading ? null : _loadAll,
                icon: const Icon(Icons.refresh_rounded),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                onPressed: () => _openModal(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(context.t('Nova Carga')),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: 14),
          Expanded(
            child: _loading
                ? const CardGridSkeleton(
                    itemCount: 6,
                    minCardWidth: 280,
                    cardHeight: 150,
                  )
                : _jobs.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.cloud_sync_rounded,
                              size: 56,
                              color: scheme.onSurfaceVariant.withValues(
                                alpha: 0.45,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              context.t('Nenhuma carga agendada ainda.'),
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              context.t(
                                'Cadastre uma fonte externa (BigQuery, Oracle, SQL Server, etc.) e defina a frequência de atualização.',
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: () => _openModal(),
                              icon: const Icon(Icons.add_rounded),
                              label: Text(context.t('Criar Primeira Carga')),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: _jobs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final job = _jobs[index];
                          final isRunning = _runningJobIds.contains(job.id);
                          final statusColor = switch (job.lastStatus) {
                            'success' => const Color(0xFF10B981),
                            'error' => const Color(0xFFEF4444),
                            _ => const Color(0xFF64748B),
                          };

                          return Card(
                            clipBehavior: Clip.antiAlias,
                            child: ExpansionTile(
                              tilePadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              leading: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: job.sourceType.color.withValues(
                                    alpha: 0.16,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  job.sourceType.icon,
                                  color: job.sourceType.color,
                                ),
                              ),
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      job.name,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Chip(
                                    label: Text(context.t(job.sourceType.label)),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  const SizedBox(width: 6),
                                  Chip(
                                    avatar: const Icon(
                                      Icons.schedule_rounded,
                                      size: 14,
                                    ),
                                    label: Text(job.frequencyLabel),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: statusColor.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      job.lastStatus.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: statusColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '${context.t('Destino DuckDB')}: ${job.targetTable} • ${context.t('Última carga')}: ${_formatDate(job.lastRunAt)} (${job.lastRowsLoaded} ${context.t('linhas')}) • ${context.t('Próxima')}: ${_formatDate(job.nextRunAt)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FilledButton.tonalIcon(
                                    onPressed: isRunning
                                        ? null
                                        : () => _runNow(job),
                                    icon: isRunning
                                        ? const SizedBox(
                                            width: 15,
                                            height: 15,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.play_arrow_rounded,
                                            size: 18,
                                          ),
                                    label: Text(
                                      isRunning
                                          ? context.t('Executando...')
                                          : context.t('Executar'),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Switch(
                                    value: job.isActive,
                                    onChanged: (v) => _toggleActive(job, v),
                                  ),
                                  IconButton(
                                    tooltip: context.t('Editar'),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                    ),
                                    onPressed: () => _openModal(existing: job),
                                  ),
                                  IconButton(
                                    tooltip: context.t('Excluir'),
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 18,
                                    ),
                                    onPressed: () => _deleteJob(job),
                                  ),
                                ],
                              ),
                              children: [
                                const Divider(height: 1),
                                Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          Chip(
                                            avatar: Icon(
                                              job.cascadeViews
                                                  ? Icons.check_circle_rounded
                                                  : Icons.cancel_outlined,
                                              size: 15,
                                            ),
                                            label: Text(
                                              context.t('Cascata Views & MVs'),
                                            ),
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                          Chip(
                                            avatar: Icon(
                                              job.cascadeAnalyses
                                                  ? Icons.check_circle_rounded
                                                  : Icons.cancel_outlined,
                                              size: 15,
                                            ),
                                            label: Text(
                                              context.t(
                                                'Cascata Inflação & Estatística',
                                              ),
                                            ),
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        context.t(
                                          'Histórico de Execuções & Cascata',
                                        ),
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      if (job.recentLogs.isEmpty)
                                        Text(
                                          context.t(
                                            'Nenhuma execução registrada ainda. Clique em "Executar" para rodar agora.',
                                          ),
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        )
                                      else
                                        for (final log in job.recentLogs)
                                          ListTile(
                                            dense: true,
                                            contentPadding: EdgeInsets.zero,
                                            leading: Icon(
                                              log.status == 'success'
                                                  ? Icons.check_circle_rounded
                                                  : Icons.error_rounded,
                                              size: 18,
                                              color: log.status == 'success'
                                                  ? const Color(0xFF10B981)
                                                  : const Color(0xFFEF4444),
                                            ),
                                            title: Text(
                                              '${_formatDate(log.startedAt)} • ${log.rowsLoaded} ${context.t('linhas')} • ${log.durationMs.toStringAsFixed(0)} ms',
                                            ),
                                            subtitle: Text(
                                              log.errorMessage.isNotEmpty
                                                  ? '${context.t('Erro')}: ${log.errorMessage}'
                                                  : 'MVs: ${log.cascadedMvs.isEmpty ? context.t('nenhuma') : log.cascadedMvs.join(', ')} • '
                                                      'Views: ${log.cascadedViews.isEmpty ? context.t('nenhuma') : log.cascadedViews.join(', ')} • '
                                                      '${context.t('Análises')}: ${log.cascadedAnalyses.isEmpty ? context.t('nenhuma') : log.cascadedAnalyses.join(', ')}',
                                            ),
                                          ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  int get _jobsLength => _jobs.length;
}

