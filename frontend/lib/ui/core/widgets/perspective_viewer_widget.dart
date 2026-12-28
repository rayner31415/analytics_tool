import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../l10n/app_localizations.dart';
import 'perspective_filter_bar.dart';

@JS('perspectiveBridge')
external _PerspectiveBridge? get _bridge;

@JS()
@staticInterop
class _PerspectiveBridge {}

extension _PerspectiveBridgeExt on _PerspectiveBridge {
  external JSPromise<JSObject> createViewer(
    web.HTMLElement container,
    JSObject options,
  );
  external JSPromise<JSAny?> updateData(JSObject handle, JSAny? data);
  external JSPromise<JSAny?> appendData(JSObject handle, JSAny? data);
  external JSPromise<JSAny?> restoreWorkspace(JSObject handle, JSObject config);
  external JSPromise<JSAny?> restoreConfig(JSObject handle, JSObject config);
  external JSPromise<JSString> saveConfig(JSObject handle);
  external JSPromise<JSString> getColumns(JSObject handle);
  external JSPromise<JSString> getSchema(JSObject handle);
  external JSPromise<JSString> getDistinctValues(
    JSObject handle,
    String column, [
    int? maxValues,
  ]);
  external JSPromise<JSString> saveWorkspace(JSObject handle);
  external JSPromise<JSAny?> reset(JSObject handle, bool all);
  external JSPromise<JSAny?> toggleConfig(JSObject handle, [bool? force]);
  external JSPromise<JSAny?> setTheme(JSObject handle, String themeName);
  external void setPalette(JSObject handle, JSObject palette);
  external JSPromise<JSString> exportCsv(JSObject handle);
  external JSPromise<JSString> exportJson(JSObject handle);
  external void notifyResize(JSObject handle);
  external JSPromise<JSAny?> destroy(JSObject handle);
}

/// Controller for programmatically interacting with a [PerspectiveViewerWidget].
class PerspectiveController {
  JSObject? _handle;

  bool get isAttached => _handle != null;

  void _attach(JSObject handle) {
    _handle = handle;
  }

  void _detach() {
    _handle = null;
  }

  /// Replaces the viewer's table data with [data] (List of Maps or CSV string).
  Future<void> updateData(Object data) async {
    final handle = _handle;
    if (handle == null) return;
    await _bridge?.updateData(handle, data.jsify()).toDart;
  }

  /// Appends/updates rows in the existing table.
  Future<void> appendData(Object data) async {
    final handle = _handle;
    if (handle == null) return;
    await _bridge?.appendData(handle, data.jsify()).toDart;
  }

  /// Restores a Perspective viewer configuration (plugin, columns, group_by, etc.).
  Future<void> restoreConfig(Map<String, Object?> config) async {
    final handle = _handle;
    if (handle == null) return;
    await _bridge?.restoreConfig(handle, config.jsify() as JSObject).toDart;
  }

  Future<void> restoreWorkspace(Map<String, Object?> config) =>
      restoreWorkspace(config);

  Future<Map<String, Object?>> saveWorkspace() async {
    debugPrint('Peasdasdasdasdasd');
    final handle = _handle;
    if (handle == null || _bridge == null) return const {};
    final raw = (await _bridge!.saveWorkspace(handle).toDart).toDart;
    return (jsonDecode(raw) as Map).cast<String, Object?>();
  }

  /// Returns the current viewer configuration as a decoded Map.
  Future<Map<String, Object?>> saveConfig() async {
    final handle = _handle;
    if (handle == null || _bridge == null) return const {};
    final raw = (await _bridge!.saveConfig(handle).toDart).toDart;
    return (jsonDecode(raw) as Map).cast<String, Object?>();
  }

  /// Resets the viewer configuration (and optionally all state if [all] is true).
  Future<void> reset({bool all = false}) async {
    final handle = _handle;
    if (handle == null) return;
    await _bridge?.reset(handle, all).toDart;
  }

  /// Toggles the Perspective configuration side panel.
  Future<void> toggleConfig({bool? force}) async {
    final handle = _handle;
    if (handle == null) return;
    await _bridge?.toggleConfig(handle, force).toDart;
  }

  /// Exports the current view as a CSV string.
  Future<String> exportCsv() async {
    final handle = _handle;
    if (handle == null || _bridge == null) return '';
    return (await _bridge!.exportCsv(handle).toDart).toDart;
  }

  /// Exports the current view as a list of JSON row maps.
  Future<List<Map<String, Object?>>> exportJson() async {
    final handle = _handle;
    if (handle == null || _bridge == null) return const [];
    final raw = (await _bridge!.exportJson(handle).toDart).toDart;
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.cast<Map<String, Object?>>();
  }
}

