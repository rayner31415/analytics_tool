import 'package:flutter/material.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../models/notebook_models.dart';
import '../../../core/messaging/app_messaging.dart';

/// Dialog for creating, managing, running, and inspecting logs of
/// scheduled notebook executions.
class NotebookSchedulesDialog extends StatefulWidget {
  const NotebookSchedulesDialog({
    super.key,
    required this.doc,
    required this.fastApiClient,
  });

  final NotebookDoc doc;
  final AnalyticsFastApiClient fastApiClient;

  @override
  State<NotebookSchedulesDialog> createState() =>
      _NotebookSchedulesDialogState();
}

class _NotebookSchedulesDialogState extends State<NotebookSchedulesDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _nameCtrl = TextEditingController();
  final _timeCtrl = TextEditingController(text: '08:00');
  final _freqCtrl = TextEditingController(text: '60');
  final _timeoutCtrl = TextEditingController(text: '60');

  String _scheduleType = 'interval'; // interval | daily
  bool _loading = true;
  bool _saving = false;
  String? _runningId;
  String? _error;
  List<Map<String, dynamic>> _schedules = [];
  List<Map<String, dynamic>> _runs = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _nameCtrl.text = 'Agendamento - ${widget.doc.title}';
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _nameCtrl.dispose();
    _timeCtrl.dispose();
    _freqCtrl.dispose();
    _timeoutCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.fastApiClient.listNotebookSchedules(
          notebookId: widget.doc.id.toString(),
        ),
        widget.fastApiClient.listNotebookScheduleRuns(limit: 50),
      ]);
      if (!mounted) return;
      setState(() {
        _schedules = results[0];
        _runs = results[1];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Erro ao carregar agendamentos: ${AppMessaging.extractMessage(e)}';
        _loading = false;
      });
    }
  }

  Future<void> _createSchedule() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Informe um nome para o agendamento.');
      return;
    }
    final freq = (int.tryParse(_freqCtrl.text.trim()) ?? 60).clamp(1, 10080);
    final timeout = (int.tryParse(_timeoutCtrl.text.trim()) ?? 60).clamp(5, 180);

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final cellsSnapshot = widget.doc.cells
          .map(
            (c) => {
              'cell_type': c.cellType,
              'source': c.source,
            },
          )
          .toList();
      await widget.fastApiClient.createNotebookSchedule({
        'name': name,
        'notebook_id': widget.doc.id.toString(),
        'notebook_title': widget.doc.title,
        'kernel': widget.doc.kernel,
        'cells': cellsSnapshot,
        'schedule_type': _scheduleType,
        'frequency_minutes': freq,
        'time_of_day': _scheduleType == 'daily' ? _timeCtrl.text.trim() : null,
        'timeout_seconds': timeout,
        'is_active': true,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.t('Agendamento criado com sucesso!'))),
      );
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Falha ao criar agendamento: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleSchedule(String id) async {
    try {
      await widget.fastApiClient.toggleNotebookSchedule(id);
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao alterar status: ${AppMessaging.extractMessage(e)}');
    }
  }

  Future<void> _runNow(String id) async {
    setState(() {
      _runningId = id;
      _error = null;
    });
    try {
      final res = await widget.fastApiClient.runNotebookScheduleNow(id);
      if (!mounted) return;
      final status = res['status']?.toString() ?? 'unknown';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Execução manual finalizada ($status) • registrada na auditoria.',
          ),
        ),
      );
      await _loadData();
      _tabController.animateTo(1);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Falha na execução: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _runningId = null);
    }
  }

  Future<void> _deleteSchedule(String id) async {
    try {
      await widget.fastApiClient.deleteNotebookSchedule(id);
      await _loadData();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Erro ao remover: ${AppMessaging.extractMessage(e)}');
    }
  }

  String _fmtDate(Object? raw) {
    final s = raw?.toString() ?? '';
    if (s.isEmpty) return '—';
    final dt = DateTime.tryParse(s)?.toLocal();
    if (dt == null) return s;
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    return '$dd/$mm $hh:$mi';
  }

  Color _statusColor(String status, ColorScheme cs) {
    switch (status) {
      case 'success':
        return Colors.green;
      case 'blocked':
        return Colors.deepOrange;
      case 'error':
        return cs.error;
      case 'skipped':
        return Colors.amber;
      default:
        return cs.outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.schedule_rounded, color: cs.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t('Execução Agendada de Notebooks'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${widget.doc.title} (${widget.doc.kernel.toUpperCase()}) • Logs enviados para a Auditoria',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: context.t('Atualizar'),
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                    onPressed: _loadData,
                  ),
                  IconButton(
                    tooltip: context.t('Fechar'),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TabBar(
                controller: _tabController,
                tabs: [
                  Tab(
                    icon: const Icon(Icons.event_repeat_rounded, size: 17),
                    text: 'Agendamentos (${_schedules.length})',
                  ),
                  Tab(
                    icon: const Icon(Icons.history_rounded, size: 17),
                    text: 'Histórico (${_runs.length})',
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.errorContainer,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onErrorContainer,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Expanded(
                child: _loading
                    ? const ListSkeleton()
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildSchedulesTab(theme, cs),
                          _buildRunsTab(theme, cs),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSchedulesTab(ThemeData theme, ColorScheme cs) {
    return ListView(
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.t('Novo Agendamento para este Notebook'),
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 260,
                    child: TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nome do agendamento',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'interval',
                        label: Text('Intervalo'),
                      ),
                      ButtonSegment(
                        value: 'daily',
                        label: Text('Diário'),
                      ),
                    ],
                    selected: {_scheduleType},
                    onSelectionChanged: (sel) =>
                        setState(() => _scheduleType = sel.first),
                  ),
                  if (_scheduleType == 'interval')
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _freqCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Minutos',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _timeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Hora UTC (HH:MM)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: _timeoutCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Timeout (s)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _saving ? null : _createSchedule,
                    icon: const Icon(Icons.add_alarm_rounded, size: 17),
                    label: Text(_saving ? 'Salvando...' : 'Agendar'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_schedules.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                context.t('Nenhum agendamento cadastrado para este notebook.'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          ..._schedules.map((s) {
            final id = s['id']?.toString() ?? '';
            final active = s['is_active'] == true;
            final lastStatus = s['last_status']?.toString() ?? 'idle';
            final statusColor = _statusColor(lastStatus, cs);
            final typeLabel = s['schedule_type'] == 'daily'
                ? 'Diário ${s['time_of_day'] ?? ''} UTC'
                : 'A cada ${s['frequency_minutes']} min';

            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Switch(
                  value: active,
                  onChanged: (_) => _toggleSchedule(id),
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        s['name']?.toString() ?? id,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        lastStatus.toUpperCase(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: statusColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  '$typeLabel • Próx.: ${_fmtDate(s['next_run_at'])} • Últ.: ${_fmtDate(s['last_run_at'])}'
                  '${s['last_duration_ms'] != null ? ' (${s['last_duration_ms']}ms)' : ''}',
                  style: theme.textTheme.bodySmall,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: context.t('Executar agora'),
                      icon: _runningId == id
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.play_arrow_rounded),
                      onPressed: _runningId == id ? null : () => _runNow(id),
                    ),
                    IconButton(
                      tooltip: context.t('Excluir'),
                      icon: Icon(Icons.delete_outline_rounded, color: cs.error),
                      onPressed: () => _deleteSchedule(id),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildRunsTab(ThemeData theme, ColorScheme cs) {
    if (_runs.isEmpty) {
      return Center(
        child: Text(
          context.t('Nenhuma execução registrada ainda.'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: _runs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, idx) {
        final r = _runs[idx];
        final status = r['status']?.toString() ?? 'unknown';
        final color = _statusColor(status, cs);
        final err = r['error_summary']?.toString() ?? '';
        final auditForwarded = r['audit_forwarded'] == true;
        return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusSm),
            border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.4)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(top: 5, right: 10),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          r['schedule_name']?.toString() ??
                              r['schedule_id']?.toString() ??
                              '',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${status.toUpperCase()} • ${r['trigger'] ?? 'scheduled'}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        if (auditForwarded)
                          Tooltip(
                            message: 'Registrado na Auditoria Django',
                            child: Icon(
                              Icons.verified_user_outlined,
                              size: 14,
                              color: cs.primary,
                            ),
                          ),
                        const SizedBox(width: 6),
                        Text(
                          _fmtDate(r['started_at']),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Células OK: ${r['cells_ok'] ?? 0}/${r['cells_total'] ?? 0} • '
                      'Duração: ${r['duration_ms'] ?? 0}ms • '
                      'Kernel: ${(r['kernel'] ?? 'python').toString().toUpperCase()}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    if (err.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        err,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
