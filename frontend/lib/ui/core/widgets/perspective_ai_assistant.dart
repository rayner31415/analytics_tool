import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import '../../../data/services/analytics_fastapi_client.dart';
import '../theme/app_tokens.dart';
import 'perspective_viewer_widget.dart';
import 'streaming_cursor.dart';

import '../l10n/app_localizations.dart';
import '../messaging/app_messaging.dart';
/// Collapsible AI chat panel that translates natural-language requests into
/// Perspective Viewer configurations (`plugin`, `group_by`, `split_by`, `sort`, etc.)
/// and applies them live via [PerspectiveController].
class PerspectiveAiAssistant extends StatefulWidget {
  const PerspectiveAiAssistant({
    super.key,
    required this.controller,
    required this.apiClient,
    required this.columns,
    this.selectedTable,
    this.activeQuery,
    this.onClose,
    this.width = 320,
  });

  final PerspectiveController controller;
  final AnalyticsFastApiClient apiClient;
  final List<String> columns;
  final String? selectedTable;
  final String? activeQuery;
  final VoidCallback? onClose;
  final double width;

  @override
  State<PerspectiveAiAssistant> createState() => _PerspectiveAiAssistantState();
}

class _PerspectiveAiAssistantState extends State<PerspectiveAiAssistant> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<({bool isUser, String text})> _messages = [
    (
      isUser: false,
      text:
          'Peça para **criar pivots**, **mudar para gráfico** (barras, linha, pizza), **ordenar** ou **resetar** o grid.',
    ),
  ];
  bool _sending = false;

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _inputController.text).trim();
    if (text.isEmpty || _sending) return;
    if (preset == null) _inputController.clear();

    setState(() {
      _messages.add((isUser: true, text: text));
      _sending = true;
    });

    if (text.toLowerCase().contains('reset')) {
      await widget.controller.reset();
      if (!mounted) return;
      setState(() {
        _messages.add((isUser: false, text: 'Grid resetado para o padrão.'));
        _sending = false;
      });
      return;
    }

    final tableHint = widget.selectedTable != null && widget.selectedTable!.isNotEmpty
        ? 'Tabela ativa: ${widget.selectedTable}.\n'
        : '';
    final colsHint = widget.columns.isNotEmpty
        ? 'Colunas disponíveis: ${widget.columns.take(30).join(', ')}.\n'
        : '';
    final prompt =
        'Você controla um Perspective Viewer 5.12.\n$tableHint$colsHint'
        'Plugins válidos: "Datagrid", "X Bar", "Y Bar", "Y Line", "Y Area", "Y Scatter", "X/Y Scatter", "Treemap", "Sunburst", "Heatmap", '
        '"Área (Linha do Tempo)", "Linha com Banda de Confiança", "Barras Verticais", '
        '"Barras com Rótulos", "Barras Empilhadas 100%", "Barras Empilhadas + Variação", '
        '"Cascata (Waterfall)", "Barras Horizontais Empilhadas", "Rosca (Doughnut)", "Radar", '
        '"Treemap Hierárquico", "Sunburst (Explosão Solar)", "Mapa de Calor", '
        '"Mapa de Calor (Matriz)", "Forecast (Real / Ajustado / Previsão)", "KDE & PDF (Densidade)", "KDE 2D (Contorno)".\n'
        'REGRAS: "columns", "group_by" e "split_by" devem ser listas de strings com nomes exatos de colunas (NUNCA objetos). Use "aggregates": {"col": "sum"} para agregações.\n'
        'Para 1 painel: {"plugin": "Y Bar", "group_by": ["cat"], "columns": ["val"], "aggregates": {"val": "sum"}}.\n'
        'Para múltiplos painéis (workspace): {"layout": {"type": "split-layout", "orientation": "horizontal", "sizes": [0.5, 0.5], "children": [{"type": "tab-layout", "tabs": ["p1"], "active": 0}, {"type": "tab-layout", "tabs": ["p2"], "active": 0}]}, "panels": {"p1": {"table": "untitled-1", "plugin": "Datagrid", "group_by": ["cat"], "columns": ["val"]}, "p2": {"table": "untitled-1", "plugin": "Sunburst (Explosão Solar)", "group_by": ["cat"], "columns": ["val"]}}}.\n'
        'Pedido: "$text"\n'
        'Se o usuário perguntar como você pode ajudar, o que você faz, pedir ajuda ou exemplos, responda em texto curto e direto (SEM bloco json) explicando suas capacidades (criar pivots, filtros, agregações, gráficos Perspective/ECharts e múltiplos painéis) com 2-3 exemplos práticos usando as colunas disponíveis.\n'
        'Caso seja um pedido de visualização/gráfico/pivot/painel, responda APENAS com UM bloco ```json ... ``` válido e compacto, sem texto extra.';

    final assistantIdx = _messages.length;
    setState(() {
      _messages.add((isUser: false, text: ''));
    });
    _scrollToBottom();

    final buffer = StringBuffer();
    try {
      setState(() {
        _messages[assistantIdx] = (
          isUser: false,
          text: 'Gerando e aplicando visualização...',
        );
      });
      await for (final chunk in widget.apiClient.askGemmaStream(
        prompt,
        selectedTable: widget.selectedTable,
        activeQuery: widget.activeQuery,
      )) {
        buffer.write(chunk);
        if (!mounted) return;
        final preview = buffer
            .toString()
            .replaceAll(RegExp(r'```json[\s\S]*', caseSensitive: false), '')
            .replaceAll(RegExp(r'```[\s\S]*'), '')
            .trim();
        setState(() {
          _messages[assistantIdx] = (
            isUser: false,
            text: preview.isNotEmpty
                ? preview
                : 'Gerando e aplicando visualização...',
          );
        });
        _scrollToBottom();
      }
      final fullText = buffer.toString();
      final jsonMatch = RegExp(
        r'```json\s*(.*?)```',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(fullText);

      if (jsonMatch != null) {
        final rawJson = jsonMatch.group(1)!.trim();
        final decoded = jsonDecode(rawJson);
        final validCols = widget.columns.toSet();
        final enforceValidCols = validCols.isNotEmpty;

        List<String> filterCols(Object? v) {
          if (v is! List) return const [];
          final result = <String>[];
          for (final item in v) {
            final name = item is Map
                ? (item['field'] ??
                        item['column'] ??
                        item['col'] ??
                        item['name'] ??
                        '')
                    .toString()
                : item.toString();
            if (name.isEmpty) continue;
            if (!enforceValidCols || validCols.contains(name)) {
              result.add(name);
            }
          }
          return result;
        }

        const validPlugins = <String>{
          'Datagrid',
          'Área (Linha do Tempo)',
          'Linha com Banda de Confiança',
          'Barras Verticais',
          'Barras com Rótulos',
          'Barras Empilhadas 100%',
          'Barras Empilhadas + Variação',
          'Cascata (Waterfall)',
          'Barras Horizontais Empilhadas',
          'Rosca (Doughnut)',
          'Radar',
          'Treemap Hierárquico',
          'Sunburst (Explosão Solar)',
          'Mapa de Calor',
          'Mapa de Calor (Matriz)',
          'Forecast (Real / Ajustado / Previsão)',
          'KDE & PDF (Densidade)',
          'KDE 2D (Contorno)',
          'X Bar',
          'Y Bar',
          'Y Line',
          'Y Scatter',
          'Y Area',
          'X/Y Scatter',
          'X/Y Line',
          'Density',
          'Treemap',
          'Sunburst',
          'Heatmap',
          'Box',
          'Candlestick',
          'OHLC',
          'Map Scatter',
          'Map Line',
          'Map Density',
        };

        String normalizePlugin(String raw) {
          if (validPlugins.contains(raw)) return raw;
          final lower = raw.toLowerCase();
          if (lower.contains('2d') || lower.contains('contorno') || lower.contains('contour')) {
            return 'KDE 2D (Contorno)';
          }
          if (lower.contains('kde') || lower.contains('pdf') || lower.contains('densid')) {
            return 'KDE & PDF (Densidade)';
          }
          if (lower.contains('forecast') || lower.contains('previs') || lower.contains('fitted')) {
            return 'Forecast (Real / Ajustado / Previsão)';
          }
          if (lower.contains('doughnut') || lower.contains('pie') || lower.contains('donut') || lower.contains('rosca')) {
            return 'Rosca (Doughnut)';
          }
          if (lower.contains('sunburst')) {
            return 'Sunburst (Explosão Solar)';
          }
          if (lower.contains('confidence')) return 'Linha com Banda de Confiança';
          if (lower.contains('waterfall') || lower.contains('cascata')) return 'Cascata (Waterfall)';
          if (lower.contains('line')) return 'Y Line';
          if (lower.contains('area') || lower.contains('área')) return 'Área (Linha do Tempo)';
          if (lower.contains('bar')) return 'Y Bar';
          if (lower.contains('heat') || lower.contains('calor')) return 'Mapa de Calor';
          if (lower.contains('radar')) return 'Radar';
          return 'Datagrid';
        }

        Map<String, Object?> sanitizePanel(Map<String, Object?> p) {
          final aggregates = <String, Object?>{};
          if (p['aggregates'] is Map) {
            (p['aggregates'] as Map).forEach((k, v) {
              final key = k.toString();
              if (!enforceValidCols || validCols.contains(key)) {
                aggregates[key] = v;
              }
            });
          }
          // Extract inline {field, aggregate} objects if LLM returned them in columns
          if (p['columns'] is List) {
            for (final item in p['columns'] as List) {
              if (item is Map) {
                final col = (item['field'] ??
                        item['column'] ??
                        item['col'] ??
                        item['name'] ??
                        '')
                    .toString();
                final agg = item['aggregate'] ?? item['agg'];
                if (col.isNotEmpty &&
                    agg != null &&
                    (!enforceValidCols || validCols.contains(col))) {
                  aggregates[col] = agg.toString();
                }
              }
            }
          }

          return {
            if (p['table'] is String) 'table': p['table'],
            if (p['plugin'] is String)
              'plugin': normalizePlugin(p['plugin'] as String),
            if (p['group_by'] != null) 'group_by': filterCols(p['group_by']),
            if (p['split_by'] != null) 'split_by': filterCols(p['split_by']),
            if (p['columns'] != null) 'columns': filterCols(p['columns']),
            if (aggregates.isNotEmpty) 'aggregates': aggregates,
            if (p['sort'] is List) 'sort': p['sort'],
          };
        }

        Map<String, Object?> buildWorkspaceFromList(List<dynamic> list) {
          final panels = <String, Object?>{};
          final children = <Map<String, Object?>>[];
          final sizes = <double>[];
          final validItems = list.whereType<Map>().toList();
          for (var i = 0; i < validItems.length; i++) {
            final p = validItems[i].cast<String, Object?>();
            final key = 'p${i + 1}';
            panels[key] = {'table': 'untitled-1', ...sanitizePanel(p)};
            children.add({
              'type': 'tab-layout',
              'tabs': [key],
              'active': 0,
            });
            sizes.add(1.0 / validItems.length);
          }
          return {
            'layout': {
              'type': 'split-layout',
              'orientation': 'horizontal',
              'children': children,
              'sizes': sizes,
            },
            'panels': panels,
          };
        }

        Map<String, Object?> normalizeLayoutNode(
          Map<String, Object?> node,
          Map<String, Object?> panels,
        ) {
          final type = (node['type'] ?? '').toString();
          if (type == 'tab-layout' || node['tabs'] is List) {
            final rawTabs = (node['tabs'] as List? ?? const []);
            final tabIds = <String>[];
            for (final t in rawTabs) {
              if (t is String && t.isNotEmpty) {
                tabIds.add(t);
              } else if (t is Map) {
                final tm = t.cast<String, Object?>();
                final id = (tm['id'] ?? 'p${panels.length + 1}').toString();
                final content = tm['content'] is Map
                    ? (tm['content'] as Map).cast<String, Object?>()
                    : (tm['config'] is Map
                        ? (tm['config'] as Map).cast<String, Object?>()
                        : tm);
                panels[id] = {'table': 'untitled-1', ...sanitizePanel(content)};
                tabIds.add(id);
              }
            }
            final activeRaw = (node['active'] as num?)?.toInt() ?? 0;
            final active = tabIds.isEmpty
                ? 0
                : activeRaw.clamp(0, tabIds.length - 1);
            return {
              'type': 'tab-layout',
              'tabs': tabIds,
              'active': active,
            };
          }

          if (type == 'split-layout' || node['children'] is List) {
            final rawChildren = (node['children'] as List? ?? const []);
            final cleanChildren = rawChildren
                .whereType<Map>()
                .map((c) => normalizeLayoutNode(c.cast<String, Object?>(), panels))
                .toList();
            final count = cleanChildren.length;
            final sizes = count > 0
                ? List<double>.filled(count, 1.0 / count)
                : <double>[];
            return {
              'type': 'split-layout',
              'orientation': (node['orientation'] ?? 'horizontal').toString(),
              'children': cleanChildren,
              'sizes': sizes,
            };
          }

          return node;
        }

        late final Map<String, Object?> sanitized;
        if (decoded is List && decoded.isNotEmpty) {
          sanitized = buildWorkspaceFromList(decoded);
        } else {
          final rawConfig = (decoded as Map).cast<String, Object?>();
          if (rawConfig['layout'] is List &&
              (rawConfig['layout'] as List).isNotEmpty) {
            sanitized = buildWorkspaceFromList(rawConfig['layout'] as List);
          } else if (rawConfig['panels'] is List &&
              (rawConfig['panels'] as List).isNotEmpty) {
            sanitized = buildWorkspaceFromList(rawConfig['panels'] as List);
          } else if (rawConfig['layout'] is Map) {
            final cleanPanels = <String, Object?>{};
            if (rawConfig['panels'] is Map) {
              (rawConfig['panels'] as Map).forEach((k, v) {
                if (v is Map) {
                  cleanPanels[k.toString()] = {
                    'table': 'untitled-1',
                    ...sanitizePanel(v.cast<String, Object?>()),
                  };
                }
              });
            }
            final cleanLayout = normalizeLayoutNode(
              (rawConfig['layout'] as Map).cast<String, Object?>(),
              cleanPanels,
            );
            sanitized = {
              'layout': cleanLayout,
              'panels': cleanPanels,
            };
          } else {
            sanitized = sanitizePanel(rawConfig);
          }
        }

        try {
          try {
            await widget.controller.restoreWorkspace(sanitized);
          } catch (_) {
            await widget.controller.restoreConfig(sanitized);
          }
        } catch (_) {
          // Fallback sem aggregates/split_by caso haja coltype incompatível
          sanitized.remove('split_by');
          try {
            await widget.controller.restoreWorkspace(sanitized);
          } catch (_) {
            await widget.controller.restoreConfig(sanitized);
          }
        }

        if (mounted) {
          final summary = _describeAppliedConfig(sanitized);
          final intro = fullText
              .replaceAll(
                RegExp(r'```json\s*.*?```', dotAll: true, caseSensitive: false),
                '',
              )
              .trim();
          setState(() {
            _messages[assistantIdx] = (
              isUser: false,
              text: intro.isNotEmpty ? '$intro\n\n$summary' : summary,
            );
          });
          _scrollToBottom();
        }
      } else if (mounted) {
        final cleaned = fullText
            .replaceAll(RegExp(r'```json[\s\S]*', caseSensitive: false), '')
            .trim();
        setState(() {
          _messages[assistantIdx] = (
            isUser: false,
            text: cleaned.isNotEmpty
                ? cleaned
                : 'Não foi possível interpretar a configuração visual.',
          );
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages[assistantIdx] = (isUser: false, text: 'Erro ao aplicar ação: ${AppMessaging.extractMessage(e)}');
      });
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  String _describePanel(Map<String, Object?> panel) {
    final plugin = (panel['plugin'] ?? 'Datagrid').toString();
    final groupBy = (panel['group_by'] as List? ?? const [])
        .map((e) => '`$e`')
        .toList();
    final splitBy = (panel['split_by'] as List? ?? const [])
        .map((e) => '`$e`')
        .toList();
    final cols = (panel['columns'] as List? ?? const [])
        .map((e) => '`$e`')
        .toList();
    final parts = <String>[];
    if (groupBy.isNotEmpty) parts.add('agrupado por ${groupBy.join(', ')}');
    if (splitBy.isNotEmpty) parts.add('dividido por ${splitBy.join(', ')}');
    if (cols.isNotEmpty) parts.add('colunas: ${cols.join(', ')}');
    final detail = parts.isNotEmpty ? ' — ${parts.join('; ')}' : '';
    return '**$plugin**$detail';
  }

  String _describeAppliedConfig(Map<String, Object?> config) {
    if (config['panels'] is Map) {
      final panels = (config['panels'] as Map).values.whereType<Map>().toList();
      if (panels.isNotEmpty) {
        final lines = <String>[
          'Visualização aplicada com **${panels.length} painéis**:',
        ];
        for (var i = 0; i < panels.length; i++) {
          final p = panels[i].cast<String, Object?>();
          lines.add('- Painel ${i + 1}: ${_describePanel(p)}');
        }
        return lines.join('\n');
      }
    }
    return 'Visualização aplicada: ${_describePanel(config)}.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: widget.width,
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.space8,
              AppTokens.space8,
              AppTokens.space4,
              AppTokens.space8,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: Text(AppLocalizations.tr('Gráfico Barras')),
                        onPressed: _sending
                            ? null
                            : () => _send('Crie um gráfico Y Bar'),
                      ),
                      ActionChip(
                        label: Text(AppLocalizations.tr('Resetar')),
                        onPressed:
                            _sending ? null : () => _send('Resetar grid'),
                      ),
                    ],
                  ),
                ),
                if (widget.onClose != null)
                  IconButton(
                    tooltip: AppLocalizations.tr('Fechar'),
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              controller: _scrollController,
              padding: const EdgeInsets.all(AppTokens.space8),
              itemCount: _messages.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final msg = _messages[index];
                final isStreamingLast =
                    _sending && !msg.isUser && index == _messages.length - 1;
                return Align(
                  alignment:
                      msg.isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: msg.isUser
                          ? theme.colorScheme.primaryContainer
                          : theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    ),
                    child: msg.isUser
                        ? SelectableText(msg.text)
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SelectionArea(
                                child: GptMarkdown(
                                  msg.text,
                                  useDollarSignsForLatex: true,
                                ),
                              ),
                              if (isStreamingLast) const StreamingCursor(),
                            ],
                          ),
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(AppTokens.space8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Focus(
                    onKeyEvent: (node, event) {
                      if (event is KeyDownEvent &&
                          event.logicalKey == LogicalKeyboardKey.enter &&
                          !HardwareKeyboard.instance.isShiftPressed) {
                        _send();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      controller: _inputController,
                      minLines: 2,
                      maxLines: 5,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        hintText: AppLocalizations.tr(
                          'Ex: agrupar por praça...',
                        ),
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: _sending ? null : () => _send(),
                  icon: _sending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

