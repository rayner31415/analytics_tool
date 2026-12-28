import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:sliver_dashboard/sliver_dashboard.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/perspective_viewer_widget.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../notebooks/models/notebook_models.dart';
import '../../notebooks/widgets/notebook_output_renderer.dart';
import 'kpi_canvas_widget.dart';

/// Data model for a single nested card inside a carousel slide's [SliverDashboard].
class _CarouselSlideItem {
  _CarouselSlideItem({
    required this.id,
    required this.title,
    required this.tableName,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.config,
  });

  final String id;
  final String title;
  final String tableName;
  int x;
  int y;
  int w;
  int h;
  Map<String, Object?> config;

  factory _CarouselSlideItem.fromJson(Map<String, Object?> json, int idx) {
    final rawCfg = json['perspective_config'] ?? json['config'];
    return _CarouselSlideItem(
      id: (json['item_id'] ?? json['id'] ?? 'nested-$idx').toString(),
      title: (json['title'] ?? 'Card $idx').toString(),
      tableName: (json['table_name'] ?? '').toString(),
      x: (json['x'] as num?)?.toInt() ?? 0,
      y: (json['y'] as num?)?.toInt() ?? 0,
      w: (json['w'] as num?)?.toInt() ?? 12,
      h: (json['h'] as num?)?.toInt() ?? 8,
      config: rawCfg is Map
          ? Map<String, Object?>.from(rawCfg)
          : <String, Object?>{},
    );
  }

  Map<String, Object?> toJson() => {
        'item_id': id,
        'title': title,
        'table_name': tableName,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'perspective_config': config,
      };
}

/// Data model for a single carousel slide holding a nested [SliverDashboard].
class _CarouselSlide {
  _CarouselSlide({
    required this.id,
    required this.title,
    required this.items,
  });

  final String id;
  String title;
  final List<_CarouselSlideItem> items;

  factory _CarouselSlide.fromJson(Map<String, Object?> json, int idx) {
    final rawItems = (json['items'] as List?) ?? const [];
    final items = < _CarouselSlideItem>[];
    for (var i = 0; i < rawItems.length; i++) {
      final entry = rawItems[i];
      if (entry is Map) {
        items.add(
          _CarouselSlideItem.fromJson(Map<String, Object?>.from(entry), i + 1),
        );
      }
    }
    return _CarouselSlide(
      id: (json['id'] ?? 'slide-${idx + 1}').toString(),
      title: (json['title'] ?? 'Slide ${idx + 1}').toString(),
      items: items,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'items': items.map((e) => e.toJson()).toList(),
      };
}

class _NestedGridDragToken {
  const _NestedGridDragToken();
}

/// Modular Carousel Viewer widget where each slide card embeds its own
/// interactive [SliverDashboard] so users can drop, drag, and resize elements
/// independently per slide.
class CarouselCanvasWidget extends StatefulWidget {
  const CarouselCanvasWidget({
    super.key,
    required this.config,
    required this.apiClient,
    required this.isEditing,
    required this.onConfigChanged,
    this.isDraggingSidebarTab = false,
    this.onDropConsumed,
  });

  final Map<String, Object?> config;
  final AnalyticsFastApiClient apiClient;
  final bool isEditing;
  final ValueChanged<Map<String, Object?>> onConfigChanged;
  final bool isDraggingSidebarTab;
  final VoidCallback? onDropConsumed;

  @override
  State<CarouselCanvasWidget> createState() => _CarouselCanvasWidgetState();
}

class _CarouselCanvasWidgetState extends State<CarouselCanvasWidget> {
  late final PageController _pageController;
  final List<_CarouselSlide> _slides = [];
  final Map<String, DashboardController> _controllers = {};
  final Map<String, void Function()> _layoutUnsubs = {};
  final Map<String, Object> _rowsCache = {};
  final Map<String, String> _loadErrors = {};
  final Set<String> _loadingIds = {};

  int _currentPage = 0;
  bool _autoPlay = false;
  int _intervalSeconds = 8;
  bool _showIndicators = true;
  Timer? _autoPlayTimer;
  int _seq = 0;
  bool _suppressSync = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _hydrateFromConfig(widget.config);
    _configureAutoPlayTimer();
  }

