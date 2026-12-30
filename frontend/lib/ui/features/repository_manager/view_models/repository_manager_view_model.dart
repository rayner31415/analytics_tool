import 'package:flutter/foundation.dart';

import '../../../../data/services/core_django_client.dart';
import '../models/repository_node.dart';
import '../../../core/messaging/app_messaging.dart';

class RepositoryManagerViewModel extends ChangeNotifier {
  RepositoryManagerViewModel({required CoreDjangoClient authClient})
      : _authClient = authClient {
    _authClient.repositoryRevision.addListener(_onRepositoryMutated);
  }

  final CoreDjangoClient _authClient;

  void _onRepositoryMutated() {
    if (!_isBusy && !_isLoading) {
      refresh();
    }
  }

  bool get isAdmin => _authClient.isAdmin;

  List<RepositoryNode> _allNodes = const [];
  List<RepositoryNode> _visibleNodes = const [];
  List<RepositoryOwner> _owners = const [];

  int? _currentFolderId;
  final List<int?> _backStack = [];
  RepositoryNodeType? _activeTypeFilter;
  String _searchQuery = '';
  int? _selectedOwnerId;
  RepositoryNode? _selectedNode;

  bool _isGridView = true;
  bool _showInspector = true;
  bool _isLoading = false;
  bool _isBusy = false;
  String? _errorMessage;

  List<RepositoryNode> get allNodes => _allNodes;
  List<RepositoryNode> get visibleNodes => _visibleNodes;
  List<RepositoryOwner> get owners => _owners;

  int? get currentFolderId => _currentFolderId;
  bool get canNavigateBack => _backStack.isNotEmpty;
  bool get canNavigateUp =>
      _currentFolderId != null || _activeTypeFilter != null;

  RepositoryNodeType? get activeTypeFilter => _activeTypeFilter;
  String get searchQuery => _searchQuery;
  int? get selectedOwnerId => _selectedOwnerId;
  RepositoryNode? get selectedNode => _selectedNode;

  bool get isGridView => _isGridView;
  bool get showInspector => _showInspector;
  bool get isLoading => _isLoading;
  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;

  List<RepositoryNode> get folderTree =>
      _allNodes.where((n) => n.isFolder).toList();

  RepositoryNode? get currentFolder {
    if (_currentFolderId == null) return null;
    for (final node in _allNodes) {
      if (node.id == _currentFolderId) return node;
    }
    return null;
  }

  List<RepositoryAncestor> get breadcrumbs {
    final folder = currentFolder;
    if (folder == null) return const [];
    return [
      ...folder.ancestors,
      RepositoryAncestor(id: folder.id, name: folder.name),
    ];
  }

