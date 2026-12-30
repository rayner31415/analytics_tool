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
  external void resize([JSAny? opts]);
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
  double _lastW = 0;
  double _lastH = 0;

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
  }

  void _ensureChartAndSize(double width, double height) {
    if (!mounted) return;
    final hasValidSize =
        width.isFinite && height.isFinite && width > 4 && height > 4;
    if (!hasValidSize) return;

    _container.style.width = '${width.floor()}px';
    _container.style.height = '${height.floor()}px';

    if (_chart == null) {
      _chart = _echartsInit(_container);
      _chart?.setOption(widget.option.jsify(), true);
      _lastW = width;
      _lastH = height;
      _chart?.resize(
        {'width': width.floor(), 'height': height.floor()}.jsify(),
      );

      _resizeObserver = web.ResizeObserver(
        ((JSArray<web.ResizeObserverEntry> entries, web.ResizeObserver obs) {
          if (_lastW > 4 && _lastH > 4) {
            _chart?.resize(
              {'width': _lastW.floor(), 'height': _lastH.floor()}.jsify(),
            );
          } else {
            _chart?.resize();
          }
        }).toJS,
      )..observe(_container);
    } else if ((width - _lastW).abs() >= 1 || (height - _lastH).abs() >= 1) {
      _lastW = width;
      _lastH = height;
      _chart?.resize(
        {'width': width.floor(), 'height': height.floor()}.jsify(),
      );
    }
  }

  @override
  void didUpdateWidget(covariant EChartsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.interactive != oldWidget.interactive) {
      _container.style.pointerEvents = widget.interactive ? 'auto' : 'none';
    }
    _chart?.setOption(widget.option.jsify(), true);
    if (_lastW > 4 && _lastH > 4) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _chart?.resize(
            {'width': _lastW.floor(), 'height': _lastH.floor()}.jsify(),
          );
        }
      });
    }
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _ensureChartAndSize(w, h);
        });
        return HtmlElementView(viewType: _viewType);
      },
    );
  }
}