  @override
  void didUpdateWidget(covariant CarouselCanvasWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isEditing != widget.isEditing) {
      for (final ctrl in _controllers.values) {
        ctrl.setEditMode(widget.isEditing);
      }
      _configureAutoPlayTimer();
    }
    if (oldWidget.config != widget.config && !_suppressSync) {
      final oldSlides = (oldWidget.config['slides'] as List?)?.length ?? 0;
      final newSlides = (widget.config['slides'] as List?)?.length ?? 0;
      if (oldSlides != newSlides) {
        _hydrateFromConfig(widget.config);
      }
    }
  }

  @override
  void dispose() {
    _autoPlayTimer?.cancel();
    _disposeControllers();
    _pageController.dispose();
    super.dispose();
  }

  void _disposeControllers() {
    for (final unsub in _layoutUnsubs.values) {
      unsub();
    }
    _layoutUnsubs.clear();
    for (final ctrl in _controllers.values) {
      ctrl.dispose();
    }
    _controllers.clear();
  }

  void _hydrateFromConfig(Map<String, Object?> cfg) {
    _disposeControllers();
    _slides.clear();
    _autoPlay = cfg['auto_play'] == true;
    _intervalSeconds = ((cfg['interval_seconds'] as num?)?.toInt() ?? 8).clamp(
      2,
      120,
    );
    _showIndicators = cfg['show_indicators'] != false;

    final rawSlides = (cfg['slides'] as List?) ?? const [];
    for (var i = 0; i < rawSlides.length; i++) {
      final entry = rawSlides[i];
      if (entry is Map) {
        _slides.add(
          _CarouselSlide.fromJson(Map<String, Object?>.from(entry), i),
        );
      }
    }
    if (_slides.isEmpty) {
      _slides.add(_CarouselSlide(id: 'slide-1', title: 'Slide 1', items: []));
    }
    if (_currentPage >= _slides.length) {
      _currentPage = _slides.length - 1;
    }

    for (final slide in _slides) {
      _ensureControllerForSlide(slide);
      for (final item in slide.items) {
        _ensureItemDataLoaded(item);
      }
    }
  }

  DashboardController _ensureControllerForSlide(_CarouselSlide slide) {
    final existing = _controllers[slide.id];
    if (existing != null) return existing;

    final initialLayout = slide.items
        .map(
          (item) => LayoutItem(
            id: item.id,
            x: item.x,
            y: item.y,
            w: item.w,
            h: item.h,
            minW: 2,
            minH: 2,
            isDraggable: true,
            isResizable: true,
          ),
        )
        .toList();

    final ctrl = DashboardController(
      initialSlotCount: 12,
      initialLayout: initialLayout,
    )..setEditMode(widget.isEditing);

    _controllers[slide.id] = ctrl;
    _layoutUnsubs[slide.id] = ctrl.layout.subscribe((_) {
      _syncSlideLayout(slide, ctrl);
    });
    return ctrl;
  }

  void _syncSlideLayout(_CarouselSlide slide, DashboardController ctrl) {
    var changed = false;
    for (final layoutItem in ctrl.layout.value) {
      final match = slide.items.where((e) => e.id == layoutItem.id).firstOrNull;
      if (match != null &&
          (match.x != layoutItem.x ||
              match.y != layoutItem.y ||
              match.w != layoutItem.w ||
              match.h != layoutItem.h)) {
        match.x = layoutItem.x;
        match.y = layoutItem.y;
        match.w = layoutItem.w;
        match.h = layoutItem.h;
        changed = true;
      }
    }
    if (changed) {
      _emitConfig();
    }
  }

  void _emitConfig() {
    final payload = <String, Object?>{
      'type': 'carousel',
      'auto_play': _autoPlay,
      'interval_seconds': _intervalSeconds,
      'show_indicators': _showIndicators,
      'slides': _slides.map((s) => s.toJson()).toList(),
    };
    _suppressSync = true;
    widget.onConfigChanged(payload);
    _suppressSync = false;
  }

  void _configureAutoPlayTimer() {
    _autoPlayTimer?.cancel();
    if (!_autoPlay || widget.isEditing || _slides.length <= 1) return;
    _autoPlayTimer = Timer.periodic(
      Duration(seconds: _intervalSeconds),
      (_) {
        if (!mounted || !_pageController.hasClients || _slides.length <= 1) {
          return;
        }
        final next = (_currentPage + 1) % _slides.length;
        _pageController.animateToPage(
          next,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
        );
      },
    );
  }

  Future<void> _ensureItemDataLoaded(_CarouselSlideItem item) async {
    final cfgType = item.config['type']?.toString();
    if (cfgType == 'kpi' ||
        cfgType == 'notebook_markdown' ||
        cfgType == 'notebook_output' ||
        item.tableName.isEmpty ||
        item.tableName.startsWith('notebook_')) {
      return;
    }
    if (_rowsCache.containsKey(item.id) || _loadingIds.contains(item.id)) {
      return;
    }
    _loadingIds.add(item.id);
    _loadErrors.remove(item.id);
    try {
      final data = await widget.apiClient.executeQueryArrow(
        'SELECT * FROM ${item.tableName} LIMIT 50000',
      );
      if (!mounted) return;
      setState(() => _rowsCache[item.id] = data);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadErrors[item.id] = '$e');
    } finally {
      _loadingIds.remove(item.id);
    }
  }

  void _addSlide() {
    _seq++;
    final newSlide = _CarouselSlide(
      id: 'slide-${DateTime.now().microsecondsSinceEpoch}-$_seq',
      title: 'Slide ${_slides.length + 1}',
      items: [],
    );
    setState(() {
      _slides.add(newSlide);
      _ensureControllerForSlide(newSlide);
      _currentPage = _slides.length - 1;
    });
    _emitConfig();
    _configureAutoPlayTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pageController.hasClients) {
        _pageController.animateToPage(
          _currentPage,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _renameCurrentSlide() async {
    if (_slides.isEmpty) return;
    final slide = _slides[_currentPage];
    final ctrl = TextEditingController(text: slide.title);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Renomear slide'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Título do slide',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && result.isNotEmpty && mounted) {
      setState(() => slide.title = result);
      _emitConfig();
    }
  }

  void _deleteCurrentSlide() {
    if (_slides.length <= 1) return;
    final slide = _slides[_currentPage];
    _layoutUnsubs.remove(slide.id)?.call();
    _controllers.remove(slide.id)?.dispose();
    setState(() {
      _slides.removeAt(_currentPage);
      if (_currentPage >= _slides.length) {
        _currentPage = _slides.length - 1;
      }
    });
    _emitConfig();
    _configureAutoPlayTimer();
    if (_pageController.hasClients) {
      _pageController.jumpToPage(_currentPage);
    }
  }

  void _addDroppedItemToSlide(
    _CarouselSlide slide,
    Map<String, Object?> data,
  ) {
    _seq++;
    final id = 'citem-${DateTime.now().microsecondsSinceEpoch}-$_seq';
    final title = (data['title'] ?? data['table_name'] ?? 'Item').toString();
    final tableName = (data['table_name'] ?? '').toString();
    final rawCfg = data['perspective_config'];
    final cfg = rawCfg is Map
        ? Map<String, Object?>.from(rawCfg)
        : <String, Object?>{};
    final nextY = slide.items.fold<int>(
      0,
      (acc, el) => el.y + el.h > acc ? el.y + el.h : acc,
    );
    final item = _CarouselSlideItem(
      id: id,
      title: title,
      tableName: tableName,
      x: 0,
      y: nextY,
      w: 12,
      h: 8,
      config: cfg,
    );
    final ctrl = _ensureControllerForSlide(slide);
    setState(() {
      slide.items.add(item);
      ctrl.addItem(
        LayoutItem(
          id: item.id,
          x: item.x,
          y: item.y,
          w: item.w,
          h: item.h,
          minW: 2,
          minH: 2,
          isDraggable: true,
          isResizable: true,
        ),
      );
    });
    _ensureItemDataLoaded(item);
    _emitConfig();
  }

  void _addKpiToSlide(_CarouselSlide slide) {
    _seq++;
    final id = 'ckpi-${DateTime.now().microsecondsSinceEpoch}-$_seq';
    final nextY = slide.items.fold<int>(
      0,
      (acc, el) => el.y + el.h > acc ? el.y + el.h : acc,
    );
    final item = _CarouselSlideItem(
      id: id,
      title: 'KPI',
      tableName: 'kpi',
      x: 0,
      y: nextY,
      w: 6,
      h: 5,
      config: const {
        'type': 'kpi',
        'title': 'Novo KPI',
        'table_name': '',
        'value_column': '',
        'aggregation': 'sum',
      },
    );
    final ctrl = _ensureControllerForSlide(slide);
    setState(() {
      slide.items.add(item);
      ctrl.addItem(
        LayoutItem(
          id: item.id,
          x: item.x,
          y: item.y,
          w: item.w,
          h: item.h,
          minW: 2,
          minH: 2,
          isDraggable: true,
          isResizable: true,
        ),
      );
    });
    _emitConfig();
  }

  void _removeNestedItem(_CarouselSlide slide, String itemId) {
    final ctrl = _controllers[slide.id];
    setState(() {
      slide.items.removeWhere((e) => e.id == itemId);
      _rowsCache.remove(itemId);
      _loadErrors.remove(itemId);
      ctrl?.removeItem(itemId);
    });
    _emitConfig();
  }

  void _goToPage(int index) {
    if (index < 0 || index >= _slides.length) return;
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final activeSlide = _slides[_currentPage];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top header / toolbar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
            border: Border(
              bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.view_carousel_rounded, size: 16, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  activeSlide.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (widget.isEditing) ...[
                IconButton(
                  tooltip: 'Renomear slide',
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  visualDensity: VisualDensity.compact,
                  onPressed: _renameCurrentSlide,
                ),
                IconButton(
                  tooltip: 'Adicionar KPI neste slide',
                  icon: const Icon(Icons.add_chart_rounded, size: 16),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _addKpiToSlide(activeSlide),
                ),
                IconButton(
                  tooltip: _autoPlay ? 'Desativar auto-play' : 'Ativar auto-play',
                  icon: Icon(
                    _autoPlay
                        ? Icons.pause_circle_outline_rounded
                        : Icons.play_circle_outline_rounded,
                    size: 16,
                    color: _autoPlay ? cs.primary : null,
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    setState(() => _autoPlay = !_autoPlay);
                    _emitConfig();
                    _configureAutoPlayTimer();
                  },
                ),
                if (_autoPlay)
                  DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: _intervalSeconds,
                      isDense: true,
                      style: theme.textTheme.labelSmall,
                      items: const [
                        DropdownMenuItem(value: 5, child: Text('5s')),
                        DropdownMenuItem(value: 8, child: Text('8s')),
                        DropdownMenuItem(value: 15, child: Text('15s')),
                        DropdownMenuItem(value: 30, child: Text('30s')),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _intervalSeconds = v);
                        _emitConfig();
                        _configureAutoPlayTimer();
                      },
                    ),
                  ),
                IconButton(
                  tooltip: 'Novo slide',
                  icon: const Icon(Icons.add_rounded, size: 17),
                  visualDensity: VisualDensity.compact,
                  onPressed: _addSlide,
                ),
                if (_slides.length > 1)
                  IconButton(
                    tooltip: 'Excluir slide atual',
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 16,
                      color: cs.error,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: _deleteCurrentSlide,
                  ),
              ] else ...[
                Text(
                  '${_currentPage + 1}/${_slides.length}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),

        // Carousel PageView (each slide embeds a nested SliverDashboard)
        Expanded(
          child: Stack(
            children: [
              PageView.builder(
                controller: _pageController,
                physics: widget.isEditing
                    ? const NeverScrollableScrollPhysics()
                    : null,
                itemCount: _slides.length,
                onPageChanged: (idx) => setState(() => _currentPage = idx),
                itemBuilder: (context, idx) {
                  final slide = _slides[idx];
                  return _buildSlideSurface(theme, cs, slide);
                },
              ),
              if (_slides.length > 1) ...[
                Positioned(
                  left: 6,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _NavArrowButton(
                      icon: Icons.chevron_left_rounded,
                      onPressed: _currentPage > 0
                          ? () => _goToPage(_currentPage - 1)
                          : () => _goToPage(_slides.length - 1),
                    ),
                  ),
                ),
                Positioned(
                  right: 6,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _NavArrowButton(
                      icon: Icons.chevron_right_rounded,
                      onPressed: _currentPage < _slides.length - 1
                          ? () => _goToPage(_currentPage + 1)
                          : () => _goToPage(0),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        // Bottom indicators
        if (_showIndicators && _slides.length > 1)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _slides.length; i++)
                  InkWell(
                    onTap: () => _goToPage(i),
                    borderRadius: BorderRadius.circular(999),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _currentPage ? 18 : 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: i == _currentPage
                            ? cs.primary
                            : cs.outlineVariant.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSlideSurface(
    ThemeData theme,
    ColorScheme cs,
    _CarouselSlide slide,
  ) {
    final ctrl = _ensureControllerForSlide(slide);
    return DragTarget<Map<String, Object?>>(
      onAcceptWithDetails: (details) {
        widget.onDropConsumed?.call();
        _addDroppedItemToSlide(slide, details.data);
      },
      builder: (context, candidates, _) {
        final highlight = candidates.isNotEmpty || widget.isDraggingSidebarTab;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          margin: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusSm),
            border: highlight
                ? Border.all(
                    color: cs.primary,
                    width: candidates.isNotEmpty ? 2 : 1,
                  )
                : null,
          ),
          child: slide.items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.dashboard_customize_outlined,
                        size: 28,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.isEditing
                            ? 'Arraste relatórios para este slide ou clique em + KPI'
                            : 'Slide vazio',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                )
              : Dashboard<_NestedGridDragToken>(
                  controller: ctrl,
                  dragStartGesture: DragStartGesture.tap,
                  itemBuilder: (context, layoutItem) {
                    final item = slide.items
                        .where((e) => e.id == layoutItem.id)
                        .firstOrNull;
                    if (item == null) return const SizedBox.shrink();
                    return _buildNestedCard(theme, cs, slide, item);
                  },
                ),
        );
      },
    );
  }

  Widget _buildNestedCard(
    ThemeData theme,
    ColorScheme cs,
    _CarouselSlide slide,
    _CarouselSlideItem item,
  ) {
    final cfgType = item.config['type']?.toString();
    Widget body;

    if (cfgType == 'notebook_markdown') {
      body = SingleChildScrollView(
        padding: const EdgeInsets.all(AppTokens.space8),
        child: GptMarkdown(
          (item.config['markdown'] ?? '').toString(),
          useDollarSignsForLatex: true,
        ),
      );
    } else if (cfgType == 'notebook_output') {
      body = SingleChildScrollView(
        padding: const EdgeInsets.all(AppTokens.space8),
        child: NotebookOutputRenderer(
          outputs: ((item.config['outputs'] as List?) ?? const [])
              .whereType<Map>()
              .map(
                (o) => NotebookCellOutput.fromJson(
                  Map<String, dynamic>.from(o),
                ),
              )
              .toList(),
        ),
      );
    } else if (cfgType == 'kpi') {
      body = KpiCanvasWidget(
        config: KpiCardConfig.fromJson(item.config),
        apiClient: widget.apiClient,
        isEditing: widget.isEditing,
        onConfigChanged: (updated) {
          item.config = Map<String, Object?>.from(updated.toJson());
          _emitConfig();
        },
      );
    } else if (_loadErrors.containsKey(item.id)) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            _loadErrors[item.id]!,
            style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
          ),
        ),
      );
    } else if (!_rowsCache.containsKey(item.id)) {
      body = const Padding(
        padding: EdgeInsets.all(8),
        child: TableSkeleton(rows: 5, columns: 4),
      );
    } else {
      body = PerspectiveViewerWidget(
        key: ValueKey('carousel-psp-${item.id}'),
        data: _rowsCache[item.id]!,
        config: item.config,
        defaultSettingsOpen: false,
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
            child: Row(
              children: [
                if (widget.isEditing)
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Icon(Icons.drag_indicator_rounded, size: 14),
                  ),
                Expanded(
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (widget.isEditing)
                  InkWell(
                    onTap: () => _removeNestedItem(slide, item.id),
                    child: Icon(Icons.close_rounded, size: 14, color: cs.error),
                  ),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _NavArrowButton extends StatelessWidget {
  const _NavArrowButton({
    required this.icon,
    required this.onPressed,
  });

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface.withValues(alpha: 0.85),
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 20, color: cs.onSurface),
        ),
      ),
    );
  }
}
