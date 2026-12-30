import 'package:flutter/foundation.dart';
import 'package:sliver_dashboard/sliver_dashboard.dart';

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/messaging/app_messaging.dart';
/// Data model for a single card placed on the [SliverDashboard] canvas.
class CanvasCardData {
  CanvasCardData({
    required this.id,
    required this.title,
    required this.tableName,
    required this.rows,
    this.config,
  });

  final String id;
  final String title;
  final String tableName;
  final Object rows;
  final Map<String, Object?>? config;
}

/// ViewModel managing reports tree, dropped cards, and edit mode for [DashboardCanvasView].
class DashboardCanvasViewModel extends ChangeNotifier {
  DashboardCanvasViewModel({required CoreDjangoClient authClient})
    : _authClient = authClient,
      _apiClient = AnalyticsFastApiClient(authClient: authClient),
      dashboardController = DashboardController(
        initialSlotCount: 24,
        initialLayout: [],
      )..setEditMode(true) {
    _layoutUnsub = dashboardController.layout.subscribe((_) {
      notifyListeners();
    });
    _authClient.reportsRevision.addListener(_onReportsMutated);
  }

  void _onReportsMutated() {
    if (!_loadingReports) {
      loadReports();
    }
  }

  late final void Function() _layoutUnsub;

  final CoreDjangoClient _authClient;
  CoreDjangoClient get authClient => _authClient;
  final AnalyticsFastApiClient _apiClient;
  final DashboardController dashboardController;

  List<Map<String, Object?>> _reports = const [];
  List<Map<String, Object?>> get reports => _reports;

  List<Map<String, dynamic>> _notebooks = const [];
  List<Map<String, dynamic>> get notebooks => _notebooks;

  final Map<String, CanvasCardData> _cards = {};
  Map<String, CanvasCardData> get cards => _cards;

  int _cardCounter = 0;

  bool _isDraggingSidebarTab = false;
  bool get isDraggingSidebarTab => _isDraggingSidebarTab;

  bool _dropConsumedByMultiTab = false;

  void setDraggingSidebarTab(bool dragging) {
    if (dragging) {
      _dropConsumedByMultiTab = false;
    }
    if (_isDraggingSidebarTab != dragging) {
      _isDraggingSidebarTab = dragging;
      notifyListeners();
    }
  }

  void markDropConsumedByMultiTab() {
    _dropConsumedByMultiTab = true;
  }

  bool consumeMultiTabDropFlag() {
    final consumed = _dropConsumedByMultiTab;
    _dropConsumedByMultiTab = false;
    return consumed;
  }

  bool _loadingReports = false;
  bool get loadingReports => _loadingReports;

  bool _editMode = true;
  bool get editMode => _editMode;

  int? _editingDashboardId;
  int? get editingDashboardId => _editingDashboardId;

  String _dashboardTitle = '';
  String get dashboardTitle => _dashboardTitle;

  String? _error;
  String? get error => _error;

  void init({int? dashboardId}) {
    if (_authClient.isAuthenticated) {
      loadReports();
      if (dashboardId != null) {
        loadDashboard(dashboardId);
      }
    }
  }

  void setEditMode(bool value) {
    if (_editMode == value) return;
    _editMode = value;
    dashboardController.setEditMode(value);
    notifyListeners();
  }

  Future<void> loadDashboard(int id) async {
    _error = null;
    try {
      final data = await _authClient.getDashboard(id);
      _editingDashboardId = data['id'] as int?;
      _dashboardTitle = (data['title'] as String?) ?? '';
      for (final key in _cards.keys.toList()) {
        dashboardController.removeItem(key);
      }
      _cards.clear();

      final items = (data['items'] as List<dynamic>? ?? const [])
          .map((e) => (e as Map).cast<String, Object?>())
          .toList();

      for (final item in items) {
        final itemId = (item['item_id'] as String?) ?? 'card-${++_cardCounter}';
        final tableName = (item['table_name'] as String?) ?? '';
        final title = (item['title'] as String?) ?? tableName;
        final cfg = (item['perspective_config'] as Map?)
            ?.cast<String, Object?>();
        if (tableName.isEmpty) continue;
        final cfgType = (item['perspective_config'] as Map?)?['type'];
        final isSpecialWidget =
            tableName == 'multi_tab' ||
            tableName == 'carousel' ||
            tableName.startsWith('notebook_') ||
            cfgType == 'multi_tab' ||
            cfgType == 'carousel' ||
            cfgType == 'kpi' ||
            cfgType == 'notebook_output' ||
            cfgType == 'notebook_markdown';
        final Object rows = isSpecialWidget
            ? const <Map<String, Object?>>[]
            : await _apiClient.executeQueryArrow(
                'SELECT * FROM $tableName LIMIT 100000',
              );
        _cards[itemId] = CanvasCardData(
          id: itemId,
          title: title,
          tableName: tableName,
          rows: rows,
          config: cfg,
        );
        dashboardController.addItem(
          LayoutItem(
            id: itemId,
            x: (item['x'] as int?) ?? 0,
            y: (item['y'] as int?) ?? 0,
            w: (item['w'] as int?) ?? 4,
            h: (item['h'] as int?) ?? 3,
            minW: 2,
            minH: 2,
          ),
        );
      }
      notifyListeners();
    } catch (e) {
      _error = 'Erro ao carregar dashboard: ${AppMessaging.extractMessage(e)}';
      notifyListeners();
    }
  }

