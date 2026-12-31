import '../services/odoo_session_manager.dart';
import 'odoo_compat.dart';
import 'odoo_user_tz.dart';

/// Counts records per group on every supported Odoo release.
///
/// Up to Odoo 19 this is `read_group(domain, fields, groupby, lazy: false)`.
/// Odoo 20 gave `read_group` a new signature and tuple results, so there the
/// counts come from `formatted_read_group` and are reshaped into the same rows.
class OdooReadGroup {
  OdooReadGroup._();

  /// Field types read by [_isDateField], keyed `model|field`.
  static final Map<String, String?> _fieldTypes = {};

  /// The units Odoo can bucket a date group by, offered as chips in the filter
  /// sheet.
  static const dateUnits = ['year', 'quarter', 'month', 'week', 'day'];

  /// The group-by spec that buckets the date [field] per [unit], such as
  /// `create_date:week`. A missing or unknown unit means day.
  ///
  /// The unit is always written out, because Odoo groups a bare date field by
  /// month.
  static String dateGroupBy(String field, String? unit) =>
      '$field:${dateUnits.contains(unit) ? unit : 'day'}';

  /// The unit of a [field] group-by (the reverse of [dateGroupBy]), so the
  /// filter sheet can reselect its chip. Null when [groupBy] is not on [field].
  static String? dateUnitOf(String? groupBy, String field) {
    if (groupBy == null || groupBy.split(':').first != field) return null;
    final unit = groupBy.contains(':') ? groupBy.split(':').last : 'month';
    return dateUnits.contains(unit) ? unit : 'day';
  }

  /// Returns rows shaped like those of a `lazy: false` `read_group`: `{groupBy:
  /// value, '__count': int, '__domain': List}`.
  ///
  /// Many2one values are `[id, name]`. On Odoo 20 a date group's value is
  /// `[rangeStart, label]` rather than the bare label, so callers must read the
  /// label from index 1 of a list, as they do for a many2one.
  static Future<List<Map<String, dynamic>>> counts({
    required String model,
    required List<dynamic> domain,
    required String groupBy,
    Map<String, dynamic>? context,
  }) => countsBy(
    model: model,
    domain: domain,
    groupBy: [groupBy],
    context: context,
  );

  /// Like [counts], grouped by several fields at once.
  ///
  /// Returns one row per combination, with a value for every field in
  /// [groupBy].
  static Future<List<Map<String, dynamic>>> countsBy({
    required String model,
    required List<dynamic> domain,
    required List<String> groupBy,
    Map<String, dynamic>? context,
  }) async {
    final compat = await OdooCompat.current();
    // Date groups are bucketed in the user's timezone, as in Odoo's web client;
    // see [OdooUserTz].
    if (context?['tz'] == null) {
      final tz = await OdooUserTz.current();
      if (tz != null) context = {...?context, 'tz': tz};
    }

    if (compat.hasLegacyReadGroup) {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': model,
        'method': 'read_group',
        'args': [domain],
        'kwargs': {
          'fields': ['id'],
          'groupby': groupBy,
          'lazy': false,
          if (context != null) 'context': context,
        },
      });
      if (result is! List) return const [];
      return [
        for (final row in result)
          if (row is Map) Map<String, dynamic>.from(row),
      ];
    }

    // Odoo 20 refuses a date group without a unit. Month is what earlier
    // releases use for one.
    final specs = <String, String>{
      for (final field in groupBy)
        field: await _isDateField(model, field, context)
            ? '$field:month'
            : field,
    };

    final result = await OdooSessionManager.callKwWithCompany({
      'model': model,
      'method': 'formatted_read_group',
      'args': [domain],
      'kwargs': {
        'groupby': specs.values.toList(),
        'aggregates': ['__count'],
        if (context != null) 'context': context,
      },
    });
    if (result is! List) return const [];
    return [
      for (final row in result)
        if (row is Map)
          {
            for (final entry in specs.entries) entry.key: row[entry.value],
            '__count': row['__count'],
            // Two well-formed domains concatenated are AND-ed.
            '__domain': [
              ...domain,
              ...(row['__extra_domain'] is List
                  ? row['__extra_domain'] as List
                  : const []),
            ],
          },
    ];
  }

  /// Whether [field] of [model] is a date or datetime, asked once per field.
  static Future<bool> _isDateField(
    String model,
    String field,
    Map<String, dynamic>? context,
  ) async {
    // A related path (`product_id.categ_id`) is never a date in this app.
    if (field.contains('.') || field.contains(':')) return false;
    final key = '$model|$field';
    if (!_fieldTypes.containsKey(key)) {
      try {
        final res = await OdooSessionManager.callKwWithCompany({
          'model': model,
          'method': 'fields_get',
          'args': [
            [field],
          ],
          'kwargs': {
            'attributes': ['type'],
            if (context != null) 'context': context,
          },
        });
        final desc = res is Map ? res[field] : null;
        _fieldTypes[key] = desc is Map ? desc['type']?.toString() : null;
      } catch (_) {
        // Unknown: let formatted_read_group report its own error.
        return false;
      }
    }
    final type = _fieldTypes[key];
    return type == 'date' || type == 'datetime';
  }
}
