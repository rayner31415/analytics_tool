import 'dart:async';

import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/echarts_view.dart';
import '../../../core/messaging/app_messaging.dart';

enum _ServerViewMode { global, detail }

enum _LogStatusFilter { all, ok, errors, slow }

class _TelemetrySample {
  const _TelemetrySample({
    required this.label,
    required this.cpu,
    required this.ram,
    required this.disk,
  });

  final String label;
  final double cpu;
  final double ram;
  final double disk;
}

/// Admin-only Server Resource Monitor with Global / Detail toggle, live
/// telemetry history, searchable request logs, IP blocker, LLM token limiter,
/// and emergency Hard Reset.
class ServerMonitorView extends StatefulWidget {
  const ServerMonitorView({super.key, required this.fastapiClient});

  final AnalyticsFastApiClient fastapiClient;

  @override
  State<ServerMonitorView> createState() => _ServerMonitorViewState();
}

class _ServerMonitorViewState extends State<ServerMonitorView> {
  _ServerViewMode _mode = _ServerViewMode.global;
  _LogStatusFilter _logFilter = _LogStatusFilter.all;

  Map<String, Object?>? _metrics;
  final List<_TelemetrySample> _history = [];
  bool _loading = true;
  String? _error;
  bool _livePolling = true;
  Timer? _timer;

