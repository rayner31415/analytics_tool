import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../../core/widgets/skeleton_loader.dart';
import 'package:web/web.dart' as web;

import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/messaging/app_messaging.dart';

/// Modular per-user, per-notebook workspace file manager panel.
///
/// Lets users upload local CSV/Excel/JSON/Parquet/TXT/RData files isolated to
/// their `(user, notebook)` workspace and insert ready-to-run `load_csv(...)`
/// snippets into the active cell.
class NotebookWorkspacePanel extends StatefulWidget {
  const NotebookWorkspacePanel({
    super.key,
    required this.notebookId,
    required this.kernel,
    required this.djangoClient,
    required this.onInsertCode,
    required this.onClose,
  });

  final int notebookId;
  final String kernel; // python | r
  final CoreDjangoClient djangoClient;
  final ValueChanged<String> onInsertCode;
  final VoidCallback onClose;

  @override
  State<NotebookWorkspacePanel> createState() => _NotebookWorkspacePanelState();
}

class _NotebookWorkspacePanelState extends State<NotebookWorkspacePanel> {
  List<Map<String, dynamic>> _files = const [];
  bool _loading = true;
  bool _uploading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadFiles();
  }

  @override
  void didUpdateWidget(covariant NotebookWorkspacePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.notebookId != widget.notebookId) {
      _loadFiles();
    }
  }

  Future<void> _loadFiles() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.djangoClient.listNotebookFiles(widget.notebookId);
      if (mounted) setState(() => _files = list);
    } catch (e) {
      if (mounted) setState(() => _error = AppMessaging.extractMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _pickAndUpload() {
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = '.csv,.tsv,.txt,.json,.xlsx,.xls,.parquet,.feather,.rds,.rdata';

    input.onChange.listen((_) {
      final files = input.files;
      if (files == null || files.length == 0) return;
      final file = files.item(0);
      if (file == null) return;

      final reader = web.FileReader();
      reader.onLoadEnd.listen((_) async {
        final buf = reader.result;
        if (buf == null) return;
        final bytes = (buf as JSArrayBuffer).toDart.asUint8List();
        await _uploadBytes(file.name, bytes);
      });
      reader.readAsArrayBuffer(file);
    });

    input.click();
  }

  Future<void> _uploadBytes(String filename, Uint8List bytes) async {
    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      await widget.djangoClient.uploadNotebookFile(
        notebookId: widget.notebookId,
        filename: filename,
        bytes: bytes,
      );
      await _loadFiles();
    } catch (e) {
      if (mounted) setState(() => _error = 'Erro no upload: ${AppMessaging.extractMessage(e)}');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _deleteFile(int fileId) async {
    try {
      await widget.djangoClient.deleteNotebookFile(
        notebookId: widget.notebookId,
        fileId: fileId,
      );
      await _loadFiles();
    } catch (e) {
      if (mounted) setState(() => _error = 'Erro ao excluir: ${AppMessaging.extractMessage(e)}');
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _snippetFor(String filename) {
    final lower = filename.toLowerCase();
    if (widget.kernel == 'r') {
      if (lower.endsWith('.csv') || lower.endsWith('.tsv')) {
        return "df <- load_csv('$filename')\ndf";
      }
      if (lower.endsWith('.rds')) {
        return "obj <- readRDS(workspace_path('$filename'))";
      }
      return "caminho <- workspace_path('$filename')";
    }
    if (lower.endsWith('.csv') || lower.endsWith('.tsv')) {
      return "df = load_csv('$filename')\ndf";
    }
    if (lower.endsWith('.xlsx') || lower.endsWith('.xls')) {
      return "df = load_excel('$filename')\ndf";
    }
    if (lower.endsWith('.parquet')) {
      return "df = pd.read_parquet(workspace_path('$filename'))\ndf";
    }
    if (lower.endsWith('.json')) {
      return "df = pd.read_json(workspace_path('$filename'))\ndf";
    }
    return "caminho = workspace_path('$filename')";
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      width: 280,
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(
          left: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
            child: Row(
              children: [
                Icon(Icons.folder_shared_outlined, size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.t('Arquivos do Workspace'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FilledButton.tonalIcon(
              onPressed: _uploading ? null : _pickAndUpload,
              icon: _uploading
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.upload_file_rounded, size: 17),
              label: Text(context.t('Carregar arquivo local')),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Text(
              widget.kernel == 'r'
                  ? 'Use list_files() ou load_csv("arquivo.csv")'
                  : 'Use list_files() ou load_csv("arquivo.csv")',
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(
                _error!,
                style: theme.textTheme.labelSmall?.copyWith(color: cs.error),
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const ListSkeleton(
                    itemCount: 5,
                    leadingCircle: false,
                    dense: true,
                  )
                : _files.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            context.t('Nenhum arquivo enviado para este notebook.'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(8),
                        itemCount: _files.length,
                        itemBuilder: (_, i) {
                          final f = _files[i];
                          final id = (f['id'] as num?)?.toInt() ?? 0;
                          final name = '${f['filename'] ?? ''}';
                          final size = (f['size_bytes'] as num?)?.toInt() ?? 0;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(
                                AppTokens.radiusSm,
                              ),
                              border: Border.all(
                                color: cs.outlineVariant.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.insert_drive_file_outlined,
                                  size: 16,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        _formatSize(size),
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                          fontSize: 10,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: context.t('Inserir código de leitura'),
                                  icon: const Icon(Icons.add_box_outlined, size: 16),
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 26,
                                    minHeight: 26,
                                  ),
                                  onPressed: () => widget.onInsertCode(
                                    _snippetFor(name),
                                  ),
                                ),
                                IconButton(
                                  tooltip: context.t('Excluir'),
                                  icon: Icon(
                                    Icons.delete_outline,
                                    size: 16,
                                    color: cs.error,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 26,
                                    minHeight: 26,
                                  ),
                                  onPressed: () => _deleteFile(id),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