  Future<bool> saveDashboard({
    required String title,
    String description = '',
    String iconName = 'dashboard',
    String category = 'geral',
  }) async {
    try {
      final layoutMap = {
        for (final li in dashboardController.layout.value) li.id: li,
      };
      final itemsPayload = _cards.values.map((card) {
        final li = layoutMap[card.id];
        return {
          'item_id': card.id,
          'title': card.title,
          'table_name': card.tableName,
          'perspective_config': card.config ?? const <String, Object?>{},
          'x': li?.x ?? 0,
          'y': li?.y ?? 0,
          'w': li?.w ?? 4,
          'h': li?.h ?? 3,
        };
      }).toList();

      final payload = <String, Object?>{
        'title': title,
        'description': description,
        'icon_name': iconName,
        'category': category,
        'items': itemsPayload,
      };

      final Map<String, Object?> saved;
      if (_editingDashboardId != null) {
        saved = await _authClient.updateDashboard(
          _editingDashboardId!,
          payload,
        );
      } else {
        saved = await _authClient.createDashboard(payload);
        _editingDashboardId = saved['id'] as int?;
      }
      if (_editingDashboardId != null) {
        await loadDashboard(_editingDashboardId!);
      } else {
        _dashboardTitle = title;
        notifyListeners();
      }
      return true;
    } catch (e) {
      _error = 'Erro ao salvar dashboard: ${AppMessaging.extractMessage(e)}';
      notifyListeners();
      return false;
    }
  }

