/// Reads a number the user typed, with either a point or a comma as the
/// decimal separator.
///
/// When both appear, the last one is the decimal separator and the other
/// groups thousands: `1.250,5` and `1,250.5` both give 1250.5. Returns null
/// when the text is not a number.
double? parseDecimalInput(String text) {
  var value = text.replaceAll(RegExp(r'\s'), '');
  final comma = value.lastIndexOf(',');
  final point = value.lastIndexOf('.');
  if (comma >= 0 && point >= 0) {
    value = comma > point
        ? value.replaceAll('.', '').replaceAll(',', '.')
        : value.replaceAll(',', '');
  } else {
    value = value.replaceAll(',', '.');
  }
  final parsed = double.tryParse(value);
  return parsed != null && parsed.isFinite ? parsed : null;
}

/// Formats a number for an input field without rounding it away: up to
/// [maxDecimals] decimals and no trailing zeros past [minDecimals], which is 0
/// for a quantity and 2 for a price.
String formatDecimalInput(
  double value, {
  int minDecimals = 0,
  int maxDecimals = 6,
}) {
  final text = value.toStringAsFixed(maxDecimals);
  if (!text.contains('.')) return text;
  final trimmed = text.replaceFirst(RegExp(r'\.?0+$'), '');
  final point = trimmed.indexOf('.');
  final decimals = point < 0 ? 0 : trimmed.length - point - 1;
  if (decimals < minDecimals) return value.toStringAsFixed(minDecimals);
  return trimmed == '-0' ? '0' : trimmed;
}
