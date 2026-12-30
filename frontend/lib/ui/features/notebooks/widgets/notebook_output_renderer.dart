import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:excel/excel.dart' as xls;
import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:web/web.dart' as web;

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/messaging/app_messaging.dart';
import '../models/notebook_models.dart';

/// Callback triggered when an interactive Jupyter widget (`interact`,
/// `.observe()`, `Button.on_click()`) fires an event inside an HTML output.
/// Returns the updated HTML snippet rendered by the Python kernel.
typedef NotebookWidgetEventHandler = Future<String?> Function(
  String widgetId,
  Map<String, dynamic> payload,
);

/// Renders a list of Jupyter nbformat outputs (stdout/stderr streams,
/// Matplotlib/R PNG plots, Pandas DataFrames, Plotly charts, Jupyter HTML/JS
/// widgets with live Python callbacks, plain text, and tracebacks).
class NotebookOutputRenderer extends StatelessWidget {
  const NotebookOutputRenderer({
    super.key,
    required this.outputs,
    this.onWidgetEvent,
  });

  final List<NotebookCellOutput> outputs;
  final NotebookWidgetEventHandler? onWidgetEvent;

  @override
  Widget build(BuildContext context) {
    if (outputs.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < outputs.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _SingleOutputView(
            output: outputs[i],
            onWidgetEvent: onWidgetEvent,
          ),
        ],
      ],
    );
  }
}

class _SingleOutputView extends StatelessWidget {
  const _SingleOutputView({
    required this.output,
    this.onWidgetEvent,
  });