/// Interactive data visualization widget powered by Perspective (`perspective-viewer`).
///
/// Supports datagrid, charts, pivoting (`group_by` / `split_by`), filtering,
/// sorting, expressions, CSV/JSON export, and automatic Light/Dark theme sync.
class PerspectiveViewerWidget extends StatefulWidget {
  const PerspectiveViewerWidget({
    super.key,
    required this.data,
    this.config,
    this.controller,
    this.lightTheme = 'Pro Light',
    this.darkTheme = 'Pro Dark',
    this.interactive = true,
    this.showFilterBar = true,
    this.initialFilterBarExpanded = false,
    this.columns,
    this.defaultSettingsOpen,
    this.onConfigChanged,
    this.onDataUpdated,
  });

  /// Tabular data as `List<Map<String, Object?>>` or a CSV `String`.
  final Object data;

  /// Optional initial Perspective viewer configuration.
  final Map<String, Object?>? config;

  /// Optional controller for programmatic operations.
  final PerspectiveController? controller;

  /// Perspective theme name used when [ThemeData.brightness] is [Brightness.light].
  final String lightTheme;

  /// Perspective theme name used when [ThemeData.brightness] is [Brightness.dark].
  final String darkTheme;

  /// Whether the underlying HTML element accepts pointer events.
  final bool interactive;

  /// Shows the integrated search and dynamic filter toggle bar above the viewer.
  final bool showFilterBar;

  /// Whether the filter bar starts expanded (`true` recommended for authoring screens).
  final bool initialFilterBarExpanded;

  /// Optional explicit column list (otherwise auto-detected from Perspective).
  final List<String>? columns;

  /// If explicitly `false`, forces Perspective's settings sidebar closed on load.
  final bool? defaultSettingsOpen;

  /// Called whenever the user changes the Perspective viewer configuration.
  final ValueChanged<Map<String, Object?>>? onConfigChanged;

  /// Called whenever the underlying Perspective table data is edited.
  final VoidCallback? onDataUpdated;

  @override
  State<PerspectiveViewerWidget> createState() =>
      _PerspectiveViewerWidgetState();
}

class _PerspectiveViewerWidgetState extends State<PerspectiveViewerWidget> {
  static int _nextViewId = 0;

  late final String _viewType;
  late final web.HTMLDivElement _container;
  late final JSFunction _onPointerOrFocusIn;
  late final JSFunction _onKeyBubble;
  JSObject? _handle;
  web.ResizeObserver? _resizeObserver;
  bool _lastIsDark = false;
  Color? _lastPrimary;
  Color? _lastSurface;
  bool _filterBarExpanded = false;
  List<String> _discoveredColumns = const [];
  Map<String, String> _schema = const {};
  List<PerspectiveFilterRule> _filters = const [];
  String? _searchColumn;
  String _searchQuery = '';

  List<String> get _effectiveColumns {
    if (widget.columns != null && widget.columns!.isNotEmpty) {
      return widget.columns!;
    }
    if (_discoveredColumns.isNotEmpty) {
      return _discoveredColumns;
    }
    if (widget.data is List<Map<String, Object?>> &&
        (widget.data as List<Map<String, Object?>>).isNotEmpty) {
      return (widget.data as List<Map<String, Object?>>).first.keys.toList();
    }
    return const [];
  }

  String _toCssRgba(Color color) {
    final r = (color.r * 255).round();
    final g = (color.g * 255).round();
    final b = (color.b * 255).round();
    return 'rgba($r, $g, $b, ${color.a})';
  }

  Map<String, String> _buildPalette(ColorScheme scheme) => {
    'surface': _toCssRgba(scheme.surface),
    'onSurface': _toCssRgba(scheme.onSurface),
    'onSurfaceVariant': _toCssRgba(scheme.onSurfaceVariant),
    'outlineVariant': _toCssRgba(scheme.outlineVariant),
    'primary': _toCssRgba(scheme.primary),
    'secondary': _toCssRgba(scheme.secondary),
    'tertiary': _toCssRgba(scheme.tertiary),
  };