  double _tokenSlider = 1024;
  String _logSearch = '';
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _logSearchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadMetrics();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_livePolling && mounted) _loadMetrics(silent: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ipController.dispose();
    _logSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMetrics({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await widget.fastapiClient.getSystemMetrics();
      if (!mounted) return;
      final cpu = (data['cpu_percent'] as num?)?.toDouble() ?? 0.0;
      final mem = (data['memory'] as Map?)?.cast<String, Object?>() ?? const {};
      final disk = (data['disk'] as Map?)?.cast<String, Object?>() ?? const {};
      final ramPct = (mem['percent'] as num?)?.toDouble() ?? 0.0;
      final diskPct = (disk['percent'] as num?)?.toDouble() ?? 0.0;
      final now = DateTime.now();
      final ts =
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

      setState(() {
        _metrics = data;
        _tokenSlider = ((data['llm_max_tokens'] as num?)?.toDouble() ?? 1024)
            .clamp(64, 4096);
        _history.add(
          _TelemetrySample(label: ts, cpu: cpu, ram: ramPct, disk: diskPct),
        );
        if (_history.length > 30) {
          _history.removeAt(0);
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _applyTokens([int? preset]) async {
    final target = preset ?? _tokenSlider.round();
    try {
      await widget.fastapiClient.updateLlmTokens(target);
      await _loadMetrics(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Limite de tokens LLM atualizado para $target')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao atualizar tokens: ${AppMessaging.extractMessage(e)}')),
        );
      }
    }
  }

  Future<void> _blockIp([String? explicitIp]) async {
    final ip = (explicitIp ?? _ipController.text).trim();
    if (ip.isEmpty) return;
    try {
      await widget.fastapiClient.blockIp(ip);
      if (explicitIp == null) _ipController.clear();
      await _loadMetrics(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('IP $ip bloqueado.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao bloquear IP: ${AppMessaging.extractMessage(e)}')),
        );
      }
    }
  }

  Future<void> _unblockIp(String ip) async {
    try {
      await widget.fastapiClient.unblockIp(ip);
      await _loadMetrics(silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao desbloquear IP: ${AppMessaging.extractMessage(e)}')),
        );
      }
    }
  }

  Future<void> _confirmHardReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.tr('Hard Reset de Emergência')),
        content: Text(
          AppLocalizations.tr(
            'Isso limpará sessões temporárias, logs em memória e resetará o limite de tokens para 1024. Deseja continuar?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(AppLocalizations.tr('Cancelar')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(AppLocalizations.tr('Executar Hard Reset')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.fastapiClient.hardReset();
      await _loadMetrics();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.tr('Hard reset executado com sucesso.'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro no hard reset: ${AppMessaging.extractMessage(e)}')),
        );
      }
    }
  }

  String _formatUptime(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) return '${h}h ${m}m ${s}s';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }

  Color _usageColor(double pct) {
    if (pct >= 85) return const Color(0xFFEF4444);
    if (pct >= 65) return const Color(0xFFF59E0B);
    return const Color(0xFF10B981);
  }

  Widget _buildResourceCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accent,
    double? progress,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accent, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      value,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: (progress / 100).clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: scheme.surfaceContainerHighest,
                color: accent,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlobalView(
    ThemeData theme, {
    required double cpu,
    required double memPct,
    required double diskPct,
    required Map<String, Object?> mem,
    required Map<String, Object?> disk,
    required int uptime,
    required int llmTokens,
    required List<String> blockedIps,
    required List<Map<String, Object?>> logs,
  }) {
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final textColor = isDark ? '#CBD5E1' : '#334155';

    final errorCount = logs
        .where((l) => ((l['status_code'] as num?)?.toInt() ?? 200) >= 400)
        .length;
    final avgMs = logs.isEmpty
        ? 0.0
        : logs.fold<double>(
                0,
                (sum, l) => sum + ((l['duration_ms'] as num?)?.toDouble() ?? 0),
              ) /
            logs.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final cards = [
              _buildResourceCard(
                title: 'CPU',
                value: '${cpu.toStringAsFixed(1)}%',
                subtitle: 'Processamento em tempo real',
                icon: Icons.memory_rounded,
                accent: _usageColor(cpu),
                progress: cpu,
              ),
              _buildResourceCard(
                title: AppLocalizations.tr('Memória RAM'),
                value: '${memPct.toStringAsFixed(1)}%',
                subtitle: '${mem['used_gb'] ?? 0} / ${mem['total_gb'] ?? 0} GB',
                icon: Icons.storage_rounded,
                accent: _usageColor(memPct),
                progress: memPct,
              ),
              _buildResourceCard(
                title: AppLocalizations.tr('Disco'),
                value: '${diskPct.toStringAsFixed(1)}%',
                subtitle:
                    '${disk['used_gb'] ?? 0} / ${disk['total_gb'] ?? 0} GB',
                icon: Icons.disc_full_rounded,
                accent: _usageColor(diskPct),
                progress: diskPct,
              ),
              _buildResourceCard(
                title: 'Uptime',
                value: _formatUptime(uptime),
                subtitle: 'Servidor ativo',
                icon: Icons.timer_outlined,
                accent: const Color(0xFF0EA5E9),
              ),
              _buildResourceCard(
                title: 'Max Tokens LLM',
                value: '$llmTokens',
                subtitle: 'Limite configurado',
                icon: Icons.auto_awesome_rounded,
                accent: const Color(0xFF8B5CF6),
              ),
            ];
            if (constraints.maxWidth < 960) {
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: cards
                    .map((c) => SizedBox(width: 220, child: c))
                    .toList(),
              );
            }
            return Row(
              children: [
                for (int i = 0; i < cards.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(child: cards[i]),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Live multi-series resource history chart
              Expanded(
                flex: 3,
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Histórico de Recursos em Tempo Real (%)',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Últimas ${_history.length} amostras (atualização a cada 3s)',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: EChartsView(
                            option: {
                              'tooltip': {'trigger': 'axis'},
                              'legend': {
                                'top': 0,
                                'textStyle': {'color': textColor},
                              },
                              'grid': {
                                'left': 44,
                                'right': 16,
                                'top': 34,
                                'bottom': 28,
                              },
                              'xAxis': {
                                'type': 'category',
                                'boundaryGap': false,
                                'data': _history.map((s) => s.label).toList(),
                                'axisLabel': {'color': textColor},
                              },
                              'yAxis': {
                                'type': 'value',
                                'min': 0,
                                'max': 100,
                                'axisLabel': {'color': textColor},
                              },
                              'series': [
                                {
                                  'name': 'CPU',
                                  'type': 'line',
                                  'smooth': 0.2,
                                  'showSymbol': false,
                                  'areaStyle': {'opacity': 0.12},
                                  'data': _history.map((s) => s.cpu).toList(),
                                },
                                {
                                  'name': 'RAM',
                                  'type': 'line',
                                  'smooth': 0.2,
                                  'showSymbol': false,
                                  'areaStyle': {'opacity': 0.12},
                                  'data': _history.map((s) => s.ram).toList(),
                                },
                                {
                                  'name': 'Disco',
                                  'type': 'line',
                                  'smooth': 0.2,
                                  'showSymbol': false,
                                  'data': _history.map((s) => s.disk).toList(),
                                },
                              ],
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Quick traffic & security health summary
              Expanded(
                flex: 2,
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Resumo de Tráfego & Segurança',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _HealthRow(
                          icon: Icons.swap_horiz_rounded,
                          label: 'Requisições recentes em memória',
                          value: '${logs.length}',
                        ),
                        _HealthRow(
                          icon: Icons.speed_rounded,
                          label: 'Latência média',
                          value: '${avgMs.toStringAsFixed(1)} ms',
                        ),
                        _HealthRow(
                          icon: Icons.warning_amber_rounded,
                          label: 'Respostas com erro (4xx / 5xx)',
                          value: '$errorCount',
                          accent: errorCount > 0 ? Colors.orange : null,
                        ),
                        _HealthRow(
                          icon: Icons.block_rounded,
                          label: 'IPs bloqueados no firewall',
                          value: '${blockedIps.length}',
                          accent: blockedIps.isNotEmpty ? Colors.redAccent : null,
                        ),
                        const Spacer(),
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              setState(() => _mode = _ServerViewMode.detail),
                          icon: const Icon(Icons.list_alt_rounded, size: 18),
                          label: const Text('Abrir Logs & Controles Detalhados'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDetailView(
    ThemeData theme, {
    required List<String> blockedIps,
    required List<Map<String, Object?>> logs,
  }) {
    final scheme = theme.colorScheme;
    final q = _logSearch.trim().toLowerCase();
    final filteredLogs = logs.where((l) {
      final status = (l['status_code'] as num?)?.toInt() ?? 200;
      final ms = (l['duration_ms'] as num?)?.toDouble() ?? 0;
      if (_logFilter == _LogStatusFilter.ok && status >= 400) return false;
      if (_logFilter == _LogStatusFilter.errors && status < 400) return false;
      if (_logFilter == _LogStatusFilter.slow && ms <= 200) return false;
      if (q.isNotEmpty) {
        final match = '${l['ip']}'.toLowerCase().contains(q) ||
            '${l['path']}'.toLowerCase().contains(q) ||
            '${l['method']}'.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Left: Searchable real-time request logs
        Expanded(
          flex: 3,
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    border: Border(
                      bottom: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 230,
                        height: 36,
                        child: TextField(
                          controller: _logSearchCtrl,
                          onChanged: (v) => setState(() => _logSearch = v),
                          decoration: InputDecoration(
                            hintText: 'Filtrar IP, rota ou método...',
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 17,
                            ),
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      ChoiceChip(
                        label: Text('Todos (${logs.length})'),
                        selected: _logFilter == _LogStatusFilter.all,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) =>
                            setState(() => _logFilter = _LogStatusFilter.all),
                      ),
                      ChoiceChip(
                        label: const Text('2xx OK'),
                        selected: _logFilter == _LogStatusFilter.ok,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) =>
                            setState(() => _logFilter = _LogStatusFilter.ok),
                      ),
                      ChoiceChip(
                        label: const Text('4xx / 5xx'),
                        selected: _logFilter == _LogStatusFilter.errors,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(
                          () => _logFilter = _LogStatusFilter.errors,
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('Lentos (>200ms)'),
                        selected: _logFilter == _LogStatusFilter.slow,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) =>
                            setState(() => _logFilter = _LogStatusFilter.slow),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: filteredLogs.isEmpty
                      ? const Center(
                          child: Text('Nenhuma requisição corresponde ao filtro.'),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(8),
                          itemCount: filteredLogs.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final log = filteredLogs[i];
                            final ip = '${log['ip'] ?? ''}';
                            final status =
                                (log['status_code'] as num?)?.toInt() ?? 200;
                            final ms =
                                (log['duration_ms'] as num?)?.toDouble() ?? 0;
                            final sColor = status >= 500
                                ? const Color(0xFFEF4444)
                                : status >= 400
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF10B981);

                            return ListTile(
                              dense: true,
                              leading: Container(
                                width: 52,
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                decoration: BoxDecoration(
                                  color: scheme.primaryContainer.withValues(
                                    alpha: 0.55,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${log['method'] ?? 'GET'}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                              title: Text(
                                '${log['path'] ?? ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                'IP: $ip • ${ms.toStringAsFixed(1)} ms',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: sColor.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '$status',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: sColor,
                                      ),
                                    ),
                                  ),
                                  if (ip.isNotEmpty)
                                    IconButton(
                                      tooltip: 'Bloquear IP $ip',
                                      icon: const Icon(
                                        Icons.block_rounded,
                                        size: 16,
                                      ),
                                      onPressed: () => _blockIp(ip),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),

        // Right: LLM Token Limiter & IP Firewall controls
        SizedBox(
          width: 340,
          child: ListView(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 18,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Controle de Tokens LLM',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Máximo atual: ${_tokenSlider.round()} tokens',
                        style: theme.textTheme.bodySmall,
                      ),
                      Slider(
                        value: _tokenSlider,
                        min: 64,
                        max: 4096,
                        divisions: 63,
                        label: '${_tokenSlider.round()}',
                        onChanged: (v) => setState(() => _tokenSlider = v),
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final preset in const [512, 1024, 2048, 4096])
                            ActionChip(
                              label: Text('$preset'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                setState(
                                  () => _tokenSlider = preset.toDouble(),
                                );
                                _applyTokens(preset);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed: _applyTokens,
                        child: const Text('Aplicar Limite'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.shield_rounded,
                            size: 18,
                            color: Colors.redAccent,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Firewall / Bloqueio de IPs',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _ipController,
                              decoration: const InputDecoration(
                                hintText: 'Ex: 192.168.1.50',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              onSubmitted: (_) => _blockIp(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _blockIp,
                            child: const Text('Bloquear'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (blockedIps.isEmpty)
                        Text(
                          'Nenhum IP bloqueado no momento.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final ip in blockedIps)
                              Chip(
                                label: Text(ip),
                                deleteIcon: const Icon(
                                  Icons.close_rounded,
                                  size: 16,
                                ),
                                onDeleted: () => _unblockIp(ip),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (_loading && _metrics == null) {
      return const DashboardSkeleton();
    }
    if (_error != null && _metrics == null) {
      return Center(
        child: Text(
          'Erro ao carregar monitor: $_error',
          style: TextStyle(color: scheme.error),
        ),
      );
    }

    final m = _metrics ?? const {};
    final cpu = (m['cpu_percent'] as num?)?.toDouble() ?? 0.0;
    final mem = (m['memory'] as Map?)?.cast<String, Object?>() ?? const {};
    final disk = (m['disk'] as Map?)?.cast<String, Object?>() ?? const {};
    final memPct = (mem['percent'] as num?)?.toDouble() ?? 0.0;
    final diskPct = (disk['percent'] as num?)?.toDouble() ?? 0.0;
    final uptime = (m['uptime_seconds'] as num?)?.toInt() ?? 0;
    final llmTokens = (m['llm_max_tokens'] as num?)?.toInt() ?? 1024;
    final blockedIps = (m['blocked_ips'] as List? ?? const []).cast<String>();
    final logs = (m['recent_requests'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, Object?>())
        .toList();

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
                child: Icon(Icons.monitor_heart_rounded, color: scheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          AppLocalizations.tr('Monitor de Recursos do Servidor'),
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
                            color: (_livePolling ? Colors.green : Colors.grey)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.circle,
                                size: 8,
                                color: _livePolling ? Colors.green : Colors.grey,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _livePolling ? 'AO VIVO' : 'PAUSADO',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: _livePolling ? Colors.green : Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'Telemetria em tempo real, logs filtráveis de requisições, firewall de IPs e limite de tokens LLM.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              SegmentedButton<_ServerViewMode>(
                segments: const [
                  ButtonSegment(
                    value: _ServerViewMode.global,
                    icon: Icon(Icons.analytics_outlined, size: 17),
                    label: Text('Global'),
                  ),
                  ButtonSegment(
                    value: _ServerViewMode.detail,
                    icon: Icon(Icons.tune_rounded, size: 17),
                    label: Text('Logs & Controles'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              const SizedBox(width: 8),
              Switch(
                value: _livePolling,
                onChanged: (v) => setState(() => _livePolling = v),
              ),
              IconButton(
                tooltip: AppLocalizations.tr('Atualizar'),
                onPressed: _loadMetrics,
                icon: const Icon(Icons.refresh_rounded),
              ),
              const SizedBox(width: 4),
              FilledButton.tonalIcon(
                onPressed: _confirmHardReset,
                icon: const Icon(
                  Icons.restart_alt_rounded,
                  size: 18,
                  color: Colors.redAccent,
                ),
                label: const Text('Hard Reset'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _mode == _ServerViewMode.global
                ? _buildGlobalView(
                    theme,
                    cpu: cpu,
                    memPct: memPct,
                    diskPct: diskPct,
                    mem: mem,
                    disk: disk,
                    uptime: uptime,
                    llmTokens: llmTokens,
                    blockedIps: blockedIps,
                    logs: logs,
                  )
                : _buildDetailView(
                    theme,
                    blockedIps: blockedIps,
                    logs: logs,
                  ),
          ),
        ],
      ),
    );
  }
}

class _HealthRow extends StatelessWidget {
  const _HealthRow({
    required this.icon,
    required this.label,
    required this.value,
    this.accent,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: accent ?? scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}
