import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/echarts_view.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/messaging/app_messaging.dart';

/// Modular LSTM time-series forecasting studio allowing users to pick any
/// authorized DuckDB table, configure LSTM hyperparameters, inspect ECharts
/// forecast + confidence bands + loss curve, and explore/export results.
class LstmForecastView extends StatefulWidget {
  const LstmForecastView({super.key, required this.authClient});

  final CoreDjangoClient authClient;

  @override
  State<LstmForecastView> createState() => _LstmForecastViewState();
}

class _LstmForecastViewState extends State<LstmForecastView> {
  late final AnalyticsFastApiClient _api;

  bool _loadingMeta = false;
  bool _running = false;
  String? _error;
  String _engine = 'numpy_lstm';

  List<String> _tables = const [];
  String? _selectedTable;
  List<String> _allColumns = const [];
  List<String> _dateColumns = const [];
  List<String> _numericColumns = const [];
  String? _dateCol;
  String? _targetCol;
  String _agg = 'sum';
  String? _groupCol;
  final TextEditingController _groupValCtrl = TextEditingController();

  // Hyperparameters
  int _lookback = 7;
  int _horizon = 12;
  int _epochs = 35;
  int _hiddenSize = 16;
  double _learningRate = 0.01;
  double _valRatio = 0.2;
  int _patience = 12;
  bool _useLogTransform = false;
  bool _useDifferencing = false;

  List<Map<String, dynamic>> _savedModels = const [];
  Map<String, dynamic>? _result;

  @override
  void initState() {
    super.initState();
    _api = AnalyticsFastApiClient(authClient: widget.authClient);
    _loadTables();
    _loadSavedModels();
  }

  Future<void> _loadSavedModels() async {
    try {
      final list = await _api.listSavedForecastModels();
      if (mounted) setState(() => _savedModels = list);
    } catch (_) {}
  }

