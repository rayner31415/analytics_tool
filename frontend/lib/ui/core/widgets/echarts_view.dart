import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

@JS('echarts.init')
external _EChartsInstance _echartsInit(web.HTMLElement dom);

@JS()
@staticInterop
class _EChartsInstance {}

extension _EChartsInstanceExt on _EChartsInstance {
  external void setOption(JSAny? option, [bool notMerge]);
  external void resize();
  external void dispose();
}

/// Renders an Apache ECharts chart inside an [HtmlElementView] using the
/// global `echarts` script loaded in `web/index.html`.
class EChartsView extends StatefulWidget {
  const EChartsView({
    super.key,
    required this.option,
    this.interactive = true,
  });

  /// ECharts configuration map (converted to JS via [JSObject]).
  final Map<String, Object?> option;

  /// Whether mouse hover, tooltips, zoom, and click interactions are enabled.
  final bool interactive;

  @override
  State<EChartsView> createState() => _EChartsViewState();
}

class _EChartsViewState extends State<EChartsView> {
  static int _nextViewId = 0;

  late final String _viewType;
  late final web.HTMLDivElement _container;
  _EChartsInstance? _chart;
  web.ResizeObserver? _resizeObserver;

  @override
  void initState() {
    super.initState();
    _viewType = 'echarts-view-${_nextViewId++}';
    _container = web.HTMLDivElement()
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.pointerEvents = widget.interactive ? 'auto' : 'none';

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _container,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => _initChart());
  }

  void _initChart() {
    if (!mounted || _chart != null) return;
    _chart = _echartsInit(_container);
    _chart?.setOption(widget.option.jsify(), true);

    _resizeObserver = web.ResizeObserver(
      ((JSArray<web.ResizeObserverEntry> entries, web.ResizeObserver obs) {
        _chart?.resize();
      }).toJS,
    )..observe(_container);
  }

  @override
  void didUpdateWidget(covariant EChartsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.interactive != oldWidget.interactive) {
      _container.style.pointerEvents = widget.interactive ? 'auto' : 'none';
    }
    _chart?.setOption(widget.option.jsify(), true);
  }

  @override
  void dispose() {
    _resizeObserver?.disconnect();
    _chart?.dispose();
    _chart = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewType);
  }
}