  Future<void> loadReports() async {
    _loadingReports = true;
    _error = null;
    notifyListeners();

    try {
      final results = await Future.wait([
        _authClient.getReports(),
        _authClient.listNotebooks().catchError((_) => <Map<String, dynamic>>[]),
      ]);
      _reports = results[0];
      _notebooks = results[1]
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (e) {
      _error = 'Erro ao carregar relatórios: ${AppMessaging.extractMessage(e)}';
    } finally {
      _loadingReports = false;
      notifyListeners();
    }
  }

  Future<void> addDroppedTab(Map<String, Object?> tabData) async {
    final tableName = tabData['table_name'] as String? ?? '';
    final title = tabData['title'] as String? ?? tableName;
    final config = (tabData['perspective_config'] as Map?)
        ?.cast<String, Object?>();
    if (tableName.isEmpty) return;

    final cfgType = config?['type'];
    final isNotebookWidget = tableName.startsWith('notebook_') ||
        cfgType == 'notebook_output' ||
        cfgType == 'notebook_markdown';

    try {
      final Object rows = isNotebookWidget
          ? const <Map<String, Object?>>[]
          : await _apiClient.executeQueryArrow(
              'SELECT * FROM $tableName LIMIT 100000',
            );
      _cardCounter++;
      final hash = Object.hash(
        tableName,
        title,
        DateTime.now().microsecondsSinceEpoch,
        _cardCounter,
      ).toUnsigned(32).toRadixString(16);
      final id = 'card-$hash-$_cardCounter';
      _cards[id] = CanvasCardData(
        id: id,
        title: title,
        tableName: tableName,
        rows: rows,
        config: config,
      );
      debugPrint(id);
      final idx = _cards.length - 1;
      dashboardController.addItem(
        LayoutItem(
          id: id,
          x: (idx % 2) * 12,
          y: (idx ~/ 2) * 12,
          w: 12,
          h: 12,
          minW: 4,
          minH: 4,
          isDraggable: true,
          isResizable: true,
        ),
      );
      notifyListeners();
    } catch (e) {
      _error = 'Erro ao carregar dados de $tableName: ${AppMessaging.extractMessage(e)}';
      notifyListeners();
    }
  }

  void removeCard(String id) {
    dashboardController.removeItem(id);
    _cards.remove(id);
    notifyListeners();
  }

  void addKpiCard() {
    _cardCounter++;
    final hash = Object.hash(
      'kpi',
      DateTime.now().microsecondsSinceEpoch,
      _cardCounter,
    ).toUnsigned(32).toRadixString(16);
    final id = 'kpi-$hash-$_cardCounter';
    _cards[id] = CanvasCardData(
      id: id,
      title: AppLocalizations.tr('Novo KPI'),
      tableName: 'retail_price',
      rows: const <Map<String, Object?>>[],
      config: const {'type': 'kpi', 'table_name': 'retail_price'},
    );
    final idx = _cards.length - 1;
    dashboardController.addItem(
      LayoutItem(
        id: id,
        x: (idx % 2) * 12,
        y: (idx ~/ 2) * 12,
        w: 8,
        h: 6,
        minW: 4,
        minH: 4,
        isDraggable: true,
        isResizable: true,
      ),
    );
    notifyListeners();
  }

  void addMultiTabCard() {
    _cardCounter++;
    final hash = Object.hash(
      'multi_tab',
      DateTime.now().microsecondsSinceEpoch,
      _cardCounter,
    ).toUnsigned(32).toRadixString(16);
    final id = 'tabs-$hash-$_cardCounter';
    _cards[id] = CanvasCardData(
      id: id,
      title: 'Multi-Tab',
      tableName: 'multi_tab',
      rows: const <Map<String, Object?>>[],
      config: const {
        'type': 'multi_tab',
        'tabs': [
          {'id': 'tab-1', 'title': 'Aba 1', 'icon_name': 'dashboard'},
        ],
      },
    );
    final idx = _cards.length - 1;
    dashboardController.addItem(
      LayoutItem(
        id: id,
        x: (idx % 2) * 12,
        y: (idx ~/ 2) * 12,
        w: 12,
        h: 12,
        minW: 4,
        minH: 4,
        isDraggable: true,
        isResizable: true,
      ),
    );
    notifyListeners();
  }

  void addCarouselCard() {
    _cardCounter++;
    final hash = Object.hash(
      'carousel',
      DateTime.now().microsecondsSinceEpoch,
      _cardCounter,
    ).toUnsigned(32).toRadixString(16);
    final id = 'carousel-$hash-$_cardCounter';
    _cards[id] = CanvasCardData(
      id: id,
      title: 'Carrossel',
      tableName: 'carousel',
      rows: const <Map<String, Object?>>[],
      config: const {
        'type': 'carousel',
        'auto_play': false,
        'interval_seconds': 8,
        'show_indicators': true,
        'slides': [
          {'id': 'slide-1', 'title': 'Slide 1', 'items': []},
          {'id': 'slide-2', 'title': 'Slide 2', 'items': []},
        ],
      },
    );
    final idx = _cards.length - 1;
    dashboardController.addItem(
      LayoutItem(
        id: id,
        x: 0,
        y: (idx ~/ 2) * 12,
        w: 24,
        h: 14,
        minW: 8,
        minH: 6,
        isDraggable: true,
        isResizable: true,
      ),
    );
    notifyListeners();
  }

  void updateCardConfig(String id, Map<String, Object?> config) {
    final existing = _cards[id];
    if (existing == null) return;
    _cards[id] = CanvasCardData(
      id: existing.id,
      title: (config['title'] ?? existing.title).toString(),
      tableName: (config['table_name'] ?? existing.tableName).toString(),
      rows: existing.rows,
      config: config,
    );
    notifyListeners();
  }

  /// Syncs [_cards] when items are deleted via [Dashboard]'s built-in trash/shortcuts.
  void onItemsDeleted(List<LayoutItem> items) {
    var changed = false;
    for (final item in items) {
      if (_cards.remove(item.id) != null) {
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  /// Auto-tiles all cards into a clean 2-column grid (4x3 slots each).
  void autoTile() {
    final ids = _cards.keys.toList();
    if (ids.isEmpty) return;

    for (final id in ids) {
      dashboardController.removeItem(id);
    }
    for (var i = 0; i < ids.length; i++) {
      final col = i % 2;
      final row = i ~/ 2;
      dashboardController.addItem(
        LayoutItem(
          id: ids[i],
          x: col * 12,
          y: row * 12,
          w: 12,
          h: 12,
          minW: 4,
          minH: 4,
          isDraggable: true,
          isResizable: true,
        ),
      );
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _authClient.reportsRevision.removeListener(_onReportsMutated);
    _layoutUnsub();
    dashboardController.dispose();
    super.dispose();
  }
}
