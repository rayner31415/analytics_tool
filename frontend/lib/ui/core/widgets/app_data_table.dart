import 'package:flutter/material.dart';
import 'package:material_table_view/material_table_view.dart';

import '../theme/app_tokens.dart';

import '../l10n/app_localizations.dart';
/// Column definition for [AppDataTable].
class AppTableColumn<T> {
  const AppTableColumn({
    required this.label,
    required this.width,
    required this.cellBuilder,
  });

  final String label;
  final double width;
  final Widget Function(BuildContext context, T item) cellBuilder;
}

/// Reusable table widget powered by `material_table_view` with built-in
/// backend/local search bar, pagination controls, and row selection.
class AppDataTable<T> extends StatefulWidget {
  const AppDataTable({
    super.key,
    required this.items,
    required this.columns,
    required this.totalCount,
    required this.currentPage,
    required this.hasNext,
    required this.hasPrevious,
    required this.onPageChanged,
    this.onSearch,
    this.onRowTap,
    this.searchHint = 'Buscar...',
    this.emptyText = 'Nenhum registro encontrado.',
    this.initialSearch = '',
  });

  final List<T> items;
  final List<AppTableColumn<T>> columns;
  final int totalCount;
  final int currentPage;
  final bool hasNext;
  final bool hasPrevious;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<String>? onSearch;
  final ValueChanged<T>? onRowTap;
  final String searchHint;
  final String emptyText;
  final String initialSearch;

  @override
  State<AppDataTable<T>> createState() => _AppDataTableState<T>();
}

class _AppDataTableState<T> extends State<AppDataTable<T>> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.initialSearch);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.onSearch != null)
            Padding(
              padding: const EdgeInsets.all(AppTokens.space12),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: widget.searchHint,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          tooltip: AppLocalizations.tr('Limpar busca'),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {});
                            widget.onSearch?.call('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        )
                      : null,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (value) => widget.onSearch?.call(value),
              ),
            ),
          Expanded(
            child: widget.items.isEmpty
                ? Center(child: Text(widget.emptyText))
                : TableView.builder(
                    columns: [
                      for (final col in widget.columns)
                        TableColumn(width: col.width),
                    ],
                    rowCount: widget.items.length,
                    rowHeight: 48,
                    headerBuilder: (context, contentBuilder) => Material(
                      color: theme.colorScheme.surfaceContainerHighest,
                      child: contentBuilder(
                        context,
                        (context, columnIndex) => Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppTokens.space12,
                            ),
                            child: Text(
                              widget.columns[columnIndex].label,
                              style: theme.textTheme.titleSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ),
                    rowBuilder: (context, rowIndex, contentBuilder) {
                      final item = widget.items[rowIndex];
                      return InkWell(
                        onTap: widget.onRowTap != null
                            ? () => widget.onRowTap!(item)
                            : null,
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: theme.colorScheme.outlineVariant,
                                width: 0.5,
                              ),
                            ),
                          ),
                          child: contentBuilder(
                            context,
                            (context, columnIndex) => Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppTokens.space12,
                                ),
                                child: widget.columns[columnIndex].cellBuilder(
                                  context,
                                  item,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.space16,
              vertical: AppTokens.space8,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Página ${widget.currentPage} • ${widget.totalCount} registros',
                  style: theme.textTheme.bodySmall,
                ),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: widget.hasPrevious
                          ? () => widget.onPageChanged(widget.currentPage - 1)
                          : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                      label: Text(AppLocalizations.tr('Anterior')),
                    ),
                    const SizedBox(width: AppTokens.space8),
                    TextButton.icon(
                      onPressed: widget.hasNext
                          ? () => widget.onPageChanged(widget.currentPage + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                      label: Text(AppLocalizations.tr('Próxima')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

