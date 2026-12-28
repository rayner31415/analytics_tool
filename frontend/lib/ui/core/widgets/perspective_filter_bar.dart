import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'skeleton_loader.dart';
import '../theme/app_tokens.dart';

/// Callback that fetches unique string values for a column from Perspective
/// to populate searchable multi-select filters (`in` / `not in`).
typedef DistinctValuesLoader = Future<List<String>> Function(String column);

/// Represents a single Perspective-compatible filter rule.
/// Supports `range` (expanded into `>=` + `<=`), multi-select `in`/`not in`,
/// numeric/date comparisons, string matching, boolean equality, and null checks.
class PerspectiveFilterRule {
  const PerspectiveFilterRule({
    required this.column,
    required this.operator,
    required this.value,
    this.valueEnd = '',
    this.dataType = 'string',
  });

  final String column;
  final String operator;
  final String value;
  final String valueEnd;
  final String dataType; // integer | float | string | boolean | date | datetime

  bool get needsValue => operator != 'is null' && operator != 'is not null';
  bool get isRange => operator == 'range';
  bool get isMultiSelect => operator == 'in' || operator == 'not in';
  bool get isNumeric => dataType == 'integer' || dataType == 'float';
  bool get isDate => dataType == 'date' || dataType == 'datetime';
  bool get isBool => dataType == 'boolean';

  Object? _coerceScalar(String raw) {
    final trimmed = raw.trim();
    if (isNumeric) {
      final asNum = num.tryParse(trimmed.replaceAll(',', '.'));
      if (asNum != null) return asNum;
    }
    if (isBool) {
      if (trimmed.toLowerCase() == 'true') return true;
      if (trimmed.toLowerCase() == 'false') return false;
    }
    return trimmed;
  }

  /// Expands this rule into 1 or 2 Perspective filter tuples `[col, op, val]`.
  List<List<Object?>> toPerspectiveFilters() {
    if (!needsValue) {
      return [
        [column, operator, null],
      ];
    }
    if (isRange) {
      final out = <List<Object?>>[];
      if (value.trim().isNotEmpty) {
        out.add([column, '>=', _coerceScalar(value)]);
      }
      if (valueEnd.trim().isNotEmpty) {
        out.add([column, '<=', _coerceScalar(valueEnd)]);
      }
      return out;
    }
    if (isMultiSelect) {
      final parts = value
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .map((e) => _coerceScalar(e))
          .toList();
      return [
        [column, operator, parts],
      ];
    }
    return [
      [column, operator, _coerceScalar(value)],
    ];
  }

  String get displayLabel {
    if (!needsValue) return '$column $operator';
    if (isRange) {
      if (value.isNotEmpty && valueEnd.isNotEmpty) {
        return '$column: $value → $valueEnd';
      }
      if (value.isNotEmpty) return '$column >= $value';
      return '$column <= $valueEnd';
    }
    if (isMultiSelect) {
      final count = value.split(',').where((e) => e.trim().isNotEmpty).length;
      return '$column $operator ($count)';
    }
    return '$column $operator "$value"';
  }

  static List<PerspectiveFilterRule> extractFromConfig(
    Map<String, Object?>? cfg, {
    Map<String, String> schema = const {},
  }) {
    final raw = cfg?['filter'];
    if (raw is! List) return const [];
    final rules = <PerspectiveFilterRule>[];
    for (final entry in raw) {
      if (entry is List && entry.length >= 2) {
        final col = entry[0]?.toString() ?? '';
        final op = entry[1]?.toString() ?? '==';
        final valRaw = entry.length >= 3 ? entry[2] : '';
        final val = valRaw is List
            ? valRaw.map((e) => e.toString()).join(', ')
            : (valRaw?.toString() ?? '');
        if (col.isNotEmpty) {
          rules.add(
            PerspectiveFilterRule(
              column: col,
              operator: op,
              value: val,
              dataType: schema[col] ?? 'string',
            ),
          );
        }
      }
    }
    return rules;
  }
}

