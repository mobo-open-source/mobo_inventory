/// Reads an Odoo char, text or date field as display text.
///
/// Odoo returns `false`, not null, for an empty field, so a plain `toString()`
/// would show the word "false". Returns null for `false`, null and blank text,
/// and for the literal text "false" that cached data may hold, so callers can
/// fall back to `'-'`.
String? odooString(dynamic value) {
  if (value == null || value == false) return null;
  final text = value.toString().trim();
  if (text.isEmpty || text == 'false') return null;
  return text;
}
