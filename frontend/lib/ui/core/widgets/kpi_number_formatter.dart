/// Locale-aware numeric formatter for KPI cards supporting:
/// - `currency`: `R$ 1.234,56` (pt) / `$ 1,234.56` (en) / `€ 1.234,56` (es)
/// - `percent` / `percentage`: `12,34%` (pt) / `12.34%` (en)
/// - `integer`: `1.234` (pt) / `1,234` (en)
/// - `float` / `number`: `1.234,56` (pt) / `1,234.56` (en)
class KpiNumberFormatter {
  KpiNumberFormatter._();

  static String format(
    num value, {
    String? format = 'float',
    String localeCode = 'pt',
    int? decimals,
    String? currencySymbol,
  }) {
    final v = value.toDouble();
    final isEn = localeCode == 'en';
    final thousandsSep = isEn ? ',' : '.';
    final decimalSep = isEn ? '.' : ',';
    final fmt = (format ?? 'float').trim().toLowerCase();

    switch (fmt) {
      case 'currency':
      case 'currency_brl': {
        final sym = currencySymbol ?? 'R\$';
        final frac = decimals ?? 2;
        return '$sym ${_formatParts(v, frac, thousandsSep, decimalSep)}';
      }
      case 'currency_usd': {
        final frac = decimals ?? 2;
        return 'US\$ ${_formatParts(v, frac, ',', '.')}';
      }
      case 'percent':
      case 'percentage': {
        final frac = decimals ?? 2;
        return '${_formatParts(v, frac, thousandsSep, decimalSep)}%';
      }
      case 'integer':
      case 'int':
        return _formatParts(v.roundToDouble(), 0, thousandsSep, decimalSep);
      case 'float':
      case 'decimal':
      case 'number':
      default: {
        final frac = decimals ?? 2;
        return _formatParts(v, frac, thousandsSep, decimalSep);
      }
    }
  }

  static String _formatParts(
    double value,
    int decimals,
    String thousandsSep,
    String decimalSep,
  ) {
    final isNeg = value < 0;
    final fixed = value.abs().toStringAsFixed(decimals);
    final parts = fixed.split('.');
    final intDigits = parts[0];
    final buf = StringBuffer();
    for (var i = 0; i < intDigits.length; i++) {
      final remaining = intDigits.length - i;
      if (i > 0 && remaining % 3 == 0) {
        buf.write(thousandsSep);
      }
      buf.write(intDigits[i]);
    }
    final sign = isNeg ? '-' : '';
    if (decimals > 0 && parts.length > 1) {
      return '$sign$buf$decimalSep${parts[1]}';
    }
    return '$sign$buf';
  }
}

