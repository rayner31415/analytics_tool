import 'package:flutter/material.dart';

/// Supported field types for [DynamicForm] and [DynamicStepperForm].
enum DynamicFieldType {
  text,
  multiline,
  number,
  email,
  password,
  select,
  multiSelect,
  checkbox,
  switchField,
  date,
}

/// Option item for [DynamicFieldType.select] and [DynamicFieldType.multiSelect].
@immutable
class DynamicSelectOption {
  const DynamicSelectOption({
    required this.value,
    required this.label,
  });

  final String value;
  final String label;
}

/// Declarative schema for a single dynamic form field with built-in validation.
@immutable
class DynamicFieldSchema {
  const DynamicFieldSchema({
    required this.name,
    required this.label,
    this.type = DynamicFieldType.text,
    this.hint,
    this.helperText,
    this.required = false,
    this.initialValue,
    this.options = const [],
    this.minLength,
    this.maxLength,
    this.minValue,
    this.maxValue,
    this.prefixIcon,
    this.customValidator,
  });

  final String name;
  final String label;
  final DynamicFieldType type;
  final String? hint;
  final String? helperText;
  final bool required;
  final Object? initialValue;
  final List<DynamicSelectOption> options;
  final int? minLength;
  final int? maxLength;
  final num? minValue;
  final num? maxValue;
  final IconData? prefixIcon;
  final String? Function(Object? value)? customValidator;

  static final RegExp _emailRegex = RegExp(
    r'^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$',
  );

  /// Validates [value] against [required], [type] rules, bounds, and [customValidator].
  String? validate(Object? value) {
    if (required) {
      if (value == null) return '$label é obrigatório.';
      if (value is String && value.trim().isEmpty) {
        return '$label é obrigatório.';
      }
      if (value is List && value.isEmpty) {
        return 'Selecione ao menos uma opção em $label.';
      }
      if (value is bool && !value) {
        return 'É necessário marcar $label.';
      }
    }

    if (value is String && value.trim().isNotEmpty) {
      final text = value.trim();
      if (minLength != null && text.length < minLength!) {
        return '$label deve ter ao menos $minLength caracteres.';
      }
      if (maxLength != null && text.length > maxLength!) {
        return '$label deve ter no máximo $maxLength caracteres.';
      }
      if (type == DynamicFieldType.email && !_emailRegex.hasMatch(text)) {
        return 'Informe um e-mail válido.';
      }
      if (type == DynamicFieldType.number) {
        final parsed = num.tryParse(text.replaceAll(',', '.'));
        if (parsed == null) {
          return 'Informe um número válido.';
        }
        if (minValue != null && parsed < minValue!) {
          return '$label deve ser maior ou igual a $minValue.';
        }
        if (maxValue != null && parsed > maxValue!) {
          return '$label deve ser menor ou igual a $maxValue.';
        }
      }
    }

    if (customValidator != null) {
      return customValidator!(value);
    }
    return null;
  }
}

