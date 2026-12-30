import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/analytics_fastapi_client.dart';
import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../repository_manager/models/repository_node.dart';
import '../../repository_manager/widgets/repository_picker_dialog.dart';
import '../models/notebook_models.dart';
import '../widgets/notebook_cell_widget.dart';
import '../widgets/notebook_schedules_dialog.dart';
import '../widgets/notebook_voila_view.dart';
import '../widgets/notebook_workspace_panel.dart';
import '../widgets/publish_notebook_dashboard_dialog.dart';
import '../../../core/messaging/app_messaging.dart';

/// JupyterLab-style Notebook Studio supporting `.ipynb` creation, import,
/// export, editing, and stateful Python & R execution with rich outputs.
class NotebookStudioView extends StatefulWidget {
  const NotebookStudioView({
    super.key,
    required this.djangoClient,
    required this.analyticsClient,
  });

  final CoreDjangoClient djangoClient;
  final AnalyticsFastApiClient analyticsClient;

  @override
  State<NotebookStudioView> createState() => _NotebookStudioViewState();
}

class _NotebookStudioViewState extends State<NotebookStudioView> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _titleCtrl = TextEditingController();

  List<NotebookDoc> _notebooks = [];
  NotebookDoc? _activeDoc;
  String? _activeCellId;
  List<Map<String, dynamic>> _kernels = [];

  bool _loadingList = true;
  bool _saving = false;
  bool _runningAll = false;
  bool _restartingKernel = false;
  bool _sidebarOpen = true;
  bool _dirty = false;
  bool _commandMode = false;
  bool _voilaMode = false;
  bool _workspaceOpen = false;
  String? _statusMessage;
  JSFunction? _keyDownListener;
  final Map<String, GlobalKey> _cellKeys = {};

  GlobalKey _cellKeyFor(String cellId) =>
      _cellKeys.putIfAbsent(cellId, () => GlobalKey(debugLabel: 'nb-cell-$cellId'));

  void _scrollToCell(String cellId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _cellKeys[cellId]?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _attachKeyboardShortcuts();
    _loadInitial();
  }

  @override
  void dispose() {
    if (_keyDownListener != null) {
      web.window.removeEventListener('keydown', _keyDownListener, true.toJS);
    }
    _searchCtrl.dispose();
    _titleCtrl.dispose();
    super.dispose();
  }

  bool _isDomInputFocused() {
    final el = web.document.activeElement;
    if (el == null) return false;
    final tag = el.tagName.toUpperCase();
    if (tag == 'INPUT' || tag == 'TEXTAREA' || tag == 'SELECT') return true;
    if (el.isA<web.HTMLElement>() && (el as web.HTMLElement).isContentEditable) {
      return true;
    }
    return false;
  }

  void _attachKeyboardShortcuts() {
    _keyDownListener = ((web.Event rawEvent) {
      if (!mounted || _activeDoc == null) return;
      final e = rawEvent as web.KeyboardEvent;

      if (e.key == 'Escape') {
        final active = web.document.activeElement;
        if (active != null && active.isA<web.HTMLElement>()) {
          (active as web.HTMLElement).blur();
        }
        FocusManager.instance.primaryFocus?.unfocus();
        if (!_commandMode) {
          setState(() => _commandMode = true);
        }
        return;
      }

      if (!_commandMode) return;

      // If user clicked back into an editor or text field, exit command mode.
      if (_isDomInputFocused()) {
        setState(() => _commandMode = false);
        return;
      }

      if (e.ctrlKey || e.metaKey || e.altKey) return;

      final key = e.key.toLowerCase();
      if (key == 'b') {
        e.preventDefault();
        e.stopPropagation();
        final idx = _activeCellIndex();
        _addCell('code', afterIndex: idx);
      } else if (key == 'a') {
        e.preventDefault();
        e.stopPropagation();
        final idx = _activeCellIndex();
        _addCell('code', beforeIndex: idx);
      } else if (key == 'd') {
        e.preventDefault();
        e.stopPropagation();
        _deleteActiveCell();
      }
    }).toJS;
    web.window.addEventListener('keydown', _keyDownListener, true.toJS);
  }

  int _activeCellIndex() {
    final doc = _activeDoc;
    if (doc == null || doc.cells.isEmpty) return -1;
    if (_activeCellId == null) return doc.cells.length - 1;
    final idx = doc.cells.indexWhere((c) => c.id == _activeCellId);
    return idx >= 0 ? idx : doc.cells.length - 1;
  }

  void _deleteActiveCell() {
    final doc = _activeDoc;
    if (doc == null || doc.cells.isEmpty) return;
    final idx = _activeCellIndex();
    if (idx < 0 || idx >= doc.cells.length) return;
    setState(() {
      final removed = doc.cells.removeAt(idx);
      _cellKeys.remove(removed.id);
      if (doc.cells.isEmpty) {
        _activeCellId = null;
      } else {
        final nextIdx = idx < doc.cells.length ? idx : doc.cells.length - 1;
        _activeCellId = doc.cells[nextIdx].id;
      }
      _dirty = true;
    });
  }

  Future<void> _loadInitial() async {
    setState(() => _loadingList = true);
    try {
      final results = await Future.wait([
        widget.djangoClient.listNotebooks(),
        widget.analyticsClient.listNotebookKernels(),
      ]);
      final rawList = results[0];
      final docs = rawList
          .map((e) => NotebookDoc.fromJson(e))
          .toList();
      if (!mounted) return;
      setState(() {
        _notebooks = docs;
        _kernels = results[1];
        if (docs.isNotEmpty && _activeDoc == null) {
          _selectNotebook(docs.first);
        }
      });
    } catch (e) {
      if (mounted) {
        _showSnack(
          '${context.t('Erro ao carregar notebooks')}: ${AppMessaging.extractMessage(e)}',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _loadingList = false);
    }
  }

  void _selectNotebook(NotebookDoc doc) {
    _activeDoc = doc;
    _titleCtrl.text = doc.title;
    _activeCellId = doc.cells.isNotEmpty ? doc.cells.first.id : null;
    _dirty = false;
    _statusMessage = null;
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  Future<void> _createNotebook({required String kernel}) async {
    try {
      final defaultTitle = kernel == 'r'
          ? 'Análise R ${_notebooks.length + 1}'
          : 'Análise Python ${_notebooks.length + 1}';
      final created = await widget.djangoClient.createNotebook(
        title: defaultTitle,
        kernel: kernel,
      );
      final doc = NotebookDoc.fromJson(created);
      if (!mounted) return;
      setState(() {
        _notebooks.insert(0, doc);
        _selectNotebook(doc);
      });
      _showSnack(context.t('Notebook criado com sucesso.'));
    } catch (e) {
      _showSnack(
        '${context.t('Erro ao criar notebook')}: ${AppMessaging.extractMessage(e)}',
        isError: true,
      );
    }
  }

  void _triggerImportIpynb() {
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = '.ipynb,application/json';

    input.onChange.listen((_) {
      final files = input.files;
      if (files == null || files.length == 0) return;
      final file = files.item(0);
      if (file == null) return;
      final reader = web.FileReader();
      reader.onLoadEnd.listen((_) async {
        final content = reader.result?.dartify()?.toString() ?? '';
        if (content.isEmpty) return;
        try {
          final parsed = jsonDecode(content);
          if (parsed is! Map<String, dynamic>) {
            throw const FormatException('JSON .ipynb inválido');
          }
          final imported = await widget.djangoClient.importNotebook(
            filename: file.name,
            nbformatJson: parsed,
          );
          final doc = NotebookDoc.fromJson(imported);
          if (!mounted) return;
          setState(() {
            _notebooks.insert(0, doc);
            _selectNotebook(doc);
          });
          _showSnack(context.t('Arquivo .ipynb importado com sucesso.'));
        } catch (e) {
          if (!mounted) return;
          _showSnack(
            '${context.t('Erro ao importar .ipynb')}: ${AppMessaging.extractMessage(e)}',
            isError: true,
          );
        }
      });
      reader.readAsText(file);
    });

    input.click();
  }

  Future<void> _openNotebookFromRepository() async {
    if (!widget.djangoClient.isAuthenticated) return;
    final selected = await RepositoryPickerDialog.openItem(
      context,
      authClient: widget.djangoClient,
      title: context.t('Abrir Notebook do Repositório'),
      allowedTypes: const {RepositoryNodeType.notebook},
    );
    if (selected == null || !mounted) return;
    try {
      final list = await widget.djangoClient.listNotebooks();
      if (!mounted) return;
      final docs = list.map((e) => NotebookDoc.fromJson(e)).toList();
      final match = docs.cast<NotebookDoc?>().firstWhere(
        (d) => '${d?.id}' == selected.resourceId,
        orElse: () => null,
      );
      if (match == null) {
        _showSnack(
          '${context.t('Notebook não encontrado')}: "${selected.name}".',
          isError: true,
        );
        return;
      }
      setState(() {
        _notebooks = docs;
        _selectNotebook(match);
      });
    } catch (e) {
      if (mounted) _showSnack('$e', isError: true);
    }
  }

  Future<void> _saveActiveNotebook({bool silent = false}) async {
    final doc = _activeDoc;
    if (doc == null) return;
    final currentTitle = _titleCtrl.text.trim().isEmpty
        ? doc.title
        : _titleCtrl.text.trim();

    String finalName = currentTitle;
    String finalDesc = doc.description;
    int? targetParentId;
    String folderPath = '/';

    if (!silent) {
      final selection = await RepositoryPickerDialog.saveAs(
        context,
        authClient: widget.djangoClient,
        title: context.t('Salvar Notebook no Repositório'),
        nodeType: RepositoryNodeType.notebook,
        initialName: currentTitle,
      );
      if (selection == null) return;
      finalName = selection.name;
      finalDesc = selection.description;
      targetParentId = selection.parentId;
      folderPath = selection.folderPath;
    }

    doc.title = finalName;
    doc.description = finalDesc;
    _titleCtrl.text = finalName;

    setState(() => _saving = true);
    try {
      final updated = await widget.djangoClient.updateNotebook(
        id: doc.id,
        title: doc.title,
        description: doc.description,
        kernel: doc.kernel,
        nbformatJson: doc.toNbformatJson(),
      );
      final refreshed = NotebookDoc.fromJson(updated);
      if (!silent) {
        await RepositoryPickerDialog.linkOrUpdateNode(
          authClient: widget.djangoClient,
          nodeType: RepositoryNodeType.notebook,
          resourceId: '${refreshed.id}',
          name: refreshed.title,
          parentId: targetParentId,
          description: refreshed.description,
          metadata: {
            'kernel': refreshed.kernel,
            'cells_count': refreshed.cells.length,
          },
        );
      }
      if (!mounted) return;
      setState(() {
        final idx = _notebooks.indexWhere((n) => n.id == doc.id);
        if (idx >= 0) _notebooks[idx] = refreshed;
        _activeDoc = refreshed;
        _dirty = false;
      });
      if (!silent) {
        _showSnack(
          'Notebook "${refreshed.title}" salvo em $folderPath.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      _showSnack(
        '${context.t('Erro ao salvar notebook')}: ${AppMessaging.extractMessage(e)}',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _exportActiveIpynb() {
    final doc = _activeDoc;
    if (doc == null) return;
    final nb = doc.toNbformatJson();
    final pretty = const JsonEncoder.withIndent('  ').convert(nb);
    final blob = web.Blob(
      [pretty.toJS].toJS,
      web.BlobPropertyBag(type: 'application/x-ipynb+json'),
    );
    final url = web.URL.createObjectURL(blob);
    final safeName = doc.title
        .replaceAll(RegExp(r'[^\w\s-]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = '${safeName.isEmpty ? 'notebook' : safeName}.ipynb';
    anchor.click();
    web.URL.revokeObjectURL(url);
  }

  Future<void> _duplicateNotebook(NotebookDoc doc) async {
    try {
      final created = await widget.djangoClient.duplicateNotebook(doc.id);
      final copy = NotebookDoc.fromJson(created);
      if (!mounted) return;
      setState(() {
        _notebooks.insert(0, copy);
        _selectNotebook(copy);
      });
      _showSnack('Notebook duplicado como "${copy.title}".');
    } catch (e) {
      if (mounted) _showSnack('Erro ao duplicar notebook: ${AppMessaging.extractMessage(e)}', isError: true);
    }
  }

  Future<void> _deleteNotebook(NotebookDoc doc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t('Excluir Notebook')),
        content: Text('${context.t('Deseja excluir o notebook')} "${doc.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.t('Cancelar')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.t('Excluir')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.djangoClient.deleteNotebook(doc.id);
      if (!mounted) return;
      setState(() {
        _notebooks.removeWhere((n) => n.id == doc.id);
        if (_activeDoc?.id == doc.id) {
          if (_notebooks.isNotEmpty) {
            _selectNotebook(_notebooks.first);
          } else {
            _activeDoc = null;
            _activeCellId = null;
          }
        }
      });
    } catch (e) {
      _showSnack('$e', isError: true);
    }
  }

  Future<void> _runCell(NotebookCell cell) async {
    final doc = _activeDoc;
    if (doc == null || cell.cellType != 'code') return;

    setState(() {
      cell.isRunning = true;
      _activeCellId = cell.id;
    });
    try {
      final res = await widget.analyticsClient.executeNotebookCell(
        notebookId: '${doc.id}',
        kernel: doc.kernel,
        code: cell.source,
      );
      final rawOutputs = (res['outputs'] as List?) ?? const [];
      final parsedOutputs = rawOutputs
          .whereType<Map>()
          .map((o) => NotebookCellOutput.fromJson(Map<String, dynamic>.from(o)))
          .toList();
      if (!mounted) return;
      setState(() {
        cell.executionCount = (res['execution_count'] as num?)?.toInt();
        cell.outputs = parsedOutputs;
        cell.durationMs = (res['duration_ms'] as num?)?.toDouble();
        _dirty = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        cell.outputs = [
          NotebookCellOutput(
            outputType: 'error',
            ename: 'ExecutionError',
            evalue: '$e',
            traceback: ['$e'],
          ),
        ];
      });
    } finally {
      if (mounted) setState(() => cell.isRunning = false);
    }
  }

  Future<void> _runAllCells() async {
    final doc = _activeDoc;
    if (doc == null || _runningAll) return;
    setState(() => _runningAll = true);
    try {
      for (final cell in doc.cells) {
        if (cell.cellType == 'code') {
          await _runCell(cell);
        }
      }
    } finally {
      if (mounted) setState(() => _runningAll = false);
    }
  }

  Future<void> _restartKernel() async {
    final doc = _activeDoc;
    if (doc == null) return;
    setState(() => _restartingKernel = true);
    try {
      await widget.analyticsClient.restartNotebookKernel(
        notebookId: '${doc.id}',
        kernel: doc.kernel,
      );
      if (!mounted) return;
      setState(() {
        for (final c in doc.cells) {
          c.executionCount = null;
        }
        _statusMessage = context.t('Kernel reiniciado.');
      });
      _showSnack(context.t('Kernel reiniciado.'));
    } catch (e) {
      _showSnack('$e', isError: true);
    } finally {
      if (mounted) setState(() => _restartingKernel = false);
    }
  }

  void _addCell(String cellType, {int? afterIndex, int? beforeIndex}) {
    final doc = _activeDoc;
    if (doc == null) return;
    final newCell = NotebookCell(
      id: 'cell-${DateTime.now().microsecondsSinceEpoch}',
      cellType: cellType,
      source: '',
    );
    setState(() {
      if (beforeIndex != null && beforeIndex >= 0 && beforeIndex <= doc.cells.length) {
        doc.cells.insert(beforeIndex, newCell);
      } else if (afterIndex != null && afterIndex >= 0 && afterIndex < doc.cells.length) {
        doc.cells.insert(afterIndex + 1, newCell);
      } else {
        doc.cells.add(newCell);
      }
      _activeCellId = newCell.id;
      _dirty = true;
    });
    _scrollToCell(newCell.id);
  }

  void _moveCell(int index, int delta) {
    final doc = _activeDoc;
    if (doc == null) return;
    final target = index + delta;
    if (target < 0 || target >= doc.cells.length) return;
    setState(() {
      final item = doc.cells.removeAt(index);
      doc.cells.insert(target, item);
      _dirty = true;
    });
  }

  Future<String> _handleCodeComplete(String code, int cursorPos) async {
    final doc = _activeDoc;
    if (doc == null) return '{"from":$cursorPos,"items":[]}';
    try {
      final res = await widget.analyticsClient.completeNotebookCode(
        notebookId: '${doc.id}',
        kernel: doc.kernel,
        code: code,
        cursorPos: cursorPos,
      );
      return jsonEncode(res);
    } catch (_) {
      return '{"from":$cursorPos,"items":[]}';
    }
  }

  Future<String?> _handleWidgetEvent(
    String widgetId,
    Map<String, dynamic> payload,
  ) async {
    final doc = _activeDoc;
    if (doc == null) return null;
    final res = await widget.analyticsClient.triggerNotebookWidgetEvent(
      notebookId: '${doc.id}',
      widgetId: widgetId,
      eventType: payload['event_type']?.toString() ?? 'change',
      value: payload['value'],
      values: payload['values'] is Map
          ? Map<String, dynamic>.from(payload['values'] as Map)
          : null,
    );
    return res['html']?.toString();
  }

  void _openSchedulesDialog() {
    final doc = _activeDoc;
    if (doc == null) return;
    showDialog<void>(
      context: context,
      builder: (_) => NotebookSchedulesDialog(
        doc: doc,
        fastApiClient: widget.analyticsClient,
      ),
    );
  }

  void _openPublishDashboardDialog() {
    final doc = _activeDoc;
    if (doc == null) return;
    showDialog<int?>(
      context: context,
      builder: (_) => PublishNotebookDashboardDialog(
        doc: doc,
        djangoClient: widget.djangoClient,
        onEnsureExecuted: _runAllCells,
      ),
    );
  }

  void _clearAllOutputs() {
    final doc = _activeDoc;
    if (doc == null) return;
    setState(() {
      for (final c in doc.cells) {
        c.outputs = [];
        c.executionCount = null;
        c.durationMs = null;
      }
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final query = _searchCtrl.text.trim().toLowerCase();
    final filteredNotebooks = query.isEmpty
        ? _notebooks
        : _notebooks
            .where((n) => n.title.toLowerCase().contains(query))
            .toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Row(
        children: [
          // Collapsible JupyterLab-style left file explorer
          if (_sidebarOpen)
            Container(
              width: 280,
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(
                  right: BorderSide(
                    color: cs.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 10, 10),
                    child: Row(
                      children: [
                        Icon(Icons.science_outlined, size: 20, color: cs.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            context.t('Notebooks'),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: context.t('Abrir do Repositório'),
                          icon: const Icon(Icons.folder_open_rounded, size: 19),
                          visualDensity: VisualDensity.compact,
                          onPressed: _openNotebookFromRepository,
                        ),
                        IconButton(
                          tooltip: context.t('Importar .ipynb'),
                          icon: const Icon(Icons.upload_file_outlined, size: 19),
                          visualDensity: VisualDensity.compact,
                          onPressed: _triggerImportIpynb,
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: () => _createNotebook(kernel: 'python'),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Python'),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: () => _createNotebook(kernel: 'r'),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('R'),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search, size: 18),
                        hintText: context.t('Buscar notebooks...'),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _loadingList
                        ? const ListSkeleton(
                            itemCount: 6,
                            leadingCircle: false,
                            dense: true,
                          )
                        : filteredNotebooks.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Text(
                                    context.t('Nenhum notebook encontrado. Crie ou importe um .ipynb.'),
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                itemCount: filteredNotebooks.length,
                                itemBuilder: (_, i) {
                                  final nb = filteredNotebooks[i];
                                  final selected = _activeDoc?.id == nb.id;
                                  return ListTile(
                                    dense: true,
                                    selected: selected,
                                    shape: RoundedRectangleBorder(
                                      borderRadius:
                                          BorderRadius.circular(AppTokens.radiusSm),
                                    ),
                                    leading: CircleAvatar(
                                      radius: 13,
                                      backgroundColor: nb.kernel == 'r'
                                          ? cs.tertiaryContainer
                                          : cs.primaryContainer,
                                      child: Text(
                                        nb.kernel == 'r' ? 'R' : 'Py',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: nb.kernel == 'r'
                                              ? cs.onTertiaryContainer
                                              : cs.onPrimaryContainer,
                                        ),
                                      ),
                                    ),
                                    title: Text(
                                      nb.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${nb.cells.length} ${context.t('células')}',
                                      style: theme.textTheme.labelSmall,
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: context.t('Duplicar'),
                                          icon: Icon(
                                            Icons.copy_rounded,
                                            size: 15,
                                            color: cs.onSurfaceVariant,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 28,
                                            minHeight: 28,
                                          ),
                                          onPressed: () =>
                                              _duplicateNotebook(nb),
                                        ),
                                        IconButton(
                                          tooltip: context.t('Excluir'),
                                          icon: Icon(
                                            Icons.delete_outline,
                                            size: 16,
                                            color: cs.onSurfaceVariant,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 28,
                                            minHeight: 28,
                                          ),
                                          onPressed: () => _deleteNotebook(nb),
                                        ),
                                      ],
                                    ),
                                    onTap: () =>
                                        setState(() => _selectNotebook(nb)),
                                  );
                                },
                              ),
                  ),
                ],
              ),
            ),

          // Main JupyterLab workspace
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildToolbar(context),
                Expanded(
                  child: _activeDoc == null
                      ? _buildEmptyState(context)
                      : _voilaMode
                          ? NotebookVoilaView(
                              doc: _activeDoc!,
                              runningAll: _runningAll,
                              onRunAll: _runAllCells,
                              onPublishDashboard: _openPublishDashboardDialog,
                              onExitVoila: () =>
                                  setState(() => _voilaMode = false),
                              onWidgetEvent: _handleWidgetEvent,
                            )
                          : _buildNotebookCanvas(context, _activeDoc!),
                ),
              ],
            ),
          ),
          if (_workspaceOpen && _activeDoc != null)
            NotebookWorkspacePanel(
              notebookId: _activeDoc!.id,
              kernel: _activeDoc!.kernel,
              djangoClient: widget.djangoClient,
              onClose: () => setState(() => _workspaceOpen = false),
              onInsertCode: (snippet) {
                final doc = _activeDoc;
                if (doc == null) return;
                final newCell = NotebookCell(
                  id: 'cell-${DateTime.now().microsecondsSinceEpoch}',
                  cellType: 'code',
                  source: snippet,
                );
                setState(() {
                  doc.cells.add(newCell);
                  _activeCellId = newCell.id;
                  _dirty = true;
                });
              },
            ),
        ],
      ),
    );
  }

  Widget _buildToolbar(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final doc = _activeDoc;

    final rKernel = _kernels.cast<Map<String, dynamic>?>().firstWhere(
          (k) => k?['id'] == 'r',
          orElse: () => null,
        );
    final rAvailable = rKernel?['available'] == true;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
        ),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            tooltip: context.t('Alternar painel lateral'),
            icon: Icon(
              _sidebarOpen
                  ? Icons.menu_open_rounded
                  : Icons.menu_rounded,
            ),
            onPressed: () => setState(() => _sidebarOpen = !_sidebarOpen),
          ),
          if (doc != null) ...[
            SizedBox(
              width: 220,
              child: TextField(
                controller: _titleCtrl,
                onChanged: (_) => setState(() => _dirty = true),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  suffixText: '.ipynb',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                ),
              ),
            ),
            SegmentedButton<String>(
              segments: [
                const ButtonSegment(
                  value: 'python',
                  label: Text('Python 3'),
                  icon: Icon(Icons.code, size: 15),
                ),
                ButtonSegment(
                  value: 'r',
                  label: Text(rAvailable ? 'R' : 'R (offline)'),
                  icon: const Icon(Icons.analytics_outlined, size: 15),
                ),
              ],
              selected: {doc.kernel},
              onSelectionChanged: (sel) {
                setState(() {
                  doc.kernel = sel.first;
                  _dirty = true;
                });
              },
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
              ),
            ),
            FilledButton.icon(
              onPressed: _runningAll ? null : _runAllCells,
              icon: _runningAll
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.fast_forward_rounded, size: 18),
              label: Text(context.t('Executar Tudo')),
            ),
            OutlinedButton.icon(
              onPressed: _restartingKernel ? null : _restartKernel,
              icon: const Icon(Icons.restart_alt_rounded, size: 17),
              label: Text(context.t('Reiniciar Kernel')),
            ),
            IconButton(
              tooltip: context.t('Limpar todas as saídas'),
              icon: const Icon(Icons.layers_clear_outlined, size: 19),
              onPressed: _clearAllOutputs,
            ),
            OutlinedButton.icon(
              onPressed: () => _addCell('code'),
              icon: const Icon(Icons.add, size: 16),
              label: Text(context.t('Código')),
            ),
            OutlinedButton.icon(
              onPressed: () => _addCell('markdown'),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Markdown'),
            ),
            FilledButton.tonalIcon(
              onPressed: _saving ? null : () => _saveActiveNotebook(),
              icon: _saving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      _dirty ? Icons.save_outlined : Icons.check_circle_outline,
                      size: 17,
                    ),
              label: Text(
                _dirty ? context.t('Salvar') : context.t('Salvo'),
              ),
            ),
            IconButton(
              tooltip: context.t('Exportar .ipynb'),
              icon: const Icon(Icons.download_outlined, size: 19),
              onPressed: _exportActiveIpynb,
            ),
            OutlinedButton.icon(
              onPressed: () => setState(() => _voilaMode = !_voilaMode),
              icon: Icon(
                _voilaMode
                    ? Icons.code_rounded
                    : Icons.dashboard_customize_outlined,
                size: 17,
              ),
              label: Text(
                _voilaMode
                    ? context.t('Voltar ao Editor')
                    : context.t('Modo Voilà'),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => setState(() => _workspaceOpen = !_workspaceOpen),
              icon: Icon(
                _workspaceOpen
                    ? Icons.folder_open_rounded
                    : Icons.folder_shared_outlined,
                size: 17,
              ),
              label: Text(context.t('Arquivos')),
            ),
            OutlinedButton.icon(
              onPressed: _openSchedulesDialog,
              icon: const Icon(Icons.schedule_rounded, size: 17),
              label: Text(context.t('Agendar')),
            ),
            FilledButton.tonalIcon(
              onPressed: _openPublishDashboardDialog,
              icon: const Icon(Icons.publish_rounded, size: 17),
              label: Text(context.t('Publicar Dashboard')),
            ),
          ] else ...[
            Text(
              context.t('Notebooks'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (_commandMode)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Esc: A acima · B abaixo · D excluir',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.onPrimaryContainer,
                ),
              ),
            ),
          if (_statusMessage != null)
            Text(
              _statusMessage!,
              style: theme.textTheme.labelSmall?.copyWith(color: cs.primary),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.science_outlined, size: 48, color: cs.primary),
                const SizedBox(height: 12),
                Text(
                  context.t('Notebook Studio (Python & R)'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  context.t('Crie notebooks interativos ou importe arquivos .ipynb existentes com suporte a gráficos, DataFrames e widgets.'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _createNotebook(kernel: 'python'),
                      icon: const Icon(Icons.code),
                      label: Text(context.t('Novo Notebook Python')),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _createNotebook(kernel: 'r'),
                      icon: const Icon(Icons.analytics_outlined),
                      label: Text(context.t('Novo Notebook R')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _triggerImportIpynb,
                      icon: const Icon(Icons.upload_file_outlined),
                      label: Text(context.t('Importar .ipynb')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNotebookCanvas(BuildContext context, NotebookDoc doc) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < doc.cells.length; i++)
              NotebookCellWidget(
                key: _cellKeyFor(doc.cells[i].id),
                cell: doc.cells[i],
                kernel: doc.kernel,
                isActive: _activeCellId == doc.cells[i].id,
                canMoveUp: i > 0,
                canMoveDown: i < doc.cells.length - 1,
                onSelect: () =>
                    setState(() => _activeCellId = doc.cells[i].id),
                onChanged: (val) {
                  doc.cells[i].source = val;
                  if (!_dirty || _commandMode) {
                    setState(() {
                      _dirty = true;
                      _commandMode = false;
                    });
                  }
                },
                onRun: () => _runCell(doc.cells[i]),
                onMoveUp: () => _moveCell(i, -1),
                onMoveDown: () => _moveCell(i, 1),
                onToggleType: () {
                  setState(() {
                    doc.cells[i].cellType =
                        doc.cells[i].cellType == 'code'
                            ? 'markdown'
                            : 'code';
                    _dirty = true;
                  });
                },
                onInsertBelow: (type) => _addCell(type, afterIndex: i),
                onClearOutput: () {
                  setState(() {
                    doc.cells[i].outputs = [];
                    doc.cells[i].executionCount = null;
                    doc.cells[i].durationMs = null;
                    _dirty = true;
                  });
                },
                onDelete: () {
                  setState(() {
                    doc.cells.removeAt(i);
                    if (_activeCellId == null ||
                        !doc.cells.any((c) => c.id == _activeCellId)) {
                      _activeCellId = doc.cells.isEmpty
                          ? null
                          : doc.cells[i < doc.cells.length ? i : doc.cells.length - 1].id;
                    }
                    _dirty = true;
                  });
                },
                onWidgetEvent: _handleWidgetEvent,
                onComplete: _handleCodeComplete,
                onWidgetTitleChanged: (t) {
                  doc.cells[i].widgetTitle = t;
                  if (!_dirty) setState(() => _dirty = true);
                },
              ),
            const SizedBox(height: 8),
            Center(
              child: Wrap(
                spacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _addCell('code'),
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(context.t('Adicionar célula de código')),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _addCell('markdown'),
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(context.t('Adicionar célula Markdown')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