  final NotebookCellOutput output;
  final NotebookWidgetEventHandler? onWidgetEvent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (output.outputType == 'stream') {
      final isErr = output.name == 'stderr';
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isErr
              ? cs.errorContainer.withValues(alpha: 0.35)
              : cs.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          border: Border.all(
            color: isErr
                ? cs.error.withValues(alpha: 0.4)
                : cs.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SelectableText(
            output.text ?? '',
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontFamilyFallback: const [
                'Fira Code',
                'ui-monospace',
                'SFMono-Regular',
                'Menlo',
                'Consolas',
                'Liberation Mono',
                'Courier New',
                'monospace',
              ],
              fontSize: 12.8,
              height: 1.5,
              letterSpacing: 0.1,
              color: isErr ? cs.error : cs.onSurface,
            ),
          ),
        ),
      );
    }

    if (output.outputType == 'error') {
      final tbText = output.traceback.isNotEmpty
          ? output.traceback.join('\n')
          : '${output.ename ?? 'Error'}: ${output.evalue ?? ''}';
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.errorContainer.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          border: Border.all(color: cs.error.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline, size: 16, color: cs.error),
                const SizedBox(width: 6),
                Expanded(
                  child: SelectableText(
                    '${output.ename ?? 'Error'}: ${output.evalue ?? ''}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: cs.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (tbText.isNotEmpty) ...[
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  tbText,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontFamilyFallback: const [
                      'Fira Code',
                      'ui-monospace',
                      'SFMono-Regular',
                      'Menlo',
                      'Consolas',
                      'Liberation Mono',
                      'Courier New',
                      'monospace',
                    ],
                    fontSize: 12.2,
                    height: 1.45,
                    color: cs.onErrorContainer,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    final data = output.data;
    final perspectivePayload = data['application/vnd.analytics.perspective+json'];
    final pngB64 = data['image/png']?.toString();
    final jpegB64 = data['image/jpeg']?.toString();
    final htmlContent = data['text/html']?.toString();
    final markdownContent = data['text/markdown']?.toString();
    final plainText = data['text/plain']?.toString();

    if (perspectivePayload is Map && perspectivePayload['rows'] is List) {
      return _PerspectiveDataFrameOutput(
        payload: Map<String, dynamic>.from(perspectivePayload),
        onWidgetEvent: onWidgetEvent,
      );
    }
    if (pngB64 != null && pngB64.isNotEmpty) {
      return _Base64ImageOutput(b64: pngB64, ext: 'png', mime: 'image/png');
    }
    if (jpegB64 != null && jpegB64.isNotEmpty) {
      return _Base64ImageOutput(b64: jpegB64, ext: 'jpg', mime: 'image/jpeg');
    }
    if (markdownContent != null && markdownContent.trim().isNotEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.35)),
        ),
        child: SelectionArea(
          child: GptMarkdown(
            markdownContent,
            useDollarSignsForLatex: true,
          ),
        ),
      );
    }
    if (htmlContent != null && htmlContent.trim().isNotEmpty) {
      return _HtmlWidgetOutput(
        html: htmlContent,
        isDark: theme.brightness == Brightness.dark,
        onWidgetEvent: onWidgetEvent,
      );
    }
    if (plainText != null && plainText.isNotEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          border: Border.all(
            color: cs.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SelectableText(
            plainText,
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontFamilyFallback: const [
                'Fira Code',
                'ui-monospace',
                'SFMono-Regular',
                'Menlo',
                'Consolas',
                'Liberation Mono',
                'Courier New',
                'monospace',
              ],
              fontSize: 12.8,
              height: 1.5,
              letterSpacing: 0.1,
              color: cs.onSurface,
            ),
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

class _PerspectiveDataFrameOutput extends StatefulWidget {
  const _PerspectiveDataFrameOutput({
    required this.payload,
    this.onWidgetEvent,
  });

  final Map<String, dynamic> payload;
  final NotebookWidgetEventHandler? onWidgetEvent;

  @override
  State<_PerspectiveDataFrameOutput> createState() =>
      _PerspectiveDataFrameOutputState();
}

class _PerspectiveDataFrameOutputState
    extends State<_PerspectiveDataFrameOutput> {
  final PerspectiveController _controller = PerspectiveController();
  late List<Map<String, Object?>> _rows;
  late List<String> _columns;
  late int _totalRows;
  late int _totalCols;
  late bool _truncated;
  late String _schemaSignature;
  String? _widgetId;
  bool _editable = false;
  bool _exporting = false;
  bool _syncing = false;
  String? _callbackHtml;

  @override
  void initState() {
    super.initState();
    _syncPayload();
  }

  @override
  void didUpdateWidget(covariant _PerspectiveDataFrameOutput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.payload, widget.payload)) {
      _syncPayload();
    }
  }

  void _syncPayload() {
    final rawRows = widget.payload['rows'];
    _rows = rawRows is List
        ? rawRows
            .whereType<Map>()
            .map((r) => Map<String, Object?>.from(r))
            .toList()
        : const [];
    _totalRows = (widget.payload['total_rows'] as num?)?.toInt() ?? _rows.length;
    _totalCols = (widget.payload['total_cols'] as num?)?.toInt() ??
        (_rows.isNotEmpty ? _rows.first.length : 0);
    _truncated = widget.payload['truncated'] == true;
    _widgetId = widget.payload['widget_id']?.toString();
    _editable = widget.payload['editable'] == true;
    final initHtml = widget.payload['initial_html']?.toString();
    if (initHtml != null && initHtml.trim().isNotEmpty) {
      _callbackHtml = initHtml;
    }
    final rawCols = widget.payload['columns'];
    if (rawCols is List) {
      _columns = rawCols.map((c) => c.toString()).toList();
    } else if (_rows.isNotEmpty) {
      _columns = _rows.first.keys.toList();
    } else {
      _columns = const [];
    }
    _schemaSignature = _columns.isNotEmpty ? _columns.join('|') : 'empty';
  }

  Future<void> _syncEditedRows() async {
    final wid = _widgetId;
    final handler = widget.onWidgetEvent;
    if (wid == null || handler == null || _syncing) return;
    setState(() => _syncing = true);
    try {
      final updatedRows = await _controller.exportJson();
      final html = await handler(wid, {
        'event_type': 'change',
        'value': {
          'op': 'sync_rows',
          'rows': updatedRows,
        },
      });
      if (!mounted) return;
      if (html != null && html.trim().isNotEmpty) {
        setState(() => _callbackHtml = html);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  void _triggerBrowserDownload(Uint8List bytes, String filename, String mime) {
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: mime),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = filename;
    anchor.click();
    web.URL.revokeObjectURL(url);
  }

  String _escapeCsvField(Object? value) {
    if (value == null) return '';
    final str = value.toString();
    if (str.contains(',') ||
        str.contains('"') ||
        str.contains('\n') ||
        str.contains('\r')) {
      return '"${str.replaceAll('"', '""')}"';
    }
    return str;
  }

  String _buildFallbackCsv() {
    if (_columns.isEmpty) return '';
    final buf = StringBuffer();
    buf.writeln(_columns.map(_escapeCsvField).join(','));
    for (final row in _rows) {
      buf.writeln(_columns.map((c) => _escapeCsvField(row[c])).join(','));
    }
    return buf.toString();
  }

  Future<void> _downloadCsv() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      String csv = '';
      try {
        csv = await _controller.exportCsv();
      } catch (_) {}
      if (csv.trim().isEmpty) {
        csv = _buildFallbackCsv();
      }
      final bytes = Uint8List.fromList(utf8.encode(csv));
      final ts = DateTime.now().millisecondsSinceEpoch;
      _triggerBrowserDownload(
        bytes,
        'dataframe_$ts.csv',
        'text/csv;charset=utf-8',
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  xls.CellValue _toExcelCell(Object? value) {
    if (value == null) return xls.TextCellValue('');
    if (value is bool) return xls.BoolCellValue(value);
    if (value is int) return xls.IntCellValue(value);
    if (value is double) {
      if (value.isNaN || value.isInfinite) return xls.TextCellValue('');
      return xls.DoubleCellValue(value);
    }
    return xls.TextCellValue(value.toString());
  }

  Future<void> _downloadXlsx() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      // Allow UI to show busy state before encoding workbook synchronously.
      await Future<void>.delayed(Duration.zero);
      final workbook = xls.Excel.createExcel();
      final defaultSheet = workbook.getDefaultSheet();
      const sheetName = 'Dados';
      final sheet = workbook[sheetName];
      if (defaultSheet != null && defaultSheet != sheetName) {
        workbook.delete(defaultSheet);
      }

      if (_columns.isNotEmpty) {
        sheet.appendRow(_columns.map(xls.TextCellValue.new).toList());
        for (final row in _rows) {
          sheet.appendRow(_columns.map((c) => _toExcelCell(row[c])).toList());
        }
      }

      final encoded = workbook.encode();
      if (encoded != null) {
        final ts = DateTime.now().millisecondsSinceEpoch;
        _triggerBrowserDownload(
          Uint8List.fromList(encoded),
          'dataframe_$ts.xlsx',
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final estimatedHeight = (_rows.length * 30.0 + 104.0).clamp(240.0, 480.0);

    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
              border: Border(
                bottom: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.table_chart_outlined, size: 15, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _truncated
                        ? 'Perspective · $_totalRows linhas × $_totalCols colunas (exibindo ${_rows.length})'
                        : 'Perspective · $_totalRows linhas × $_totalCols colunas',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_widgetId != null && widget.onWidgetEvent != null)
                  TextButton.icon(
                    onPressed: _syncing ? null : _syncEditedRows,
                    icon: const Icon(Icons.sync_rounded, size: 14),
                    label: Text(
                      _syncing ? 'Sincronizando...' : 'Sincronizar DF',
                      style: theme.textTheme.labelSmall,
                    ),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 24),
                    ),
                  ),
                IconButton(
                  tooltip: 'Baixar CSV',
                  icon: const Icon(Icons.description_outlined, size: 15),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                  onPressed: (_exporting || _rows.isEmpty) ? null : _downloadCsv,
                ),
                IconButton(
                  tooltip: 'Baixar XLSX',
                  icon: const Icon(Icons.grid_on_outlined, size: 15),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                  onPressed: (_exporting || _rows.isEmpty) ? null : _downloadXlsx,
                ),
                IconButton(
                  tooltip: 'Configurar Perspective (pivô, filtros, gráficos)',
                  icon: const Icon(Icons.tune_rounded, size: 15),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                  onPressed: () => _controller.toggleConfig(),
                ),
              ],
            ),
          ),
          SizedBox(
            height: estimatedHeight,
            child: PerspectiveViewerWidget(
              key: ValueKey('nb-psp-$_schemaSignature-${_editable ? 'ed' : 'ro'}'),
              data: _rows,
              controller: _controller,
              config: _editable
                  ? const {
                      'plugin': 'Datagrid',
                      'plugin_config': {'editable': true},
                    }
                  : null,
              onDataUpdated: (_widgetId != null && widget.onWidgetEvent != null)
                  ? _syncEditedRows
                  : null,
            ),
          ),
          if (_callbackHtml != null && _callbackHtml!.trim().isNotEmpty) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(8),
              child: _HtmlWidgetOutput(
                html: _callbackHtml!,
                isDark: theme.brightness == Brightness.dark,
                onWidgetEvent: widget.onWidgetEvent,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Base64ImageOutput extends StatelessWidget {
  const _Base64ImageOutput({
    required this.b64,
    this.ext = 'png',
    this.mime = 'image/png',
  });

  final String b64;
  final String ext;
  final String mime;

  void _downloadImage(Uint8List bytes) {
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: mime),
    );
    final url = web.URL.createObjectURL(blob);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = 'grafico_$ts.$ext';
    anchor.click();
    web.URL.revokeObjectURL(url);
  }

  @override
  Widget build(BuildContext context) {
    try {
      final cleaned = b64.replaceAll(RegExp(r'\s+'), '');
      final bytes = base64Decode(cleaned);
      final cs = Theme.of(context).colorScheme;
      return Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
          border: Border.all(
            color: cs.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
        child: Stack(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 520),
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: Material(
                color: cs.surface.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(8),
                elevation: 1,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _downloadImage(bytes),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.download_rounded,
                          size: 15,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Baixar ${ext.toUpperCase()}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    } catch (_) {
      return const Text('[Imagem inválida]');
    }
  }
}

/// Renders rich HTML outputs (Pandas DataFrames, Plotly interactive charts,
/// and live Jupyter widgets) inside an auto-sizing sandboxed iframe.
class _HtmlWidgetOutput extends StatefulWidget {
  const _HtmlWidgetOutput({
    required this.html,
    required this.isDark,
    this.onWidgetEvent,
  });

  final String html;
  final bool isDark;
  final NotebookWidgetEventHandler? onWidgetEvent;

  @override
  State<_HtmlWidgetOutput> createState() => _HtmlWidgetOutputState();
}

class _HtmlWidgetOutputState extends State<_HtmlWidgetOutput> {
  static int _viewCounter = 0;

  late final String _viewId;
  late final web.HTMLIFrameElement _iframe;
  late final JSFunction _msgListener;
  double _height = 240;

  @override
  void initState() {
    super.initState();
    _viewId = 'nb-html-out-${++_viewCounter}';
    _iframe = web.HTMLIFrameElement()
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.border = 'none'
      ..style.backgroundColor = 'transparent'
      ..setAttribute('sandbox', 'allow-scripts allow-same-origin');

    ui_web.platformViewRegistry.registerViewFactory(
      _viewId,
      (int viewId) => _iframe,
    );

    _msgListener = ((web.Event event) {
      final msgEvent = event as web.MessageEvent;
      Object? raw = msgEvent.data?.dartify();
      if (raw is String) {
        try {
          raw = jsonDecode(raw);
        } catch (_) {
          return;
        }
      }
      if (raw is! Map || raw['id'] != _viewId) return;

      final type = raw['type']?.toString();
      if (type == 'nb-resize') {
        final h = (raw['height'] as num?)?.toDouble();
        if (h != null && h > 40 && mounted) {
          final clamped = h.clamp(64.0, 780.0);
          if ((clamped - _height).abs() > 4) {
            setState(() => _height = clamped);
          }
        }
      } else if (type == 'nb-widget-event') {
        _handleWidgetEvent(Map<String, dynamic>.from(raw));
      }
    }).toJS;
    web.window.addEventListener('message', _msgListener);

    _updateSrcDoc();
  }

  Future<void> _handleWidgetEvent(Map<String, dynamic> msg) async {
    final handler = widget.onWidgetEvent;
    final widgetId = msg['widget_id']?.toString() ?? '';
    if (handler == null || widgetId.isEmpty) return;

    final payload = <String, dynamic>{
      'event_type': msg['event_type']?.toString() ?? 'change',
      'value': msg['value'],
      if (msg['values'] is Map)
        'values': Map<String, dynamic>.from(msg['values'] as Map),
    };

    try {
      final resultHtml = await handler(widgetId, payload);
      if (!mounted) return;
      _postToIframe({
        'type': 'nb-widget-result',
        'widget_id': widgetId,
        'html': resultHtml ?? '',
      });
    } catch (e) {
      if (!mounted) return;
      _postToIframe({
        'type': 'nb-widget-result',
        'widget_id': widgetId,
        'html':
            '<pre class="nb-cb-err">Erro no widget: ${AppMessaging.extractMessage(e)}</pre>',
      });
    }
  }

  void _postToIframe(Map<String, dynamic> data) {
    final win = _iframe.contentWindow;
    if (win != null) {
      // Send as JSON string to avoid dart:js_interop Map/Object mismatches
      win.postMessage(jsonEncode(data).toJS, '*'.toJS);
    }
  }

  @override
  void didUpdateWidget(covariant _HtmlWidgetOutput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.html != widget.html || oldWidget.isDark != widget.isDark) {
      _updateSrcDoc();
    }
  }

  void _updateSrcDoc() {
    final bg = widget.isDark ? '#18181b' : '#ffffff';
    final fg = widget.isDark ? '#f4f4f5' : '#18181b';
    final border = widget.isDark ? '#3f3f46' : '#e4e4e7';
    final headerBg = widget.isDark ? '#27272a' : '#f4f4f5';
    final stripeBg = widget.isDark ? '#1f1f23' : '#fafafa';
    final accent = '#6366f1';
    final colorScheme = widget.isDark ? 'dark' : 'light';
    final sbThumb = widget.isDark
        ? 'rgba(200, 200, 210, 0.36)'
        : 'rgba(60, 60, 70, 0.28)';
    final sbThumbHover = widget.isDark
        ? 'rgba(200, 200, 210, 0.58)'
        : 'rgba(60, 60, 70, 0.48)';

    final needsPlotly = widget.html.contains('Plotly.') ||
        widget.html.contains('plotly-graph-div') ||
        widget.html.contains('nb-interact') ||
        widget.html.contains('nb-live-box');
    final plotlyTag = needsPlotly
        ? '<script src="https://cdn.plot.ly/plotly-2.35.2.min.js"></script>'
        : '';
    final needsAgGrid = widget.html.contains('nb-aggrid');
    final agGridTag = needsAgGrid
        ? '<script src="${web.window.location.origin}/js/aggrid/ag-grid-community.min.js"></script>'
        : '';

    final doc = '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8"/>
$plotlyTag
$agGridTag
<style>
  :root {
    color-scheme: $colorScheme;
    --nb-bg: $bg;
    --nb-fg: $fg;
    --nb-border: $border;
    --nb-hdr: $headerBg;
    --nb-stripe: $stripeBg;
    --nb-accent: $accent;
  }
  * {
    box-sizing: border-box;
    scrollbar-width: thin;
    scrollbar-color: $sbThumb transparent;
  }
  *::-webkit-scrollbar {
    width: 7px;
    height: 7px;
  }
  *::-webkit-scrollbar-track {
    background: transparent;
  }
  *::-webkit-scrollbar-thumb {
    background: $sbThumb;
    border-radius: 999px;
  }
  *::-webkit-scrollbar-thumb:hover {
    background: $sbThumbHover;
  }
  *::-webkit-scrollbar-button {
    display: none;
    width: 0;
    height: 0;
  }
  *::-webkit-scrollbar-corner {
    background: transparent;
  }
  html, body {
    margin: 0;
    padding: 8px;
    background: $bg;
    color: $fg;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    font-size: 13px;
    line-height: 1.45;
  }
  .nb-df-wrap { overflow-x: auto; }
  .nb-df-meta {
    font-size: 11px;
    opacity: 0.72;
    margin-bottom: 6px;
    font-weight: 600;
  }
  table.nb-df, table.dataframe {
    border-collapse: collapse;
    width: 100%;
    font-size: 12px;
  }
  table.nb-df th, table.dataframe th {
    background: $headerBg;
    color: $fg;
    font-weight: 600;
    text-align: left;
    padding: 6px 10px;
    border: 1px solid $border;
    white-space: nowrap;
  }
  table.nb-df td, table.dataframe td {
    padding: 5px 10px;
    border: 1px solid $border;
    white-space: nowrap;
  }
  table.nb-df tbody tr:nth-child(even), table.dataframe tbody tr:nth-child(even) {
    background: $stripeBg;
  }
  .nb-widget {
    display: inline-flex;
    align-items: center;
    gap: 10px;
    padding: 6px 12px;
    margin: 4px;
    border: 1px solid $border;
    border-radius: 8px;
    background: $headerBg;
  }
  .nb-widget label { font-weight: 600; font-size: 12px; }
  .nb-widget input[type="range"] { accent-color: $accent; cursor: pointer; }
  .nb-widget select, .nb-widget input[type="text"] {
    background: $bg;
    color: $fg;
    border: 1px solid $border;
    border-radius: 6px;
    padding: 4px 8px;
    font-size: 12px;
  }
  .nb-widget-val {
    font-family: monospace;
    font-weight: 700;
    min-width: 36px;
    text-align: right;
  }
  .nb-btn {
    border: none;
    border-radius: 8px;
    padding: 7px 14px;
    font-weight: 600;
    font-size: 12.5px;
    cursor: pointer;
    background: $accent;
    color: #fff;
    margin: 4px;
  }
  .nb-btn:hover { opacity: 0.9; }
  .nb-btn-success { background: #10b981; }
  .nb-btn-danger { background: #ef4444; }
  .nb-btn-warning { background: #f59e0b; color: #111; }
  .nb-vbox { display: flex; flex-direction: column; gap: 6px; }
  .nb-hbox { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
  .nb-interact-out { margin-top: 10px; }
  .nb-cb-pre {
    margin: 6px 0;
    padding: 8px 10px;
    border-radius: 6px;
    background: $headerBg;
    font-family: monospace;
    font-size: 12px;
    white-space: pre-wrap;
  }
  .nb-cb-err {
    margin: 6px 0;
    padding: 8px 10px;
    border-radius: 6px;
    background: rgba(239, 68, 68, 0.16);
    color: #ef4444;
    font-family: monospace;
    font-size: 12px;
    white-space: pre-wrap;
  }
  .nb-cb-img { margin: 8px 0; text-align: center; }
  .nb-loading { opacity: 0.55; pointer-events: none; }
</style>
</head>
<body>
<div id="nb-root">${widget.html}</div>
<script>
  function notifyHeight() {
    var root = document.getElementById('nb-root');
    var h = Math.max(root ? root.scrollHeight + 24 : 80, document.body.scrollHeight + 8);
    window.parent.postMessage({ type: 'nb-resize', id: '$_viewId', height: h }, '*');
  }

  var _debounceTimers = {};
  function _readElValue(el) {
    if (el.type === 'checkbox') return !!el.checked;
    return el.value;
  }

  window._nbEmitChange = function(el, immediate) {
    var interactId = el.getAttribute('data-interact');
    var liveWidgetId = el.getAttribute('data-widget-live');
    var targetId = interactId || liveWidgetId;
    if (!targetId) return;

    var send = function() {
      var outEl = document.getElementById(targetId + '_out');
      if (outEl) outEl.classList.add('nb-loading');

      if (interactId) {
        var root = document.querySelector('[data-interact-root="' + interactId + '"]');
        var values = {};
        if (root) {
          root.querySelectorAll('[data-interact="' + interactId + '"]').forEach(function(ctrl) {
            var p = ctrl.getAttribute('data-param');
            if (p) values[p] = _readElValue(ctrl);
          });
        }
        window.parent.postMessage(JSON.stringify({
          type: 'nb-widget-event',
          id: '$_viewId',
          widget_id: interactId,
          event_type: 'change',
          values: values
        }), '*');
      } else {
        window.parent.postMessage(JSON.stringify({
          type: 'nb-widget-event',
          id: '$_viewId',
          widget_id: liveWidgetId,
          event_type: 'change',
          value: _readElValue(el)
        }), '*');
      }
    };

    if (_debounceTimers[targetId]) clearTimeout(_debounceTimers[targetId]);
    if (immediate) {
      send();
    } else {
      _debounceTimers[targetId] = setTimeout(send, 200);
    }
  };

  window._nbEmitClick = function(widgetId) {
    var outEl = document.getElementById(widgetId + '_out');
    if (outEl) outEl.classList.add('nb-loading');
    window.parent.postMessage(JSON.stringify({
      type: 'nb-widget-event',
      id: '$_viewId',
      widget_id: widgetId,
      event_type: 'click',
      value: true
    }), '*');
  };

  window._nbEmitWidgetChange = function(widgetId, value) {
    var outEl = document.getElementById(widgetId + '_out');
    if (outEl) outEl.classList.add('nb-loading');
    window.parent.postMessage(JSON.stringify({
      type: 'nb-widget-event',
      id: '$_viewId',
      widget_id: widgetId,
      event_type: 'change',
      value: value
    }), '*');
  };

  window.addEventListener('message', function(ev) {
    var msg = ev.data;
    if (typeof msg === 'string') {
      try { msg = JSON.parse(msg); } catch (e) { return; }
    }
    if (!msg || msg.type !== 'nb-widget-result') return;
    var outEl = document.getElementById(msg.widget_id + '_out');
    if (!outEl) {
      outEl = document.querySelector('.nb-interact-out');
    }
    if (!outEl) return;
    outEl.classList.remove('nb-loading');
    if (msg.html && msg.html.trim().length > 0) {
      outEl.innerHTML = msg.html;
      // Re-execute any embedded scripts (e.g. Plotly.newPlot)
      outEl.querySelectorAll('script').forEach(function(oldScript) {
        var s = document.createElement('script');
        s.textContent = oldScript.textContent;
        oldScript.parentNode.replaceChild(s, oldScript);
      });
    }
    setTimeout(notifyHeight, 80);
    setTimeout(notifyHeight, 350);
  });

  window.addEventListener('load', function() {
    notifyHeight();
    setTimeout(notifyHeight, 250);
    setTimeout(notifyHeight, 800);
  });
  if (typeof ResizeObserver !== 'undefined') {
    new ResizeObserver(notifyHeight).observe(document.body);
  }
</script>
</body>
</html>
''';
    _iframe.srcdoc = doc;
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _msgListener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: _height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTokens.radiusSm),
        border: Border.all(
          color: Theme.of(context)
              .colorScheme
              .outlineVariant
              .withValues(alpha: 0.45),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: HtmlElementView(viewType: _viewId),
    );
  }
}
