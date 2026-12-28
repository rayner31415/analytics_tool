import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

@JS('cm6SqlEditor')
external _Cm6SqlEditorBridge? get _cm6Bridge;

@JS()
@staticInterop
class _Cm6SqlEditorBridge {}

extension _Cm6SqlEditorBridgeExt on _Cm6SqlEditorBridge {
  external JSObject create(web.HTMLElement container, JSObject options);
  external void setValue(JSObject view, String value);
  external void setDark(JSObject view, bool isDark);
  external void setPalette(JSObject view, JSObject palette);
  external void setReadOnly(JSObject view, bool readOnly);
  external void setLanguage(JSObject view, String language);
  external void destroy(JSObject view);
}

/// Interactive SQL editor widget powered by CodeMirror 6.
///
/// Automatically adapts to the active [ThemeData.brightness] (Light / One Dark)
/// and notifies [onChanged] whenever the SQL document is edited.
class SqlEditor extends StatefulWidget {
  const SqlEditor({
    super.key,
    this.value = '',
    this.language = 'sql',
    this.onChanged,
    this.onExecute,
    this.onComplete,
    this.onCompletionOpenChange,
    this.onFocus,
    this.readOnly = false,
  });

  /// Initial or externally controlled code text.
  final String value;

  /// Syntax highlighting language (`'sql'` or `'python'`).
  final String language;

  /// Called whenever the user edits the SQL text.
  final ValueChanged<String>? onChanged;

  /// Called when the user presses Ctrl+Enter (or Cmd+Enter on macOS).
  final ValueChanged<String>? onExecute;

  /// Optional async contextual autocomplete callback returning JSON `{from, items}`.
  final Future<String> Function(String code, int cursorPos)? onComplete;

  /// Called when the autocomplete dropdown opens or closes.
  final ValueChanged<bool>? onCompletionOpenChange;

  /// Called when the user clicks or focuses inside the CodeMirror editor.
  final VoidCallback? onFocus;

  /// Whether the editor is read-only.
  final bool readOnly;

  @override
  State<SqlEditor> createState() => _SqlEditorState();
}

class _SqlEditorState extends State<SqlEditor> {
  static int _nextViewId = 0;

  late final String _viewType;
  late final web.HTMLDivElement _container;
  JSObject? _editorView;
  bool _lastIsDark = false;
  Color? _lastPrimary;
  Color? _lastSurface;
  String _lastEmittedValue = '';

  String _toCssRgba(Color color, [double? alphaOverride]) {
    final r = (color.r * 255).round();
    final g = (color.g * 255).round();
    final b = (color.b * 255).round();
    final a = alphaOverride ?? color.a;
    return 'rgba($r, $g, $b, $a)';
  }

  Map<String, String> _buildPalette(ColorScheme scheme) => {
        'surface': _toCssRgba(scheme.surface),
        'onSurface': _toCssRgba(scheme.onSurface),
        'onSurfaceVariant': _toCssRgba(scheme.onSurfaceVariant),
        'outlineVariant': _toCssRgba(scheme.outlineVariant),
        'primary': _toCssRgba(scheme.primary),
        'primaryContainer': _toCssRgba(scheme.primaryContainer, 0.45),
        'activeLine': _toCssRgba(scheme.primary, 0.08),
      };

  @override
  void initState() {
    super.initState();
    _lastEmittedValue = widget.value;
    _viewType = 'cm6-sql-editor-${_nextViewId++}';
    _container = web.HTMLDivElement()
      ..style.width = '100%'
      ..style.height = '100%';

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _container,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => _initEditor());
  }

  void _initEditor() {
    if (!mounted || _editorView != null) return;
    final bridge = _cm6Bridge;
    if (bridge == null) return;

    final scheme = Theme.of(context).colorScheme;
    _lastIsDark = scheme.brightness == Brightness.dark;
    _lastPrimary = scheme.primary;
    _lastSurface = scheme.surface;
    final options = <String, Object?>{
      'initialValue': widget.value,
      'isDark': _lastIsDark,
      'readOnly': widget.readOnly,
      'language': widget.language,
      'palette': _buildPalette(scheme),
      'onChange': ((String newValue) {
        _lastEmittedValue = newValue;
        widget.onChanged?.call(newValue);
      }).toJS,
      if (widget.onExecute != null)
        'onExecute': ((String sql) {
          _lastEmittedValue = sql;
          widget.onExecute?.call(sql);
        }).toJS,
      if (widget.onComplete != null)
        'onComplete': ((String code, int cursorPos) {
          return widget
              .onComplete!(code, cursorPos)
              .then((jsonStr) => jsonStr.toJS)
              .toJS;
        }).toJS,
      if (widget.onCompletionOpenChange != null)
        'onCompletionOpenChange': ((bool isOpen) {
          widget.onCompletionOpenChange?.call(isOpen);
        }).toJS,
      if (widget.onFocus != null)
        'onFocus': (() {
          widget.onFocus?.call();
        }).toJS,
    }.jsify() as JSObject;

    _editorView = bridge.create(_container, options);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final view = _editorView;
    if (view == null) return;

    if (isDark != _lastIsDark) {
      _lastIsDark = isDark;
      _cm6Bridge?.setDark(view, isDark);
    }
    if (scheme.primary != _lastPrimary || scheme.surface != _lastSurface) {
      _lastPrimary = scheme.primary;
      _lastSurface = scheme.surface;
      _cm6Bridge?.setPalette(view, _buildPalette(scheme).jsify() as JSObject);
    }
  }

  @override
  void didUpdateWidget(covariant SqlEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final view = _editorView;
    if (view == null) return;

    if (widget.value != oldWidget.value && widget.value != _lastEmittedValue) {
      _lastEmittedValue = widget.value;
      _cm6Bridge?.setValue(view, widget.value);
    }

    if (widget.readOnly != oldWidget.readOnly) {
      _cm6Bridge?.setReadOnly(view, widget.readOnly);
    }

    if (widget.language != oldWidget.language) {
      _cm6Bridge?.setLanguage(view, widget.language);
    }
  }

  @override
  void dispose() {
    final view = _editorView;
    if (view != null) {
      _cm6Bridge?.destroy(view);
      _editorView = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: HtmlElementView(viewType: _viewType),
    );
  }
}