/// Built-in datatype-aware search and dynamic filter bar embedded directly in
/// `PerspectiveViewerWidget`.
class PerspectiveFilterBar extends StatefulWidget {
  const PerspectiveFilterBar({
    super.key,
    required this.columns,
    required this.schema,
    required this.onLoadDistinctValues,
    required this.searchColumn,
    required this.searchQuery,
    required this.filters,
    required this.onSearchChanged,
    required this.onSearchColumnChanged,
    required this.onAddFilter,
    required this.onRemoveFilter,
    required this.onClearAll,
  });

  final List<String> columns;
  final Map<String, String> schema;
  final DistinctValuesLoader onLoadDistinctValues;
  final String? searchColumn;
  final String searchQuery;
  final List<PerspectiveFilterRule> filters;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String?> onSearchColumnChanged;
  final ValueChanged<PerspectiveFilterRule> onAddFilter;
  final ValueChanged<int> onRemoveFilter;
  final VoidCallback onClearAll;

  @override
  State<PerspectiveFilterBar> createState() => _PerspectiveFilterBarState();
}

class _PerspectiveFilterBarState extends State<PerspectiveFilterBar> {
  late final TextEditingController _searchCtrl;

  static List<(String, String)> _operatorsForType(String dataType) {
    switch (dataType) {
      case 'integer':
      case 'float':
        return const [
          ('range', 'intervalo (de .. até)'),
          ('>=', 'maior ou igual (≥)'),
          ('<=', 'menor ou igual (≤)'),
          ('>', 'maior (>)'),
          ('<', 'menor (<)'),
          ('==', 'igual (=)'),
          ('!=', 'diferente (≠)'),
          ('is null', 'está vazio'),
          ('is not null', 'não está vazio'),
        ];
      case 'date':
      case 'datetime':
        return const [
          ('range', 'período (de .. até)'),
          ('>=', 'a partir de (≥)'),
          ('<=', 'até (≤)'),
          ('==', 'igual (=)'),
          ('!=', 'diferente (≠)'),
          ('>', 'após (>)'),
          ('<', 'antes (<)'),
          ('is null', 'está vazio'),
          ('is not null', 'não está vazio'),
        ];
      case 'boolean':
        return const [
          ('==', 'igual (=)'),
          ('is null', 'está vazio'),
          ('is not null', 'não está vazio'),
        ];
      default:
        return const [
          ('in', 'seleção múltipla (in)'),
          ('not in', 'excluir seleção (not in)'),
          ('contains', 'contém'),
          ('==', 'igual (=)'),
          ('!=', 'diferente (≠)'),
          ('begins with', 'começa com'),
          ('ends with', 'termina com'),
          ('is null', 'está vazio'),
          ('is not null', 'não está vazio'),
        ];
    }
  }

  static String _typeBadge(String dataType) {
    switch (dataType) {
      case 'integer':
        return 'int';
      case 'float':
        return 'num';
      case 'boolean':
        return 'bool';
      case 'date':
      case 'datetime':
        return 'data';
      default:
        return 'txt';
    }
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController(text: widget.searchQuery);
  }

