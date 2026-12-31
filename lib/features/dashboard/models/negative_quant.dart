import '../../../core/utils/odoo_value.dart';

/// A stock line below zero: one product in one location.
class NegativeQuant {
  final int id;
  final String productName;
  final String locationName;
  final double quantity;

  NegativeQuant({
    required this.id,
    required this.productName,
    required this.locationName,
    required this.quantity,
  });

  /// Reads a `stock.quant` row.
  factory NegativeQuant.fromMap(Map<String, dynamic> data) {
    final prod = data['product_id'];
    final loc = data['location_id'];
    String nameFromRel(dynamic rel) {
      if (rel is List && rel.length >= 2) return rel[1].toString();
      return odooString(rel) ?? '';
    }

    return NegativeQuant(
      id: (data['id'] as int),
      productName: nameFromRel(prod),
      locationName: nameFromRel(loc),
      quantity: ((data['quantity'] ?? 0) as num).toDouble(),
    );
  }

  /// The fields Odoo merges quants on (`stock.quant._merge_quants`): one
  /// Physical Inventory line per combination.
  static const List<String> mergeKey = [
    'product_id',
    'location_id',
    'lot_id',
    'package_id',
    'owner_id',
  ];

  /// Sums quant rows into Physical Inventory lines and keeps those below zero,
  /// most negative first.
  ///
  /// Each row needs `id`, `quantity` and the [mergeKey] fields. Odoo may hold
  /// one line's stock in several quants, for example after two moves at the
  /// same moment, and merges them only when Physical Inventory is opened or the
  /// scheduler runs. A single quant can therefore differ from the total Odoo
  /// shows.
  static List<NegativeQuant> sumNegativeLines(
    List<Map<String, dynamic>> quants,
  ) {
    final firsts = <String, NegativeQuant>{};
    final totals = <String, double>{};
    for (final row in quants) {
      final quant = NegativeQuant.fromMap(row);
      final key = mergeKey.map((f) => _relId(row[f])).join('|');
      final first = firsts[key];
      // Odoo keeps the oldest quant of a merge.
      if (first == null || quant.id < first.id) firsts[key] = quant;
      totals[key] = (totals[key] ?? 0) + quant.quantity;
    }

    final lines = <NegativeQuant>[];
    totals.forEach((key, total) {
      // Float sums carry noise (0.1 + 0.2); Odoo stores exact decimals.
      final quantity = (total * 1e6).round() / 1e6;
      if (quantity >= 0) return;
      final first = firsts[key]!;
      lines.add(
        NegativeQuant(
          id: first.id,
          productName: first.productName,
          locationName: first.locationName,
          quantity: quantity,
        ),
      );
    });
    return lines..sort(
      (a, b) => a.quantity != b.quantity
          ? a.quantity.compareTo(b.quantity)
          : a.id.compareTo(b.id),
    );
  }

  /// A many2one's id, or 0 when it's empty (`false`).
  static int _relId(dynamic rel) =>
      rel is List && rel.isNotEmpty && rel.first is int ? rel.first as int : 0;
}
