import 'package:flutter/material.dart';

/// Standardized searchable & filterable [DropdownMenu] wrapper with
/// `menuHeight = 300`, `enableSearch = true`, `enableFilter = true`, and
/// optional [FormField] validation.
class AppDropdownMenu<T> extends StatelessWidget {
  const AppDropdownMenu({
    super.key,
    required this.entries,
    required this.onSelected,
    this.initialSelection,
    this.labelText,
    this.hintText,
    this.helperText,
    this.errorText,
    this.leadingIcon,
    this.width,
    this.menuHeight = 300,
    this.enabled = true,
    this.enableSearch = true,
    this.enableFilter = true,
    this.requestFocusOnTap = true,
    this.validator,
  });

  final List<DropdownMenuEntry<T>> entries;
  final ValueChanged<T?>? onSelected;
  final T? initialSelection;
  final String? labelText;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final Widget? leadingIcon;
  final double? width;
  final double menuHeight;
  final bool enabled;
  final bool enableSearch;
  final bool enableFilter;
  final bool requestFocusOnTap;
  final FormFieldValidator<T>? validator;

  Widget _buildMenu({String? formError, ValueChanged<T?>? handleSelected}) {
    final effectiveError = formError ?? errorText;
    return DropdownMenu<T>(
      key: ValueKey(
        '${initialSelection}_${entries.length}_${entries.isNotEmpty ? entries.first.value : ''}',
      ),
      width: width,
      expandedInsets: width == null ? EdgeInsets.zero : null,
      menuHeight: menuHeight,
      enabled: enabled,
      enableSearch: enableSearch,
      enableFilter: enableFilter,
      requestFocusOnTap: requestFocusOnTap,
      initialSelection: initialSelection,
      label: labelText != null ? Text(labelText!) : null,
      hintText: hintText,
      helperText: helperText,
      errorText: effectiveError,
      leadingIcon: leadingIcon,
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      dropdownMenuEntries: entries,
      onSelected: handleSelected ?? onSelected,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (validator == null) {
      return _buildMenu();
    }
    return FormField<T>(
      initialValue: initialSelection,
      validator: validator,
      builder: (field) => _buildMenu(
        formError: field.errorText,
        handleSelected: (value) {
          field.didChange(value);
          onSelected?.call(value);
        },
      ),
    );
  }
}