  @override
  void didUpdateWidget(covariant PerspectiveFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchQuery != _searchCtrl.text) {
      _searchCtrl.text = widget.searchQuery;
    }
  }

  final ScrollController _controlsScrollCtrl = ScrollController();
  final ScrollController _chipsScrollCtrl = ScrollController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    _controlsScrollCtrl.dispose();
    _chipsScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _openAddFilterDialog() async {
    if (widget.columns.isEmpty) return;

    final created = await showDialog<PerspectiveFilterRule>(
      context: context,
      builder: (_) => _AddFilterDialog(
        columns: widget.columns,
        schema: widget.schema,
        initialColumn: widget.searchColumn ?? widget.columns.first,
        onLoadDistinctValues: widget.onLoadDistinctValues,
      ),
    );

    if (created != null) {
      widget.onAddFilter(created);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final hasAnyFilter =
        widget.filters.isNotEmpty || widget.searchQuery.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.space8,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        border: Border(
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.4)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Scrollbar(
            controller: _controlsScrollCtrl,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _controlsScrollCtrl,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (widget.columns.isNotEmpty) ...[
                    SizedBox(
                      width: 210,
                      child: DropdownMenu<String>(
                        menuHeight: 300,
                        expandedInsets: EdgeInsets.zero,
                        initialSelection:
                            widget.columns.contains(widget.searchColumn)
                                ? widget.searchColumn
                                : widget.columns.first,
                        enableFilter: true,
                        enableSearch: true,
                        requestFocusOnTap: true,
                        label: Text(AppLocalizations.tr('Coluna')),
                        inputDecorationTheme: const InputDecorationTheme(
                          border: OutlineInputBorder(),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                        ),
                        dropdownMenuEntries: widget.columns
                            .map(
                              (c) => DropdownMenuEntry(
                                value: c,
                                label:
                                    '$c [${_typeBadge(widget.schema[c] ?? 'string')}]',
                              ),
                            )
                            .toList(),
                        onSelected: widget.onSearchColumnChanged,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  SizedBox(
                    width: 210,
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: widget.onSearchChanged,
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search_rounded, size: 16),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 15),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  widget.onSearchChanged('');
                                },
                              )
                            : null,
                        hintText: AppLocalizations.tr('Buscar nos dados...'),
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed:
                        widget.columns.isEmpty ? null : _openAddFilterDialog,
                    icon: const Icon(Icons.filter_alt_outlined, size: 16),
                    label: Text(AppLocalizations.tr('Adicionar filtro')),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  if (hasAnyFilter) ...[
                    const SizedBox(width: 6),
                    TextButton.icon(
                      onPressed: widget.onClearAll,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                      label: Text(AppLocalizations.tr('Limpar')),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (widget.filters.isNotEmpty) ...[
            const SizedBox(height: 4),
            Scrollbar(
              controller: _chipsScrollCtrl,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _chipsScrollCtrl,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    for (var i = 0; i < widget.filters.length; i++) ...[
                      InputChip(
                        avatar: Icon(
                          Icons.filter_list_rounded,
                          size: 14,
                          color: cs.primary,
                        ),
                        label: Text(
                          widget.filters[i].displayLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onDeleted: () => widget.onRemoveFilter(i),
                        deleteIcon: const Icon(Icons.close_rounded, size: 14),
                        visualDensity: VisualDensity.compact,
                      ),
                      if (i < widget.filters.length - 1)
                        const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AddFilterDialog extends StatefulWidget {
  const _AddFilterDialog({
    required this.columns,
    required this.schema,
    required this.initialColumn,
    required this.onLoadDistinctValues,
  });

  final List<String> columns;
  final Map<String, String> schema;
  final String initialColumn;
  final DistinctValuesLoader onLoadDistinctValues;

  @override
  State<_AddFilterDialog> createState() => _AddFilterDialogState();
}

class _AddFilterDialogState extends State<_AddFilterDialog> {
  late String _selectedCol;
  late String _selectedOp;
  final TextEditingController _valCtrl = TextEditingController();
  final TextEditingController _valEndCtrl = TextEditingController();
  final TextEditingController _multiSearchCtrl = TextEditingController();

  bool _boolValue = true;
  bool _loadingDistinct = false;
  List<String> _distinctValues = const [];
  final Set<String> _selectedMulti = <String>{};

  String get _dataType => widget.schema[_selectedCol] ?? 'string';
  bool get _needsValue =>
      _selectedOp != 'is null' && _selectedOp != 'is not null';
  bool get _isRange => _selectedOp == 'range';
  bool get _isMulti => _selectedOp == 'in' || _selectedOp == 'not in';
  bool get _isNumeric => _dataType == 'integer' || _dataType == 'float';
  bool get _isDate => _dataType == 'date' || _dataType == 'datetime';
  bool get _isBool => _dataType == 'boolean';

  @override
  void initState() {
    super.initState();
    _selectedCol = widget.columns.contains(widget.initialColumn)
        ? widget.initialColumn
        : widget.columns.first;
    _selectedOp = _PerspectiveFilterBarState._operatorsForType(_dataType).first.$1;
    if (_isMulti) _loadDistinct();
  }

  @override
  void dispose() {
    _valCtrl.dispose();
    _valEndCtrl.dispose();
    _multiSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDistinct() async {
    setState(() {
      _loadingDistinct = true;
      _distinctValues = const [];
      _selectedMulti.clear();
    });
    final vals = await widget.onLoadDistinctValues(_selectedCol);
    if (!mounted) return;
    setState(() {
      _distinctValues = vals;
      _loadingDistinct = false;
    });
  }

  void _onColumnChanged(String col) {
    final nextType = widget.schema[col] ?? 'string';
    final ops = _PerspectiveFilterBarState._operatorsForType(nextType);
    setState(() {
      _selectedCol = col;
      _selectedOp = ops.first.$1;
      _valCtrl.clear();
      _valEndCtrl.clear();
      _selectedMulti.clear();
      _multiSearchCtrl.clear();
    });
    if (_isMulti) _loadDistinct();
  }

  Future<void> _pickDate(TextEditingController target) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(target.text.trim()) ?? now,
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      final y = picked.year.toString().padLeft(4, '0');
      final m = picked.month.toString().padLeft(2, '0');
      final d = picked.day.toString().padLeft(2, '0');
      setState(() => target.text = '$y-$m-$d');
    }
  }

  void _submit() {
    if (!_needsValue) {
      Navigator.of(context).pop(
        PerspectiveFilterRule(
          column: _selectedCol,
          operator: _selectedOp,
          value: '',
          dataType: _dataType,
        ),
      );
      return;
    }
    if (_isBool) {
      Navigator.of(context).pop(
        PerspectiveFilterRule(
          column: _selectedCol,
          operator: '==',
          value: _boolValue ? 'true' : 'false',
          dataType: _dataType,
        ),
      );
      return;
    }
    if (_isMulti) {
      if (_selectedMulti.isEmpty && _valCtrl.text.trim().isEmpty) return;
      final valStr = _selectedMulti.isNotEmpty
          ? _selectedMulti.join(', ')
          : _valCtrl.text.trim();
      Navigator.of(context).pop(
        PerspectiveFilterRule(
          column: _selectedCol,
          operator: _selectedOp,
          value: valStr,
          dataType: _dataType,
        ),
      );
      return;
    }
    if (_isRange) {
      final start = _valCtrl.text.trim();
      final end = _valEndCtrl.text.trim();
      if (start.isEmpty && end.isEmpty) return;
      Navigator.of(context).pop(
        PerspectiveFilterRule(
          column: _selectedCol,
          operator: 'range',
          value: start,
          valueEnd: end,
          dataType: _dataType,
        ),
      );
      return;
    }
    final raw = _valCtrl.text.trim();
    if (raw.isEmpty) return;
    Navigator.of(context).pop(
      PerspectiveFilterRule(
        column: _selectedCol,
        operator: _selectedOp,
        value: raw,
        dataType: _dataType,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ops = _PerspectiveFilterBarState._operatorsForType(_dataType);
    final q = _multiSearchCtrl.text.trim().toLowerCase();
    final filteredDistinct = q.isEmpty
        ? _distinctValues
        : _distinctValues.where((v) => v.toLowerCase().contains(q)).toList();

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.filter_alt_outlined, color: cs.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(AppLocalizations.tr('Adicionar filtro'))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              _dataType.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: cs.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownMenu<String>(
                menuHeight: 300,
                expandedInsets: EdgeInsets.zero,
                initialSelection: _selectedCol,
                enableFilter: true,
                enableSearch: true,
                requestFocusOnTap: true,
                label: Text(AppLocalizations.tr('Coluna')),
                dropdownMenuEntries: widget.columns
                    .map(
                      (c) => DropdownMenuEntry(
                        value: c,
                        label: '$c [${_PerspectiveFilterBarState._typeBadge(widget.schema[c] ?? 'string')}]',
                      ),
                    )
                    .toList(),
                onSelected: (v) {
                  if (v != null) _onColumnChanged(v);
                },
              ),
              const SizedBox(height: 12),
              DropdownMenu<String>(
                key: ValueKey('op-$_dataType-$_selectedCol'),
                menuHeight: 300,
                expandedInsets: EdgeInsets.zero,
                initialSelection: _selectedOp,
                enableFilter: true,
                enableSearch: true,
                requestFocusOnTap: true,
                label: Text(AppLocalizations.tr('Operador')),
                dropdownMenuEntries: ops
                    .map(
                      (op) => DropdownMenuEntry(
                        value: op.$1,
                        label: '${op.$1} — ${op.$2}',
                      ),
                    )
                    .toList(),
                onSelected: (v) {
                  if (v == null) return;
                  setState(() => _selectedOp = v);
                  if ((v == 'in' || v == 'not in') && _distinctValues.isEmpty) {
                    _loadDistinct();
                  }
                },
              ),
              if (_needsValue) ...[
                const SizedBox(height: 14),
                if (_isBool)
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Verdadeiro (true)')),
                      ButtonSegment(value: false, label: Text('Falso (false)')),
                    ],
                    selected: {_boolValue},
                    onSelectionChanged: (s) =>
                        setState(() => _boolValue = s.first),
                  )
                else if (_isMulti)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _multiSearchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          hintText: AppLocalizations.tr('Buscar valores...'),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_loadingDistinct)
                        const SizedBox(
                          height: 140,
                          child: ListSkeleton(
                            itemCount: 4,
                            showLeading: false,
                            dense: true,
                            padding: EdgeInsets.all(8),
                          ),
                        )
                      else if (_distinctValues.isEmpty)
                        TextField(
                          controller: _valCtrl,
                          decoration: InputDecoration(
                            labelText: AppLocalizations.tr(
                              'Valores (separados por vírgula)',
                            ),
                            border: const OutlineInputBorder(),
                          ),
                        )
                      else
                        Container(
                          constraints: const BoxConstraints(maxHeight: 220),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                            border: Border.all(
                              color: cs.outlineVariant.withValues(alpha: 0.6),
                            ),
                          ),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: filteredDistinct.length,
                            itemBuilder: (_, idx) {
                              final item = filteredDistinct[idx];
                              final checked = _selectedMulti.contains(item);
                              return CheckboxListTile(
                                dense: true,
                                value: checked,
                                title: Text(
                                  item,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onChanged: (v) {
                                  setState(() {
                                    if (v == true) {
                                      _selectedMulti.add(item);
                                    } else {
                                      _selectedMulti.remove(item);
                                    }
                                  });
                                },
                              );
                            },
                          ),
                        ),
                    ],
                  )
                else if (_isRange)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _valCtrl,
                          keyboardType: _isNumeric
                              ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                  signed: true,
                                )
                              : TextInputType.text,
                          decoration: InputDecoration(
                            labelText: _isDate ? 'De (YYYY-MM-DD)' : 'Mínimo (≥)',
                            border: const OutlineInputBorder(),
                            suffixIcon: _isDate
                                ? IconButton(
                                    icon: const Icon(Icons.calendar_today, size: 17),
                                    onPressed: () => _pickDate(_valCtrl),
                                  )
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _valEndCtrl,
                          keyboardType: _isNumeric
                              ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                  signed: true,
                                )
                              : TextInputType.text,
                          decoration: InputDecoration(
                            labelText: _isDate ? 'Até (YYYY-MM-DD)' : 'Máximo (≤)',
                            border: const OutlineInputBorder(),
                            suffixIcon: _isDate
                                ? IconButton(
                                    icon: const Icon(Icons.calendar_today, size: 17),
                                    onPressed: () => _pickDate(_valEndCtrl),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  TextField(
                    controller: _valCtrl,
                    autofocus: true,
                    keyboardType: _isNumeric
                        ? const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          )
                        : TextInputType.text,
                    decoration: InputDecoration(
                      labelText: _isDate
                          ? 'Data (YYYY-MM-DD)'
                          : AppLocalizations.tr('Valor'),
                      border: const OutlineInputBorder(),
                      suffixIcon: _isDate
                          ? IconButton(
                              icon: const Icon(Icons.calendar_today, size: 17),
                              onPressed: () => _pickDate(_valCtrl),
                            )
                          : null,
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppLocalizations.tr('Cancelar')),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text(AppLocalizations.tr('Aplicar')),
        ),
      ],
    );
  }
}
