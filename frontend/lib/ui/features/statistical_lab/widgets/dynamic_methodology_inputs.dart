import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/widgets/searchable_multi_select.dart';
import '../models/methodology_input_schema.dart';

/// Dynamically renders input widgets (single-column dropdowns, multi-column
/// chip selectors, numeric fields, switches, and choice dropdowns) according
/// to a methodology's [MethodologyInputField] schema.
class DynamicMethodologyInputs extends StatelessWidget {
  const DynamicMethodologyInputs({
    super.key,
    required this.schemaKey,
    required this.fields,
    required this.availableColumns,
    required this.values,
    required this.onChanged,
  });

  /// Unique key identifying the active methodology (so text fields reset cleanly).
  final String schemaKey;
  final List<MethodologyInputField> fields;
  final List<String> availableColumns;
  final Map<String, Object?> values;
  final void Function(String key, Object? value) onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (fields.isEmpty) {
      return Text(
        context.t('Esta metodologia não possui parâmetros extras configurados.'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    final inlineFields = fields
        .where((f) => f.type != MethodologyInputType.multiColumn)
        .toList();
    final multiColFields = fields
        .where((f) => f.type == MethodologyInputType.multiColumn)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (inlineFields.isNotEmpty)
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: inlineFields
                .map((f) => _buildInlineField(context, f))
                .toList(),
          ),
        for (final field in multiColFields) ...[
          const SizedBox(height: 14),
          _buildMultiColumnField(context, theme, field),
        ],
      ],
    );
  }

  Widget _buildInlineField(BuildContext context, MethodologyInputField field) {
    final current = values[field.key] ?? field.defaultValue;
    switch (field.type) {
      case MethodologyInputType.column:
        final currentStr = current?.toString();
        final validVal =
            (currentStr != null && availableColumns.contains(currentStr))
                ? currentStr
                : null;
        return SizedBox(
          width: field.width ?? 240,
          child: AppDropdownMenu<String?>(
            key: ValueKey('${schemaKey}_col_${field.key}_$validVal'),
            initialSelection: validVal,
            labelText: field.required
                ? '${context.t(field.label)} *'
                : context.t(field.label),
            entries: [
              if (!field.required)
                DropdownMenuEntry<String?>(
                  value: null,
                  label: context.t('(Nenhum)'),
                ),
              ...availableColumns.map(
                (c) => DropdownMenuEntry<String?>(value: c, label: c),
              ),
            ],
            onSelected: (v) => onChanged(field.key, v),
          ),
        );

      case MethodologyInputType.select:
        final currentStr = current?.toString();
        final validVal =
            (currentStr != null && field.options.contains(currentStr))
                ? currentStr
                : (field.options.isNotEmpty ? field.options.first : null);
        return SizedBox(
          width: field.width ?? 220,
          child: AppDropdownMenu<String>(
            key: ValueKey('${schemaKey}_sel_${field.key}_$validVal'),
            initialSelection: validVal,
            labelText: field.required
                ? '${context.t(field.label)} *'
                : context.t(field.label),
            entries: field.options
                .map((opt) => DropdownMenuEntry(value: opt, label: opt))
                .toList(),
            onSelected: (v) => onChanged(field.key, v),
          ),
        );

      case MethodologyInputType.number:
        return SizedBox(
          width: field.width ?? 140,
          child: TextFormField(
            key: ValueKey('${schemaKey}_num_${field.key}'),
            initialValue: current?.toString() ?? '',
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            decoration: InputDecoration(
              labelText: field.required
                  ? '${context.t(field.label)} *'
                  : context.t(field.label),
              hintText: field.hint.isNotEmpty ? context.t(field.hint) : null,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (raw) {
              final trimmed = raw.trim();
              if (trimmed.isEmpty) {
                onChanged(field.key, null);
              } else {
                onChanged(
                  field.key,
                  int.tryParse(trimmed) ?? double.tryParse(trimmed) ?? trimmed,
                );
              }
            },
          ),
        );

      case MethodologyInputType.text:
        return SizedBox(
          width: field.width ?? 220,
          child: TextFormField(
            key: ValueKey('${schemaKey}_txt_${field.key}'),
            initialValue: current?.toString() ?? '',
            decoration: InputDecoration(
              labelText: field.required
                  ? '${context.t(field.label)} *'
                  : context.t(field.label),
              hintText: field.hint.isNotEmpty ? context.t(field.hint) : null,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (raw) => onChanged(field.key, raw),
          ),
        );

      case MethodologyInputType.boolean:
        final checked = current == true || current?.toString() == 'true';
        return FilterChip(
          label: Text(context.t(field.label)),
          selected: checked,
          onSelected: (v) => onChanged(field.key, v),
        );

      case MethodologyInputType.multiColumn:
        return const SizedBox.shrink();
    }
  }

  Widget _buildMultiColumnField(
    BuildContext context,
    ThemeData theme,
    MethodologyInputField field,
  ) {
    final rawVal = values[field.key];
    final selectedSet = <String>{
      if (rawVal is Iterable) ...rawVal.map((e) => e.toString()),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          field.required
              ? '${context.t(field.label)} *'
              : context.t(field.label),
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (field.hint.isNotEmpty)
          Text(
            context.t(field.hint),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: 8),
        SearchableMultiSelect<String>(
          key: ValueKey('${schemaKey}_multi_${field.key}'),
          options: availableColumns
              .map(
                (col) =>
                    SearchableMultiSelectOption<String>(value: col, label: col),
              )
              .toList(),
          selectedValues: selectedSet,
          emptyText: context.t('Nenhuma coluna disponível nesta tabela.'),
          onChanged: (next) => onChanged(field.key, next.toList()),
        ),
      ],
    );
  }
}