  Future<void> _saveCurrentModel() async {
    final res = _result;
    final artifact = res?['artifact'];
    if (res == null || artifact is! Map) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Treine um modelo primeiro antes de salvar.'),
        ),
      );
      return;
    }
    final nameCtrl = TextEditingController(
      text: 'LSTM ${_selectedTable ?? ''} (${_targetCol ?? ''})',
    );
    final chosenName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Salvar Modelo LSTM'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nome do modelo',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (chosenName == null || chosenName.isEmpty || !mounted) return;
    try {
      await _api.saveForecastModel({
        'name': chosenName,
        'table': res['table'] ?? _selectedTable,
        'date_col': res['date_col'] ?? _dateCol,
        'target_col': res['target_col'] ?? _targetCol,
        'agg': res['agg'] ?? _agg,
        if (res['group_col'] != null) 'group_col': res['group_col'],
        if (res['group_value'] != null) 'group_value': res['group_value'],
        'horizon': _horizon,
        'engine': res['engine'] ?? _engine,
        'metrics': res['metrics'] ?? const {},
        'artifact': artifact,
      });
      await _loadSavedModels();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Modelo "$chosenName" salvo!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao salvar modelo: ${AppMessaging.extractMessage(e)}')),
        );
      }
    }
  }

  Future<void> _predictWithSaved(Map<String, dynamic> model) async {
    final modelId = (model['id'] ?? '').toString();
    if (modelId.isEmpty) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final res = await _api.predictWithSavedModel(
        modelId,
        horizon: _horizon,
      );
      if (!mounted) return;
      setState(() {
        _result = res;
        _selectedTable = (res['table'] ?? _selectedTable)?.toString();
        _targetCol = (res['target_col'] ?? _targetCol)?.toString();
        _agg = (res['agg'] ?? _agg).toString();
        _engine = (res['engine'] ?? _engine).toString();
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Erro ao executar modelo salvo: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _deleteSaved(String modelId) async {
    try {
      await _api.deleteSavedForecastModel(modelId);
      await _loadSavedModels();
    } catch (e) {
      if (mounted) setState(() => _error = 'Erro ao excluir modelo: ${AppMessaging.extractMessage(e)}');
    }
  }

  @override
  void dispose() {
    _groupValCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTables() async {
    setState(() {
      _loadingMeta = true;
      _error = null;
    });
    try {
      final res = await _api.getForecastTables();
      final list = ((res['tables'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList();
      if (!mounted) return;
      setState(() {
        _tables = list;
        _engine = (res['engine'] ?? 'numpy_lstm').toString();
        _selectedTable = list.isNotEmpty ? list.first : null;
      });
      if (_selectedTable != null) {
        await _loadColumns(_selectedTable!);
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Erro ao carregar tabelas: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _loadingMeta = false);
    }
  }

  Future<void> _loadColumns(String table) async {
    setState(() => _loadingMeta = true);
    try {
      final res = await _api.getForecastColumns(table);
      final cols = ((res['columns'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => (m['name'] ?? '').toString())
          .where((s) => s.isNotEmpty)
          .toList();
      final dCols = ((res['date_candidates'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList();
      final nCols = ((res['numeric_candidates'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList();
      if (!mounted) return;
      setState(() {
        _allColumns = cols;
        _dateColumns = dCols.isNotEmpty ? dCols : cols;
        _numericColumns = nCols.isNotEmpty ? nCols : cols;
        _dateCol = _dateColumns.isNotEmpty ? _dateColumns.first : null;
        _targetCol = _numericColumns.isNotEmpty ? _numericColumns.first : null;
        _groupCol = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Erro ao ler colunas: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _loadingMeta = false);
    }
  }

  Future<void> _runForecast() async {
    if (_selectedTable == null || _dateCol == null || _targetCol == null) {
      setState(() => _error = 'Selecione tabela, coluna de data e métrica.');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final res = await _api.runLstmForecast(
        table: _selectedTable!,
        dateCol: _dateCol!,
        targetCol: _targetCol!,
        agg: _agg,
        groupCol: _groupCol,
        groupValue: _groupValCtrl.text.trim(),
        lookback: _lookback,
        horizon: _horizon,
        epochs: _epochs,
        hiddenSize: _hiddenSize,
        learningRate: _learningRate,
        valRatio: _valRatio,
        patience: _patience,
        useLogTransform: _useLogTransform,
        useDifferencing: _useDifferencing,
      );
      if (!mounted) return;
      setState(() {
        _result = res;
        _engine = (res['engine'] ?? _engine).toString();
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Falha no treinamento LSTM: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  void _exportForecastCsv() {
    final rows = ((_result?['forecast'] as List?) ?? const [])
        .whereType<Map>()
        .toList();
    if (rows.isEmpty) return;
    final buf = StringBuffer('date,predicted,lower,upper\n');
    for (final r in rows) {
      buf.writeln('${r['date']},${r['predicted']},${r['lower']},${r['upper']}');
    }
    final bytes = Uint8List.fromList(utf8.encode(buf.toString()));
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'text/csv;charset=utf-8'),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = 'forecast_lstm_${_selectedTable ?? 'dados'}.csv';
    anchor.click();
    web.URL.revokeObjectURL(url);
  }

  Map<String, Object?> _buildForecastChartOption(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final hist = ((_result?['history'] as List?) ?? const [])
        .whereType<Map>()
        .toList();
    final fc = ((_result?['forecast'] as List?) ?? const [])
        .whereType<Map>()
        .toList();

    final labels = <String>[
      ...hist.map((e) => '${e['date']}'),
      ...fc.map((e) => '${e['date']}'),
    ];
    final actuals = <Object?>[
      ...hist.map((e) => e['actual']),
      ...List.filled(fc.length, null),
    ];
    final valPreds = <Object?>[
      ...hist.map((e) => e['split'] == 'val' ? e['predicted'] : null),
      ...List.filled(fc.length, null),
    ];
    final fcLine = <Object?>[
      ...List.filled(hist.isEmpty ? 0 : hist.length - 1, null),
      if (hist.isNotEmpty) hist.last['actual'],
      ...fc.map((e) => e['predicted']),
    ];
    final lowerBand = <Object?>[
      ...List.filled(hist.length, null),
      ...fc.map((e) => e['lower']),
    ];
    final upperBand = <Object?>[
      ...List.filled(hist.length, null),
      ...fc.map((e) {
        final lo = (e['lower'] as num?)?.toDouble() ?? 0;
        final hi = (e['upper'] as num?)?.toDouble() ?? 0;
        return hi - lo;
      }),
    ];

    final textColor = isDark ? '#cbd5e1' : '#334155';
    final splitColor = isDark ? 'rgba(148,163,184,0.16)' : 'rgba(15,23,42,0.08)';

    return {
      'backgroundColor': 'transparent',
      'tooltip': {'trigger': 'axis'},
      'legend': {
        'top': 0,
        'textStyle': {'color': textColor, 'fontSize': 11},
      },
      'grid': {'left': 56, 'right': 24, 'top': 34, 'bottom': 44},
      'xAxis': {
        'type': 'category',
        'data': labels,
        'axisLabel': {'color': textColor, 'fontSize': 10},
      },
      'yAxis': {
        'type': 'value',
        'axisLabel': {'color': textColor, 'fontSize': 10},
        'splitLine': {'lineStyle': {'color': splitColor}},
      },
      'dataZoom': [
        {'type': 'inside'},
      ],
      'series': [
        {
          'name': 'Histórico Real',
          'type': 'line',
          'data': actuals,
          'smooth': true,
          'showSymbol': false,
          'lineStyle': {'color': '#6366f1', 'width': 2.2},
          'itemStyle': {'color': '#6366f1'},
        },
        {
          'name': 'Validação LSTM',
          'type': 'line',
          'data': valPreds,
          'smooth': true,
          'showSymbol': false,
          'lineStyle': {'color': '#f59e0b', 'width': 2},
          'itemStyle': {'color': '#f59e0b'},
        },
        {
          'name': 'IC 95% Base',
          'type': 'line',
          'data': lowerBand,
          'stack': 'ic',
          'lineStyle': {'opacity': 0},
          'showSymbol': false,
          'tooltip': {'show': false},
        },
        {
          'name': 'IC 95%',
          'type': 'line',
          'data': upperBand,
          'stack': 'ic',
          'lineStyle': {'opacity': 0},
          'areaStyle': {'color': 'rgba(16,185,129,0.18)'},
          'showSymbol': false,
          'tooltip': {'show': false},
        },
        {
          'name': 'Forecast LSTM',
          'type': 'line',
          'data': fcLine,
          'smooth': true,
          'lineStyle': {'color': '#10b981', 'width': 2.4, 'type': 'dashed'},
          'itemStyle': {'color': '#10b981'},
        },
      ],
    };
  }

  Map<String, Object?> _buildLossChartOption(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final curve = ((_result?['loss_curve'] as List?) ?? const [])
        .whereType<Map>()
        .toList();
    final textColor = isDark ? '#cbd5e1' : '#334155';
    final splitColor = isDark ? 'rgba(148,163,184,0.16)' : 'rgba(15,23,42,0.08)';

    return {
      'backgroundColor': 'transparent',
      'tooltip': {'trigger': 'axis'},
      'legend': {
        'top': 0,
        'textStyle': {'color': textColor, 'fontSize': 11},
      },
      'grid': {'left': 56, 'right': 16, 'top': 32, 'bottom': 28},
      'xAxis': {
        'type': 'category',
        'data': curve.map((e) => '${e['epoch']}').toList(),
        'axisLabel': {'color': textColor, 'fontSize': 10},
      },
      'yAxis': {
        'type': 'value',
        'axisLabel': {'color': textColor, 'fontSize': 10},
        'splitLine': {'lineStyle': {'color': splitColor}},
      },
      'series': [
        {
          'name': 'Train Loss (MSE)',
          'type': 'line',
          'data': curve.map((e) => e['train_loss']).toList(),
          'smooth': true,
          'showSymbol': false,
          'lineStyle': {'color': '#6366f1', 'width': 2},
          'itemStyle': {'color': '#6366f1'},
        },
        {
          'name': 'Val Loss (MSE)',
          'type': 'line',
          'data': curve.map((e) => e['val_loss']).toList(),
          'smooth': true,
          'showSymbol': false,
          'lineStyle': {'color': '#f59e0b', 'width': 2},
          'itemStyle': {'color': '#f59e0b'},
        },
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final metrics = (_result?['metrics'] as Map?)?.cast<String, Object?>();
    final forecastRows = ((_result?['forecast'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, Object?>.from(m))
        .toList();

    return Padding(
      padding: AppTokens.pagePaddingWide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Icon(Icons.show_chart_rounded, color: cs.primary, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Forecast LSTM (Séries Temporais)',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Treine uma rede neural LSTM sobre tabelas do Data Lake e gere previsões com intervalo de confiança.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _engine == 'pytorch_lstm' ? 'PyTorch LSTM' : 'NumPy LSTM',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Recarregar tabelas',
                onPressed: _loadingMeta ? null : _loadTables,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),

          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left configuration sidebar
                SizedBox(
                  width: 310,
                  child: Card(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Configuração da Série',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            initialValue: _tables.contains(_selectedTable)
                                ? _selectedTable
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Tabela DuckDB',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final t in _tables)
                                DropdownMenuItem(
                                  value: t,
                                  child: Text(t, overflow: TextOverflow.ellipsis),
                                ),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() => _selectedTable = v);
                              _loadColumns(v);
                            },
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            initialValue: _dateColumns.contains(_dateCol)
                                ? _dateCol
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Coluna de Data / Tempo',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final c in _dateColumns)
                                DropdownMenuItem(
                                  value: c,
                                  child: Text(c, overflow: TextOverflow.ellipsis),
                                ),
                            ],
                            onChanged: (v) => setState(() => _dateCol = v),
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            initialValue: _numericColumns.contains(_targetCol)
                                ? _targetCol
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Métrica Alvo (Y)',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final c in _numericColumns)
                                DropdownMenuItem(
                                  value: c,
                                  child: Text(c, overflow: TextOverflow.ellipsis),
                                ),
                            ],
                            onChanged: (v) => setState(() => _targetCol = v),
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            initialValue: _agg,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Agregação por período',
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'sum', child: Text('Soma (SUM)')),
                              DropdownMenuItem(value: 'mean', child: Text('Média (AVG)')),
                              DropdownMenuItem(value: 'count', child: Text('Contagem (COUNT)')),
                              DropdownMenuItem(value: 'max', child: Text('Máximo (MAX)')),
                              DropdownMenuItem(value: 'min', child: Text('Mínimo (MIN)')),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _agg = v);
                            },
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String?>(
                            initialValue: _allColumns.contains(_groupCol)
                                ? _groupCol
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Filtrar segmento (opcional)',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('(Sem filtro)'),
                              ),
                              for (final c in _allColumns)
                                DropdownMenuItem<String?>(
                                  value: c,
                                  child: Text(c, overflow: TextOverflow.ellipsis),
                                ),
                            ],
                            onChanged: (v) => setState(() => _groupCol = v),
                          ),
                          if (_groupCol != null) ...[
                            const SizedBox(height: 8),
                            TextField(
                              controller: _groupValCtrl,
                              decoration: const InputDecoration(
                                isDense: true,
                                labelText: 'Valor do filtro',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                          const Divider(height: 24),
                          Text(
                            'Hiperparâmetros LSTM',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          _SliderRow(
                            label: 'Janela (lookback)',
                            value: _lookback.toDouble(),
                            min: 2,
                            max: 30,
                            divisions: 28,
                            format: (v) => '${v.round()}',
                            onChanged: (v) => setState(() => _lookback = v.round()),
                          ),
                          _SliderRow(
                            label: 'Horizonte (forecast)',
                            value: _horizon.toDouble(),
                            min: 1,
                            max: 60,
                            divisions: 59,
                            format: (v) => '${v.round()}',
                            onChanged: (v) => setState(() => _horizon = v.round()),
                          ),
                          _SliderRow(
                            label: 'Épocas',
                            value: _epochs.toDouble(),
                            min: 5,
                            max: 150,
                            divisions: 29,
                            format: (v) => '${v.round()}',
                            onChanged: (v) => setState(() => _epochs = v.round()),
                          ),
                          _SliderRow(
                            label: 'Neurônios ocultos',
                            value: _hiddenSize.toDouble(),
                            min: 4,
                            max: 48,
                            divisions: 11,
                            format: (v) => '${v.round()}',
                            onChanged: (v) => setState(() => _hiddenSize = v.round()),
                          ),
                          _SliderRow(
                            label: 'Learning rate',
                            value: _learningRate,
                            min: 0.001,
                            max: 0.05,
                            divisions: 49,
                            format: (v) => v.toStringAsFixed(3),
                            onChanged: (v) => setState(() => _learningRate = v),
                          ),
                          _SliderRow(
                            label: 'Validação',
                            value: _valRatio,
                            min: 0.1,
                            max: 0.4,
                            divisions: 6,
                            format: (v) => '${(v * 100).round()}%',
                            onChanged: (v) => setState(() => _valRatio = v),
                          ),
                          _SliderRow(
                            label: 'Early Stopping (paciência)',
                            value: _patience.toDouble(),
                            min: 0,
                            max: 30,
                            divisions: 30,
                            format: (v) => v.round() == 0 ? 'Off' : '${v.round()} ep',
                            onChanged: (v) => setState(() => _patience = v.round()),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Transformação log1p',
                              style: theme.textTheme.labelSmall,
                            ),
                            subtitle: Text(
                              'Séries exponenciais / positivas',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            value: _useLogTransform,
                            onChanged: (v) => setState(() => _useLogTransform = v),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              'Diferenciação (Δ)',
                              style: theme.textTheme.labelSmall,
                            ),
                            subtitle: Text(
                              'Remove tendência forte',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            value: _useDifferencing,
                            onChanged: (v) => setState(() => _useDifferencing = v),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _running || _loadingMeta ? null : _runForecast,
                            icon: const Icon(Icons.auto_graph_rounded, size: 18),
                            label: Text(
                              _running ? 'Treinando LSTM...' : 'Treinar & Gerar Forecast',
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _error!,
                              style: TextStyle(color: cs.error, fontSize: 12),
                            ),
                          ],
                          const Divider(height: 28),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Modelos Salvos (${_savedModels.length})',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Atualizar lista',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.refresh_rounded, size: 16),
                                onPressed: _loadSavedModels,
                              ),
                            ],
                          ),
                          if (_savedModels.isEmpty)
                            Text(
                              'Nenhum modelo salvo ainda.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            )
                          else
                            for (final m in _savedModels)
                              Container(
                                margin: const EdgeInsets.only(top: 6),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: cs.outlineVariant.withValues(alpha: 0.4),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${m['name'] ?? 'Modelo'}',
                                      style: theme.textTheme.labelMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      '${m['table']} • ${m['target_col']} • MAPE ${(m['metrics'] as Map?)?['mape'] ?? '-'}%',
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        fontSize: 10,
                                        color: cs.onSurfaceVariant,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        TextButton.icon(
                                          onPressed: _running
                                              ? null
                                              : () => _predictWithSaved(m),
                                          icon: const Icon(Icons.play_arrow_rounded, size: 15),
                                          label: const Text('Prever'),
                                          style: TextButton.styleFrom(
                                            visualDensity: VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(horizontal: 6),
                                          ),
                                        ),
                                        const Spacer(),
                                        IconButton(
                                          tooltip: 'Excluir modelo',
                                          visualDensity: VisualDensity.compact,
                                          icon: Icon(
                                            Icons.delete_outline_rounded,
                                            size: 16,
                                            color: cs.error,
                                          ),
                                          onPressed: () =>
                                              _deleteSaved('${m['id']}'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),

                // Right results area
                Expanded(
                  child: _running
                      ? const Card(child: DashboardSkeleton())
                      : _result == null
                          ? Card(
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.query_stats_rounded,
                                        size: 52,
                                        color: cs.primary.withValues(alpha: 0.55),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        'Selecione uma tabela e clique em "Treinar & Gerar Forecast"',
                                        style: theme.textTheme.titleSmall,
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'O modelo gera métricas de validação (MAE, RMSE, MAPE), curva de perda e projeção com intervalo de confiança de 95%.',
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: cs.onSurfaceVariant,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // KPI strip
                                  Row(
                                    children: [
                                      _KpiCard('MAE', '${metrics?['mae'] ?? '-'}', cs.primary),
                                      const SizedBox(width: 10),
                                      _KpiCard('RMSE', '${metrics?['rmse'] ?? '-'}', const Color(0xFF0EA5E9)),
                                      const SizedBox(width: 10),
                                      _KpiCard('MAPE', '${metrics?['mape'] ?? '-'}%', const Color(0xFFF59E0B)),
                                      const SizedBox(width: 10),
                                      _KpiCard(
                                        'Pontos',
                                        '${metrics?['total_points'] ?? '-'} (val: ${metrics?['val_size'] ?? 0})',
                                        const Color(0xFF10B981),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),

                                  // Main Forecast Chart
                                  Card(
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  'Projeção LSTM — $_selectedTable ($_agg($_targetCol))',
                                                  style: theme.textTheme.titleSmall?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              if (_result?['artifact'] is Map) ...[
                                                FilledButton.tonalIcon(
                                                  onPressed: _saveCurrentModel,
                                                  icon: const Icon(Icons.save_outlined, size: 15),
                                                  label: const Text('Salvar Modelo'),
                                                ),
                                                const SizedBox(width: 8),
                                              ],
                                              OutlinedButton.icon(
                                                onPressed: _exportForecastCsv,
                                                icon: const Icon(Icons.download_rounded, size: 15),
                                                label: const Text('Baixar CSV'),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          SizedBox(
                                            height: 310,
                                            child: EChartsView(
                                              option: _buildForecastChartOption(theme),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),

                                  // Loss Curve + Forecast Perspective Table
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        flex: 2,
                                        child: Card(
                                          child: Padding(
                                            padding: const EdgeInsets.all(14),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'Curva de Perda (MSE)',
                                                  style: theme.textTheme.titleSmall?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                                SizedBox(
                                                  height: 260,
                                                  child: EChartsView(
                                                    option: _buildLossChartOption(theme),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        flex: 3,
                                        child: Card(
                                          clipBehavior: Clip.antiAlias,
                                          child: SizedBox(
                                            height: 308,
                                            child: PerspectiveViewerWidget(
                                              key: ValueKey(
                                                'fc-psp-$_selectedTable-${forecastRows.length}-${metrics?['mae']}',
                                              ),
                                              data: forecastRows,
                                              defaultSettingsOpen: false,
                                            ),
                                          ),
                                        ),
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
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.format,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) format;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.labelSmall)),
            Text(
              format(value),
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard(this.label, this.value, this.accent);

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

