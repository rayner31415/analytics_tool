import 'dart:async';

import 'package:flutter/material.dart';

typedef FilterOptionsLoader = Future<({List<String> options, bool hasMore})>
    Function({
  required String column,
  required String search,
  required int offset,
  required int limit,
});

/// Searchable dropdown with fixed max height (`300px`), server-side search
/// (debounced), and infinite scroll pagination.
class ServerPaginatedFilterDropdown extends StatefulWidget {
  const ServerPaginatedFilterDropdown({
    super.key,
    required this.column,
    required this.selectedValue,
    required this.onChanged,
    this.fallbackOptions = const [],
    this.loader,
    this.menuHeight = 300,
    this.pageSize = 50,
  });

  final String column;
  final String? selectedValue;
  final ValueChanged<String?> onChanged;
  final List<String> fallbackOptions;
  final FilterOptionsLoader? loader;
  final double menuHeight;
  final int pageSize;

  @override
  State<ServerPaginatedFilterDropdown> createState() =>
      _ServerPaginatedFilterDropdownState();
}

class _ServerPaginatedFilterDropdownState
    extends State<ServerPaginatedFilterDropdown> {
  Future<void> _openPicker() async {
    final result = await showDialog<String?>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.25),
      builder: (ctx) => _FilterOptionsDialog(
        column: widget.column,
        initialValue: widget.selectedValue ?? '',
        fallbackOptions: widget.fallbackOptions,
        loader: widget.loader,
        menuHeight: widget.menuHeight,
        pageSize: widget.pageSize,
      ),
    );
    if (result != null) {
      widget.onChanged(result.isEmpty ? null : result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final hasValue =
        widget.selectedValue != null && widget.selectedValue!.isNotEmpty;

    return InkWell(
      onTap: _openPicker,
      borderRadius: BorderRadius.circular(6),
      child: InputDecorator(
        isEmpty: false,
        decoration: InputDecoration(
          isDense: true,
          labelText: widget.column,
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasValue)
                IconButton(
                  tooltip: 'Limpar filtro',
                  icon: const Icon(Icons.close_rounded, size: 16),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => widget.onChanged(null),
                ),
              const Icon(Icons.arrow_drop_down_rounded, size: 22),
            ],
          ),
        ),
        child: Text(
          hasValue ? widget.selectedValue! : 'Todos',
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: hasValue ? cs.onSurface : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _FilterOptionsDialog extends StatefulWidget {
  const _FilterOptionsDialog({
    required this.column,
    required this.initialValue,
    required this.fallbackOptions,
    required this.loader,
    required this.menuHeight,
    required this.pageSize,
  });

  final String column;
  final String initialValue;
  final List<String> fallbackOptions;
  final FilterOptionsLoader? loader;
  final double menuHeight;
  final int pageSize;

  @override
  State<_FilterOptionsDialog> createState() => _FilterOptionsDialogState();
}

class _FilterOptionsDialogState extends State<_FilterOptionsDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  Timer? _debounce;

  List<String> _items = const [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _offset = 0;
  int _requestSeq = 0;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _fetchPage(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_hasMore || _loading || _loadingMore) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 60) {
      _fetchPage(reset: false);
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      if (mounted) _fetchPage(reset: true);
    });
  }

  Future<void> _fetchPage({required bool reset}) async {
    final query = _searchCtrl.text.trim();
    if (widget.loader == null) {
      final filtered = query.isEmpty
          ? widget.fallbackOptions
          : widget.fallbackOptions
              .where((o) => o.toLowerCase().contains(query.toLowerCase()))
              .toList();
      setState(() {
        _items = filtered;
        _hasMore = false;
        _loading = false;
        _loadingMore = false;
      });
      return;
    }

    final seq = ++_requestSeq;
    final nextOffset = reset ? 0 : _offset;
    setState(() {
      if (reset) {
        _loading = true;
      } else {
        _loadingMore = true;
      }
    });

    try {
      final page = await widget.loader!(
        column: widget.column,
        search: query,
        offset: nextOffset,
        limit: widget.pageSize,
      );
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        if (reset) {
          _items = page.options;
        } else {
          final existing = _items.toSet();
          _items = [
            ..._items,
            ...page.options.where((o) => !existing.contains(o)),
          ];
        }
        _offset = nextOffset + page.options.length;
        _hasMore = page.hasMore;
      });
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      if (reset) {
        setState(() {
          _items = widget.fallbackOptions;
          _hasMore = false;
        });
      }
    } finally {
      if (mounted && seq == _requestSeq) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final hasAllRow = _searchCtrl.text.trim().isEmpty;
    final totalCount = (hasAllRow ? 1 : 0) + _items.length + (_loadingMore ? 1 : 0);

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      title: Row(
        children: [
          Expanded(
            child: Text(
              widget.column,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.of(context).pop(null),
          ),
        ],
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _searchCtrl,
              autofocus: true,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                hintText: 'Buscar no servidor...',
                border: const OutlineInputBorder(),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 16),
                        onPressed: () {
                          _searchCtrl.clear();
                          _fetchPage(reset: true);
                        },
                      )
                    : null,
              ),
              onChanged: (v) {
                setState(() {});
                _onSearchChanged(v);
              },
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: widget.menuHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.6),
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _items.isEmpty && !hasAllRow
                        ? Center(
                            child: Text(
                              'Nenhum resultado encontrado.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scrollCtrl,
                            itemCount: totalCount,
                            itemBuilder: (ctx, index) {
                              if (hasAllRow && index == 0) {
                                final isSel = widget.initialValue.isEmpty;
                                return ListTile(
                                  dense: true,
                                  selected: isSel,
                                  leading: Icon(
                                    isSel
                                        ? Icons.check_circle_rounded
                                        : Icons.circle_outlined,
                                    size: 16,
                                  ),
                                  title: const Text('Todos'),
                                  onTap: () => Navigator.of(context).pop(''),
                                );
                              }
                              final itemIdx = index - (hasAllRow ? 1 : 0);
                              if (itemIdx >= _items.length) {
                                return const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Center(
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  ),
                                );
                              }
                              final value = _items[itemIdx];
                              final isSel = widget.initialValue == value;
                              return ListTile(
                                dense: true,
                                selected: isSel,
                                leading: Icon(
                                  isSel
                                      ? Icons.check_circle_rounded
                                      : Icons.circle_outlined,
                                  size: 16,
                                ),
                                title: Text(
                                  value,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => Navigator.of(context).pop(value),
                              );
                            },
                          ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

