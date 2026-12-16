import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../models/methodology_input_schema.dart';

/// Visual builder that lets users add, edit, and remove custom input fields
/// (column selectors, multi-column selectors, numbers, toggles, dropdowns)
/// for any custom statistical methodology.
class MethodologySchemaBuilder extends StatelessWidget {
  const MethodologySchemaBuilder({
    super.key,
    required this.fields,
    required this.onChanged,
    this.readOnly = false,
  });

  final List<MethodologyInputField> fields;
  final ValueChanged<List<MethodologyInputField>> onChanged;
  final bool readOnly;

  Future<void> _openFieldDialog(
    BuildContext context, {
    MethodologyInputField? existing,
    int? index,
  }) async {
    final keyCtrl = TextEditingController(text: existing?.key ?? '');
    final labelCtrl = TextEditingController(text: existing?.label ?? '');
    final defaultCtrl = TextEditingController(
      text: existing?.defaultValue?.toString() ?? '',
    );
    final optionsCtrl = TextEditingController(
      text: (existing?.options ?? const []).join(', '),
    );
    final hintCtrl = TextEditingController(text: existing?.hint ?? '');
    var type = existing?.type ?? MethodologyInputType.column;
    var required = existing?.required ?? false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            existing == null
                ? ctx.t('Adicionar Campo de Input')
                : ctx.t('Editar Campo de Input'),
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: keyCtrl,
                    decoration: InputDecoration(
                      labelText: ctx.t(
                        'Chave (ex: target_column, alpha, group_col)',
                      ),
                      helperText: ctx.t(
                        'Acessível no código via params["chave"] (ou target_col / feature_cols)',
                      ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: labelCtrl,
                    decoration: InputDecoration(
                      labelText: ctx.t('Rótulo exibido na tela'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppDropdownMenu<MethodologyInputType>(
                    initialSelection: type,
                    labelText: ctx.t('Tipo de Widget'),
                    entries: MethodologyInputType.values
                        .map(
                          (t) => DropdownMenuEntry(
                            value: t,
                            label: ctx.t(t.label),
                          ),
                        )
                        .toList(),
                    onSelected: (v) {
                      if (v != null) setDialogState(() => type = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  if (type == MethodologyInputType.select) ...[
                    TextField(
                      controller: optionsCtrl,
                      decoration: InputDecoration(
                        labelText: ctx.t('Opções (separadas por vírgula)'),
                        hintText: 'pearson, spearman, kendall',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (type == MethodologyInputType.number ||
                      type == MethodologyInputType.text ||
                      type == MethodologyInputType.select ||
                      type == MethodologyInputType.boolean) ...[
                    TextField(
                      controller: defaultCtrl,
                      decoration: InputDecoration(
                        labelText: ctx.t('Valor padrão (opcional)'),
                        hintText: type == MethodologyInputType.boolean
                            ? ctx.t('true ou false')
                            : null,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: hintCtrl,
                    decoration: InputDecoration(
                      labelText: ctx.t('Dica / Ajuda (opcional)'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: required,
                    title: Text(ctx.t('Campo obrigatório')),
                    onChanged: (v) =>
                        setDialogState(() => required = v ?? false),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(ctx.t('Cancelar')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(ctx.t('Salvar Campo')),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final rawKey = keyCtrl.text
          .trim()
          .replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
      final rawLabel = labelCtrl.text.trim();
      if (rawKey.isNotEmpty) {
        Object? parsedDefault;
        final defStr = defaultCtrl.text.trim();
        if (defStr.isNotEmpty) {
          if (type == MethodologyInputType.number) {
            parsedDefault =
                int.tryParse(defStr) ?? double.tryParse(defStr) ?? defStr;
          } else if (type == MethodologyInputType.boolean) {
            parsedDefault = defStr.toLowerCase() == 'true';
          } else {
            parsedDefault = defStr;
          }
        }
        final opts = optionsCtrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();

        final field = MethodologyInputField(
          key: rawKey,
          label: rawLabel.isNotEmpty ? rawLabel : rawKey,
          type: type,
          required: required,
          defaultValue: parsedDefault,
          options: opts,
          hint: hintCtrl.text.trim(),
        );

        final next = List<MethodologyInputField>.from(fields);
        if (index != null && index >= 0 && index < next.length) {
          next[index] = field;
        } else {
          next.add(field);
        }
        onChanged(next);
      }
    }

    keyCtrl.dispose();
    labelCtrl.dispose();
    defaultCtrl.dispose();
    optionsCtrl.dispose();
    hintCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${context.t('Campos de Input e Seleções de Colunas')} (${fields.length})',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (!readOnly)
              FilledButton.tonalIcon(
                onPressed: () => _openFieldDialog(context),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: Text(context.t('Adicionar Campo')),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (fields.isEmpty)
          Text(
            context.t(
              'Nenhum campo configurado. Adicione campos para gerar os inputs dinamicamente na aba Executar.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < fields.length; i++)
                InputChip(
                  avatar: Icon(_iconFor(fields[i].type), size: 16),
                  label: Text(
                    '${context.t(fields[i].label)} (${fields[i].key} • ${context.t(fields[i].type.label)})',
                  ),
                  onPressed: readOnly
                      ? null
                      : () => _openFieldDialog(
                            context,
                            existing: fields[i],
                            index: i,
                          ),
                  onDeleted: readOnly
                      ? null
                      : () {
                          final next = List<MethodologyInputField>.from(fields)
                            ..removeAt(i);
                          onChanged(next);
                        },
                ),
            ],
          ),
      ],
    );
  }

  IconData _iconFor(MethodologyInputType type) => switch (type) {
    MethodologyInputType.column => Icons.view_column_outlined,
    MethodologyInputType.multiColumn => Icons.checklist_rounded,
    MethodologyInputType.number => Icons.numbers_rounded,
    MethodologyInputType.text => Icons.text_fields_rounded,
    MethodologyInputType.boolean => Icons.toggle_on_outlined,
    MethodologyInputType.select => Icons.list_alt_rounded,
  };
}

