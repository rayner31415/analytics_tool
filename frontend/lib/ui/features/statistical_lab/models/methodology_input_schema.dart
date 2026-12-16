/// Supported dynamic input widget types for statistical methodologies.
enum MethodologyInputType {
  column,
  multiColumn,
  number,
  text,
  boolean,
  select;

  String get label => switch (this) {
    MethodologyInputType.column => 'Coluna Única',
    MethodologyInputType.multiColumn => 'Múltiplas Colunas',
    MethodologyInputType.number => 'Número',
    MethodologyInputType.text => 'Texto',
    MethodologyInputType.boolean => 'Booleano (Sim/Não)',
    MethodologyInputType.select => 'Lista de Opções',
  };

  static MethodologyInputType fromString(String raw) {
    return MethodologyInputType.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => MethodologyInputType.text,
    );
  }
}

/// Declarative definition of a single input widget (column selector, numeric
/// hyperparameter, toggle, or choice dropdown) belonging to a methodology.
class MethodologyInputField {
  const MethodologyInputField({
    required this.key,
    required this.label,
    required this.type,
    this.required = false,
    this.defaultValue,
    this.options = const [],
    this.hint = '',
    this.width,
  });

  final String key;
  final String label;
  final MethodologyInputType type;
  final bool required;
  final Object? defaultValue;
  final List<String> options;
  final String hint;
  final double? width;

  Map<String, Object?> toJson() => {
    'key': key,
    'label': label,
    'type': type.name,
    'required': required,
    if (defaultValue != null) 'default_value': defaultValue,
    if (options.isNotEmpty) 'options': options,
    if (hint.isNotEmpty) 'hint': hint,
    if (width != null) 'width': width,
  };

  factory MethodologyInputField.fromJson(Map<String, Object?> json) {
    return MethodologyInputField(
      key: (json['key'] ?? '').toString(),
      label: (json['label'] ?? json['key'] ?? '').toString(),
      type: MethodologyInputType.fromString((json['type'] ?? 'text').toString()),
      required: json['required'] == true,
      defaultValue: json['default_value'],
      options: (json['options'] as List? ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      hint: (json['hint'] ?? '').toString(),
      width: (json['width'] as num?)?.toDouble(),
    );
  }
}

