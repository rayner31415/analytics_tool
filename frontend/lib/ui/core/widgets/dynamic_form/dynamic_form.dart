import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_tokens.dart';
import '../app_dropdown_menu.dart';
import '../searchable_multi_select.dart';
import 'dynamic_form_field.dart';

/// Renders a validated form dynamically from a list of [DynamicFieldSchema]s.
class DynamicForm extends StatefulWidget {
  const DynamicForm({
    super.key,
    required this.fields,
    this.initialValues = const {},
    this.onChanged,
    this.onSubmit,
    this.submitLabel,
    this.formKey,
  });

  final List<DynamicFieldSchema> fields;
  final Map<String, Object?> initialValues;
  final ValueChanged<Map<String, Object?>>? onChanged;
  final ValueChanged<Map<String, Object?>>? onSubmit;
  final String? submitLabel;
  final GlobalKey<FormState>? formKey;

  @override
  State<DynamicForm> createState() => DynamicFormState();
}

class DynamicFormState extends State<DynamicForm> {
  late final GlobalKey<FormState> _formKey;
  late final Map<String, Object?> _values;
  final Map<String, bool> _obscureText = {};

  @override
  void initState() {
    super.initState();
    _formKey = widget.formKey ?? GlobalKey<FormState>();
    _values = {};
    for (final field in widget.fields) {
      final initial = widget.initialValues.containsKey(field.name)
          ? widget.initialValues[field.name]
          : field.initialValue;
      if (field.type == DynamicFieldType.multiSelect) {
        _values[field.name] = List<String>.from(
          (initial as List?)?.cast<String>() ?? const [],
        );
      } else if (field.type == DynamicFieldType.checkbox ||
          field.type == DynamicFieldType.switchField) {
        _values[field.name] = (initial as bool?) ?? false;
      } else {
        _values[field.name] = initial;
      }
      if (field.type == DynamicFieldType.password) {
        _obscureText[field.name] = true;
      }
    }
  }

  Map<String, Object?> get values => Map<String, Object?>.unmodifiable(_values);

  bool validate() => _formKey.currentState?.validate() ?? false;

  void _updateValue(String name, Object? value) {
    _values[name] = value;
    widget.onChanged?.call(values);
  }