  Future<void> initialize() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (isAdmin) {
        final rawOwners = await _authClient.listRepositoryOwners();
        _owners = rawOwners.map(RepositoryOwner.fromJson).toList();
      }
      await _loadNodes();
    } catch (e) {
      _errorMessage = 'Erro ao carregar repositório: ${AppMessaging.extractMessage(e)}';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _loadNodes();
    } catch (e) {
      _errorMessage = 'Erro ao atualizar repositório: ${AppMessaging.extractMessage(e)}';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadNodes() async {
    final rawAll = await _authClient.listRepositoryNodes(
      flat: true,
      ownerId: _selectedOwnerId,
    );
    _allNodes = rawAll.map(RepositoryNode.fromJson).toList();

    if (_currentFolderId != null &&
        !_allNodes.any((n) => n.id == _currentFolderId && n.isFolder)) {
      _currentFolderId = null;
    }

    if (_activeTypeFilter != null || _searchQuery.trim().isNotEmpty) {
      final rawVisible = await _authClient.listRepositoryNodes(
        flat: true,
        nodeType: _activeTypeFilter?.apiValue,
        search: _searchQuery.trim().isEmpty ? null : _searchQuery.trim(),
        ownerId: _selectedOwnerId,
      );
      _visibleNodes = rawVisible.map(RepositoryNode.fromJson).toList();
    } else {
      final rawVisible = await _authClient.listRepositoryNodes(
        parentId: _currentFolderId,
        rootOnly: _currentFolderId == null,
        ownerId: _selectedOwnerId,
      );
      _visibleNodes = rawVisible.map(RepositoryNode.fromJson).toList();
    }

    if (_selectedNode != null) {
      final match = _allNodes.where((n) => n.id == _selectedNode!.id);
      _selectedNode = match.isNotEmpty ? match.first : null;
    }
  }

  Future<void> openFolder(int? folderId, {bool recordHistory = true}) async {
    if (recordHistory &&
        (_currentFolderId != folderId || _activeTypeFilter != null)) {
      _backStack.add(_currentFolderId);
    }
    _activeTypeFilter = null;
    _searchQuery = '';
    _currentFolderId = folderId;
    _selectedNode = null;
    await refresh();
  }

  Future<void> navigateBack() async {
    if (_backStack.isEmpty) return;
    final previous = _backStack.removeLast();
    await openFolder(previous, recordHistory: false);
  }

  Future<void> navigateUp() async {
    if (_activeTypeFilter != null) {
      await setTypeFilter(null);
      return;
    }
    final parentId = currentFolder?.parentId;
    await openFolder(parentId);
  }

  Future<void> setTypeFilter(RepositoryNodeType? type) async {
    _activeTypeFilter = type;
    if (type != null) {
      _currentFolderId = null;
    }
    _selectedNode = null;
    await refresh();
  }

  Future<void> setSearchQuery(String query) async {
    _searchQuery = query;
    await refresh();
  }

  Future<void> setSelectedOwnerId(int? ownerId) async {
    _selectedOwnerId = ownerId;
    _currentFolderId = null;
    _backStack.clear();
    _selectedNode = null;
    await refresh();
  }

  void selectNode(RepositoryNode? node) {
    _selectedNode = node;
    notifyListeners();
  }

  void toggleViewMode(bool grid) {
    if (_isGridView == grid) return;
    _isGridView = grid;
    notifyListeners();
  }

  void toggleInspector() {
    _showInspector = !_showInspector;
    notifyListeners();
  }

  Future<bool> createFolder({
    required String name,
    String description = '',
    String color = '',
  }) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _authClient.createRepositoryNode({
        'name': name.trim(),
        'node_type': RepositoryNodeType.folder.apiValue,
        'description': description.trim(),
        if (color.isNotEmpty) 'color': color,
        if (_currentFolderId != null) 'parent_id': _currentFolderId,
      });
      await _loadNodes();
      return true;
    } catch (e) {
      _errorMessage = 'Erro ao criar pasta: ${AppMessaging.extractMessage(e)}';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> linkResource(AvailableRepositoryResource resource) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _authClient.createRepositoryNode({
        'name': resource.name,
        'node_type': resource.nodeType.apiValue,
        'description': resource.description,
        'resource_id': resource.resourceId,
        'metadata': resource.metadata,
        if (_currentFolderId != null) 'parent_id': _currentFolderId,
      });
      await _loadNodes();
      return true;
    } catch (e) {
      _errorMessage = 'Erro ao vincular item: ${AppMessaging.extractMessage(e)}';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> renameNode(
    RepositoryNode node, {
    required String name,
    String? description,
  }) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _authClient.updateRepositoryNode(node.id, {
        'name': name.trim(),
        if (description != null) 'description': description.trim(),
      });
      await _loadNodes();
      return true;
    } catch (e) {
      _errorMessage = 'Erro ao renomear item: ${AppMessaging.extractMessage(e)}';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> moveNode(RepositoryNode node, {int? targetParentId}) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _authClient.moveRepositoryNode(
        node.id,
        targetParentId: targetParentId,
      );
      await _loadNodes();
      return true;
    } catch (e) {
      _errorMessage = 'Erro ao mover item: ${AppMessaging.extractMessage(e)}';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> deleteNode(RepositoryNode node) async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _authClient.deleteRepositoryNode(node.id);
      if (_selectedNode?.id == node.id) {
        _selectedNode = null;
      }
      await _loadNodes();
      return true;
    } catch (e) {
      _errorMessage = 'Erro ao excluir item: ${AppMessaging.extractMessage(e)}';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<int> syncUnfiled() async {
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final count = await _authClient.syncRepositoryNodes();
      await _loadNodes();
      return count;
    } catch (e) {
      _errorMessage = 'Erro ao sincronizar itens: ${AppMessaging.extractMessage(e)}';
      return 0;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<List<AvailableRepositoryResource>> fetchAvailableResources() async {
    final raw = await _authClient.listAvailableRepositoryResources(
      ownerId: _selectedOwnerId,
    );
    return raw.map(AvailableRepositoryResource.fromJson).toList();
  }

  List<RepositoryNode> validMoveDestinations(RepositoryNode node) {
    return _allNodes.where((candidate) {
      if (!candidate.isFolder) return false;
      if (candidate.ownerId != node.ownerId) return false;
      if (candidate.id == node.id) return false;
      if (candidate.ancestors.any((a) => a.id == node.id)) return false;
      return true;
    }).toList();
  }

  /// Returns `true` when [dragged] can be moved into [targetFolderId]
  /// (`null` means root). Prevents no-ops, cycles, and cross-owner moves.
  bool canDropNode(RepositoryNode dragged, {required int? targetFolderId}) {
    if (dragged.parentId == targetFolderId) return false;
    if (targetFolderId == null) return true;
    if (dragged.id == targetFolderId) return false;

    RepositoryNode? target;
    for (final candidate in _allNodes) {
      if (candidate.id == targetFolderId) {
        target = candidate;
        break;
      }
    }
    if (target == null || !target.isFolder) return false;
    if (target.ownerId != dragged.ownerId) return false;
    if (target.ancestors.any((a) => a.id == dragged.id)) return false;
    return true;
  }

  String folderDisplayName(int? folderId) {
    if (folderId == null) return 'Início (Raiz)';
    for (final node in _allNodes) {
      if (node.id == folderId) return node.name;
    }
    return 'pasta selecionada';
  }

  @override
  void dispose() {
    _authClient.repositoryRevision.removeListener(_onRepositoryMutated);
    super.dispose();
  }
}

