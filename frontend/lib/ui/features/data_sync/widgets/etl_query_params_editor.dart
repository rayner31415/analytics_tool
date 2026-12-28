import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';

/// Represents a single typed SQL parameter (e.g. `@data_inicio` for BigQuery TVFs).
class EtlQueryParam {
  EtlQueryParam({
    this.name = '',
    this.type = 'STRING',
    this.value = '',
  });

  String name;
  String type;
  String value;

  Map<String, Object?> toJson() => {
        'name': name.trim().replaceFirst(RegExp(r'^@+'), ''),
        'type': type,
        'value': value,
      };

  factory EtlQueryParam.fromJson(Map<Object?, Object?> json) => EtlQueryParam(
        name: (json['name'] ?? '').toString(),
        type: (json['type'] ?? 'STRING').toString().toUpperCase(),
        value: (json['value'] ?? '').toString(),
      );
}

/// Modular editor for parameterized ETL queries (`@param` + dynamic date macros).
class EtlQueryParamsEditor extends StatelessWidget {
  const EtlQueryParamsEditor({
    super.key,
    required this.params,
    required this.sourceType,
    required this.onChanged,
  });

  final List<EtlQueryParam> params;
  final String sourceType;
  final VoidCallback onChanged;

  static const List<String> _types = [
    'STRING',
    'INT64',
    'FLOAT64',
    'BOOL',
    'DATE',
    'DATETIME',
    'TIMESTAMP',
    'ARRAY<STRING>',
    'ARRAY<INT64>',
    'ARRAY<FLOAT64>',
    'ARRAY<BOOL>',
    'ARRAY<DATE>',
    'ARRAY<DATETIME>',
    'ARRAY<TIMESTAMP>',
  ];

  static const List<String> _macros = [
    '{{today}}',
    '{{yesterday}}',
    '{{days_ago:30}}',
    '{{month_start}}',
    '{{year_start}}',
    '{{now}}',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isBigQuery = sourceType == 'bigquery';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, size: 17, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t('Parâmetros da Query (ex: TVF BigQuery)'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      isBigQuery
                          ? context.t(
                              'Use @nome na query (ex: SELECT * FROM `proj.ds.tvf`(@data_inicio, @uf)). Aceita macros como {{days_ago:30}}.',
                            )
                          : context.t(
                              'Macros dinâmicas ({{today}}, {{days_ago:30}}, {{month_start}}) são resolvidas automaticamente no SQL.',
                            ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () {
                  params.add(EtlQueryParam(type: 'DATE', value: '{{today}}'));
                  onChanged();
                },
                icon: const Icon(Icons.add_rounded, size: 16),
                label: Text(context.t('Adicionar parâmetro')),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          if (params.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (var i = 0; i < params.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _ParamRow(
                key: ValueKey('etl-param-$i-${params[i].hashCode}'),
                param: params[i],
                types: _types,
                onChanged: onChanged,
                onRemove: () {
                  params.removeAt(i);
                  onChanged();
                },
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  context.t('Macros rápidas:'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                for (final macro in _macros)
                  ActionChip(
                    label: Text(
                      macro,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    onPressed: () {
                      params.last.value = macro;
                      onChanged();
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ParamRow extends StatelessWidget {
  const _ParamRow({
    super.key,
    required this.param,
    required this.types,
    required this.onChanged,
    required this.onRemove,
  });

  final EtlQueryParam param;
  final List<String> types;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final safeType = types.contains(param.type) ? param.type : 'STRING';
    final isArray = safeType.startsWith('ARRAY<');
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: TextFormField(
            initialValue: param.name,
            decoration: const InputDecoration(
              isDense: true,
              prefixText: '@',
              labelText: 'Nome',
              hintText: 'data_inicio',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => param.name = v.trim(),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: DropdownButtonFormField<String>(
            initialValue: safeType,
            isDense: true,
            isExpanded: true,
            decoration: const InputDecoration(
              isDense: true,
              labelText: 'Tipo',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final t in types)
                DropdownMenuItem(
                  value: t,
                  child: Text(t, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              if (v == null) return;
              param.type = v;
              onChanged();
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 4,
          child: TextFormField(
            initialValue: param.value,
            decoration: InputDecoration(
              isDense: true,
              labelText: isArray ? 'Valores (vírgula ou JSON)' : 'Valor / Macro',
              hintText: isArray
                  ? 'SP, RJ ou ["SP","RJ"]'
                  : '{{days_ago:30}} ou 2026-01-01',
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => param.value = v,
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: context.t('Remover parâmetro'),
          icon: Icon(
            Icons.delete_outline_rounded,
            size: 18,
            color: Theme.of(context).colorScheme.error,
          ),
          visualDensity: VisualDensity.compact,
          onPressed: onRemove,
        ),
      ],
    );
  }
}