  @override
  void initState() {
    super.initState();
    _filterBarExpanded = widget.initialFilterBarExpanded;
    _filters = PerspectiveFilterRule.extractFromConfig(widget.config);
    _viewType = 'perspective-viewer-${_nextViewId++}';
    _container = web.HTMLDivElement()
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.pointerEvents = widget.interactive ? 'auto' : 'none';

    // Unfocus any Flutter widget (e.g. DropdownButtonFormField) when interacting
    // with Perspective, and stop keyboard events from bubbling up to Flutter's
    // global keyboard listener (which would trigger Space/Enter on dropdowns).
    _onPointerOrFocusIn = ((web.Event _) {
      FocusManager.instance.primaryFocus?.unfocus();
    }).toJS;
    _onKeyBubble = ((web.Event e) {
      e.stopPropagation();
    }).toJS;

    _container.addEventListener('pointerdown', _onPointerOrFocusIn);
    _container.addEventListener('focusin', _onPointerOrFocusIn);
    _container.addEventListener('keydown', _onKeyBubble);
    _container.addEventListener('keyup', _onKeyBubble);
    _container.addEventListener('keypress', _onKeyBubble);

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _container,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => _initViewer());
  }

  Future<void> _initViewer() async {
    debugPrint('initViewer');
    if (!mounted || _handle != null) return;
    final bridge = _bridge;
    if (bridge == null) return;

    final scheme = Theme.of(context).colorScheme;
    _lastIsDark = scheme.brightness == Brightness.dark;
    _lastPrimary = scheme.primary;
    _lastSurface = scheme.surface;
    final initialConfig = <String, Object?>{
      if (widget.config != null) ...widget.config!,
      if (widget.defaultSettingsOpen != null)
        'settings': widget.defaultSettingsOpen,
      'theme': _lastIsDark ? widget.darkTheme : widget.lightTheme,
    };

    final options =
        <String, Object?>{
              'data': widget.data,
              'config': initialConfig,
              'palette': _buildPalette(scheme),
              if (widget.onConfigChanged != null)
                'onConfigChange': ((String rawJson) {
                  if (!mounted) return;
                  final decoded = (jsonDecode(rawJson) as Map)
                      .cast<String, Object?>();
                  widget.onConfigChanged?.call(decoded);
                }).toJS,
              if (widget.onDataUpdated != null)
                'onDataUpdate': (() {
                  if (!mounted) return;
                  widget.onDataUpdated?.call();
                }).toJS,
            }.jsify()
            as JSObject;
    debugPrint('createViewer Lasqueira');
    final handle = await bridge.createViewer(_container, options).toDart;
    if (!mounted) {
      debugPrint('createViewer Lasqueira Guido');
      await bridge.destroy(handle).toDart;
      return;
    }

    _handle = handle;
    widget.controller?._attach(handle);
    _refreshColumns(handle);
    if (widget.defaultSettingsOpen == false) {
      try {
        await bridge.toggleConfig(handle, false).toDart;
      } catch (_) {}
      if (!mounted) return;
    }

    // Re-sync theme/palette if ThemeController finished extracting colors while
    // createViewer was awaiting (during which didChangeDependencies exited early).
    final latestScheme = Theme.of(context).colorScheme;
    final latestIsDark = latestScheme.brightness == Brightness.dark;
    if (latestIsDark != _lastIsDark) {
      _lastIsDark = latestIsDark;
      _bridge?.setTheme(
        handle,
        latestIsDark ? widget.darkTheme : widget.lightTheme,
      );
    }
    if (latestScheme.primary != _lastPrimary ||
        latestScheme.surface != _lastSurface) {
      _lastPrimary = latestScheme.primary;
      _lastSurface = latestScheme.surface;
      _bridge?.setPalette(
        handle,
        _buildPalette(latestScheme).jsify() as JSObject,
      );
    }

    _resizeObserver = web.ResizeObserver(
      ((JSArray<web.ResizeObserverEntry> entries, web.ResizeObserver obs) {
        final h = _handle;
        if (h != null) {
          _bridge?.notifyResize(h);
        }
      }).toJS,
    )..observe(_container);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final h = _handle;
    if (h == null) return;

    if (isDark != _lastIsDark) {
      _lastIsDark = isDark;
      _bridge?.setTheme(h, isDark ? widget.darkTheme : widget.lightTheme);
    }
    if (scheme.primary != _lastPrimary || scheme.surface != _lastSurface) {
      _lastPrimary = scheme.primary;
      _lastSurface = scheme.surface;
      _bridge?.setPalette(h, _buildPalette(scheme).jsify() as JSObject);
    }
  }

  @override
  void didUpdateWidget(covariant PerspectiveViewerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final h = _handle;
    if (h == null) return;

    if (widget.interactive != oldWidget.interactive) {
      _container.style.pointerEvents = widget.interactive ? 'auto' : 'none';
    }

    if (!identical(widget.data, oldWidget.data)) {
      _bridge?.updateData(h, widget.data.jsify());
      _refreshColumns(h);
    }

    if (widget.config != null && widget.config != oldWidget.config) {
      _filters = PerspectiveFilterRule.extractFromConfig(widget.config);
      _bridge?.restoreWorkspace(h, widget.config!.jsify() as JSObject);
    }
  }

  Future<void> _refreshColumns(JSObject handle) async {
    try {
      final results = await Future.wait([
        _bridge?.getColumns(handle).toDart ?? Future.value('[]'.toJS),
        _bridge?.getSchema(handle).toDart ?? Future.value('{}'.toJS),
      ]);
      final colsRaw = results[0].toDart;
      final schemaRaw = results[1].toDart;
      final decodedCols = jsonDecode(colsRaw);
      final decodedSchema = jsonDecode(schemaRaw);
      final nextSchema = <String, String>{};
      if (decodedSchema is Map) {
        for (final entry in decodedSchema.entries) {
          nextSchema[entry.key.toString()] = entry.value.toString().toLowerCase();
        }
      }
      if (decodedCols is List && mounted) {
        final cols = decodedCols
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
        if (cols.isNotEmpty) {
          setState(() {
            _discoveredColumns = cols;
            _schema = nextSchema;
            if (_searchColumn == null || !cols.contains(_searchColumn)) {
              _searchColumn = cols.first;
            }
            if (widget.config != null) {
              _filters = PerspectiveFilterRule.extractFromConfig(
                widget.config,
                schema: nextSchema,
              );
            }
          });
        }
      }
    } catch (_) {}
  }

  Future<List<String>> _loadDistinctValues(String column) async {
    final h = _handle;
    if (h == null || _bridge == null) return const [];
    try {
      final raw = (await _bridge!.getDistinctValues(h, column, 200).toDart).toDart;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _applyFilters() async {
    final h = _handle;
    if (h == null || _bridge == null) return;
    final cols = _effectiveColumns;
    final searchCol =
        (_searchColumn != null && cols.contains(_searchColumn))
            ? _searchColumn
            : (cols.isNotEmpty ? cols.first : null);
    final combined = <List<Object?>>[
      for (final f in _filters) ...f.toPerspectiveFilters(),
      if (searchCol != null && _searchQuery.trim().isNotEmpty)
        [searchCol, 'contains', _searchQuery.trim()],
    ];
    try {
      await _bridge!
          .restoreConfig(h, {'filter': combined}.jsify() as JSObject)
          .toDart;
      if (widget.onConfigChanged != null) {
        final raw = (await _bridge!.saveConfig(h).toDart).toDart;
        final decoded = (jsonDecode(raw) as Map).cast<String, Object?>();
        widget.onConfigChanged?.call(decoded);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _container.removeEventListener('pointerdown', _onPointerOrFocusIn);
    _container.removeEventListener('focusin', _onPointerOrFocusIn);
    _container.removeEventListener('keydown', _onKeyBubble);
    _container.removeEventListener('keyup', _onKeyBubble);
    _container.removeEventListener('keypress', _onKeyBubble);
    _resizeObserver?.disconnect();
    widget.controller?._detach();
    final h = _handle;
    _handle = null;
    if (h != null) {
      _bridge?.destroy(h);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showFilterBar) {
      return HtmlElementView(viewType: _viewType);
    }

    final cs = Theme.of(context).colorScheme;
    final activeCount =
        _filters.length + (_searchQuery.trim().isNotEmpty ? 1 : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            border: Border(
              bottom: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
          ),
          child: Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(
                  () => _filterBarExpanded = !_filterBarExpanded,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _filterBarExpanded
                            ? Icons.filter_alt_off_outlined
                            : Icons.filter_alt_outlined,
                        size: 14,
                        color: activeCount > 0 ? cs.primary : cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        activeCount > 0
                            ? '${AppLocalizations.tr('Filtros')} ($activeCount)'
                            : AppLocalizations.tr('Buscar / Filtros'),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: activeCount > 0
                              ? cs.primary
                              : cs.onSurfaceVariant,
                          fontWeight: activeCount > 0
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              if (activeCount > 0)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 22),
                  ),
                  onPressed: () {
                    setState(() {
                      _filters = const [];
                      _searchQuery = '';
                    });
                    _applyFilters();
                  },
                  child: Text(
                    AppLocalizations.tr('Limpar'),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
            ],
          ),
        ),
        if (_filterBarExpanded)
          PerspectiveFilterBar(
            columns: _effectiveColumns,
            schema: _schema,
            onLoadDistinctValues: _loadDistinctValues,
            searchColumn: _searchColumn,
            searchQuery: _searchQuery,
            filters: _filters,
            onSearchColumnChanged: (col) {
              setState(() => _searchColumn = col);
              if (_searchQuery.trim().isNotEmpty) _applyFilters();
            },
            onSearchChanged: (q) {
              setState(() => _searchQuery = q);
              _applyFilters();
            },
            onAddFilter: (rule) {
              setState(() => _filters = [..._filters, rule]);
              _applyFilters();
            },
            onRemoveFilter: (idx) {
              final next = [..._filters]..removeAt(idx);
              setState(() => _filters = next);
              _applyFilters();
            },
            onClearAll: () {
              setState(() {
                _filters = const [];
                _searchQuery = '';
              });
              _applyFilters();
            },
          ),
        Expanded(child: HtmlElementView(viewType: _viewType)),
      ],
    );
  }
}
