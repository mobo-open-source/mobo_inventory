/// Converts between Odoo's datetimes and the device's local time.
///
/// Odoo stores and returns datetimes in UTC as `yyyy-MM-dd HH:mm:ss`, with no
/// zone marker, so [DateTime.parse] alone would read them as local time.
library;

/// Reads an Odoo datetime as local time.
///
/// Returns null for `false`, null, blank and malformed values. A date without
/// a time (`yyyy-MM-dd`) has no zone and is returned as that day.
DateTime? parseOdooDateTime(dynamic value) {
  if (value is! String) return null;
  final parsed = DateTime.tryParse(value.trim());
  if (parsed == null) return null;
  if (parsed.isUtc) return parsed.toLocal();
  if (value.trim().length <= 10) return parsed;
  return DateTime.utc(
    parsed.year,
    parsed.month,
    parsed.day,
    parsed.hour,
    parsed.minute,
    parsed.second,
  ).toLocal();
}

/// Formats [local] the way Odoo stores datetimes: in UTC.
String formatOdooDateTime(DateTime local) {
  final utc = local.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${utc.year.toString().padLeft(4, '0')}-${two(utc.month)}-'
      '${two(utc.day)} ${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}';
}

/// Builds the domain that keeps the records whose datetime [field] falls
/// between two calendar days, both included.
///
/// The days are the user's own, so their bounds are converted to UTC.
List<List<dynamic>> odooDayRangeDomain(
  String field, {
  DateTime? start,
  DateTime? end,
}) => [
  if (start != null)
    [
      field,
      '>=',
      formatOdooDateTime(DateTime(start.year, start.month, start.day)),
    ],
  if (end != null)
    [
      field,
      '<',
      formatOdooDateTime(DateTime(end.year, end.month, end.day + 1)),
    ],
];

/// Formats an Odoo datetime for display in the device's local time, as
/// `yyyy-MM-dd HH:mm`. Returns null when [value] holds no date.
String? displayOdooDateTime(dynamic value) {
  final local = parseOdooDateTime(value);
  if (local == null) return null;
  String two(int v) => v.toString().padLeft(2, '0');
  final day = '${local.year}-${two(local.month)}-${two(local.day)}';
  final hasTime = value is String && value.trim().length > 10;
  return hasTime ? '$day ${two(local.hour)}:${two(local.minute)}' : day;
}