  void _handleSubmit() {
    if (validate()) {
      widget.onSubmit?.call(values);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final field in widget.fields) ...[
            _buildField(context, field),
            const SizedBox(height: AppTokens.space12),
          ],
          if (widget.onSubmit != null)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _handleSubmit,
                child: Text(widget.submitLabel ?? 'Enviar'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildField(BuildContext context, DynamicFieldSchema field) {
    switch (field.type) {
      case DynamicFieldType.text:
      case DynamicFieldType.multiline:
      case DynamicFieldType.number:
      case DynamicFieldType.email:
      case DynamicFieldType.password:
        return _buildTextField(field);
      case DynamicFieldType.select:
        return _buildSelectField(field);
      case DynamicFieldType.multiSelect:
        return _buildMultiSelectField(context, field);
      case DynamicFieldType.checkbox:
        return _buildCheckboxField(field);
      case DynamicFieldType.switchField:
        return _buildSwitchField(field);
      case DynamicFieldType.date:
        return _buildDateField(context, field);
    }
  }

  Widget _buildTextField(DynamicFieldSchema field) {
    final isPassword = field.type == DynamicFieldType.password;
    final obscure = isPassword && (_obscureText[field.name] ?? true);

    return TextFormField(
      initialValue: _values[field.name]?.toString() ?? '',
      obscureText: obscure,
      maxLines: field.type == DynamicFieldType.multiline ? 4 : 1,
      keyboardType: switch (field.type) {
        DynamicFieldType.number =>
          const TextInputType.numberWithOptions(decimal: true, signed: true),
        DynamicFieldType.email => TextInputType.emailAddress,
        DynamicFieldType.multiline => TextInputType.multiline,
        _ => TextInputType.text,
      },
      inputFormatters: field.type == DynamicFieldType.number
          ? [FilteringTextInputFormatter.allow(RegExp(r'[-0-9.,]'))]
          : null,
      decoration: InputDecoration(
        labelText: field.required ? '${field.label} *' : field.label,
        hintText: field.hint,
        helperText: field.helperText,
        border: const OutlineInputBorder(),
        prefixIcon: field.prefixIcon != null ? Icon(field.prefixIcon) : null,
        suffixIcon: isPassword
            ? IconButton(
                icon: Icon(
                  obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => setState(() {
                  _obscureText[field.name] = !obscure;
                }),
              )
            : null,
      ),
      validator: (value) => field.validate(value),
      onChanged: (value) {
        if (field.type == DynamicFieldType.number) {
          final parsed = num.tryParse(value.trim().replaceAll(',', '.'));
          _updateValue(field.name, parsed ?? value);
        } else {
          _updateValue(field.name, value);
        }
      },
    );
  }

  Widget _buildSelectField(DynamicFieldSchema field) {
    final current = _values[field.name] as String?;
    return AppDropdownMenu<String>(
      initialSelection:
          field.options.any((o) => o.value == current) ? current : null,
      labelText: field.required ? '${field.label} *' : field.label,
      hintText: field.hint,
      helperText: field.helperText,
      leadingIcon: field.prefixIcon != null ? Icon(field.prefixIcon) : null,
      entries: [
        for (final option in field.options)
          DropdownMenuEntry(value: option.value, label: option.label),
      ],
      validator: (value) => field.validate(value),
      onSelected: (value) => setState(() => _updateValue(field.name, value)),
    );
  }

  Widget _buildMultiSelectField(BuildContext context, DynamicFieldSchema field) {
    final selected = List<String>.from(
      (_values[field.name] as List?)?.cast<String>() ?? const [],
    );

    return FormField<List<String>>(
      initialValue: selected,
      validator: (value) => field.validate(value),
      builder: (state) {
        return InputDecorator(
          decoration: InputDecoration(
            labelText: field.required ? '${field.label} *' : field.label,
            helperText: field.helperText,
            errorText: state.errorText,
            border: const OutlineInputBorder(),
          ),
          child: SearchableMultiSelect<String>(
            options: [
              for (final option in field.options)
                SearchableMultiSelectOption<String>(
                  value: option.value,
                  label: option.label,
                ),
            ],
            selectedValues: selected.toSet(),
            onChanged: (nextSet) {
              final nextList = nextSet.toList();
              setState(() {
                _updateValue(field.name, nextList);
                state.didChange(nextList);
              });
            },
          ),
        );
      },
    );
  }

  Widget _buildCheckboxField(DynamicFieldSchema field) {
    final current = (_values[field.name] as bool?) ?? false;
    return FormField<bool>(
      initialValue: current,
      validator: (value) => field.validate(value),
      builder: (state) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: current,
            title: Text(field.required ? '${field.label} *' : field.label),
            subtitle: field.helperText != null ? Text(field.helperText!) : null,
            onChanged: (value) {
              final next = value ?? false;
              setState(() {
                _updateValue(field.name, next);
                state.didChange(next);
              });
            },
          ),
          if (state.hasError)
            Padding(
              padding: const EdgeInsets.only(left: AppTokens.space12),
              child: Text(
                state.errorText!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSwitchField(DynamicFieldSchema field) {
    final current = (_values[field.name] as bool?) ?? false;
    return FormField<bool>(
      initialValue: current,
      validator: (value) => field.validate(value),
      builder: (state) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: current,
        title: Text(field.required ? '${field.label} *' : field.label),
        subtitle: field.helperText != null ? Text(field.helperText!) : null,
        onChanged: (value) {
          setState(() {
            _updateValue(field.name, value);
            state.didChange(value);
          });
        },
      ),
    );
  }

  Widget _buildDateField(BuildContext context, DynamicFieldSchema field) {
    final current = _values[field.name] as DateTime?;
    final formatted = current == null
        ? ''
        : '${current.day.toString().padLeft(2, '0')}/'
            '${current.month.toString().padLeft(2, '0')}/'
            '${current.year}';

    return FormField<DateTime>(
      initialValue: current,
      validator: (value) => field.validate(value),
      builder: (state) => InkWell(
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: current ?? DateTime.now(),
            firstDate: DateTime(1900),
            lastDate: DateTime(2100),
          );
          if (picked != null) {
            setState(() {
              _updateValue(field.name, picked);
              state.didChange(picked);
            });
          }
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: field.required ? '${field.label} *' : field.label,
            hintText: field.hint ?? 'DD/MM/AAAA',
            helperText: field.helperText,
            errorText: state.errorText,
            border: const OutlineInputBorder(),
            prefixIcon: Icon(field.prefixIcon ?? Icons.calendar_today_outlined),
          ),
          child: Text(
            formatted.isEmpty ? (field.hint ?? 'Selecionar data') : formatted,
            style: formatted.isEmpty
                ? Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    )
                : null,
          ),
        ),
      ),
    );
  }
}

