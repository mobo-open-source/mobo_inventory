import '../../../core/utils/odoo_value.dart';

/// An Odoo stock location (`stock.location`).
class StockLocation {
  final int id;
  final String name;
  final String? completeName;
  final String usage;
  final int? parentId;
  final String? parentName;

  StockLocation({
    required this.id,
    required this.name,
    required this.usage,
    this.completeName,
    this.parentId,
    this.parentName,
  });

  /// Reads a `search_read` row or a [toJson] map.
  ///
  /// The parent may come as an `[id, name]` pair or as a map.
  factory StockLocation.fromJson(Map<String, dynamic> json) {
    int? parentId;
    String? parentName;
    final parent = json['location_id'];
    if (parent is List && parent.length > 1) {
      parentId = parent[0] as int?;
      parentName = parent[1]?.toString();
    } else if (parent is Map) {
      parentId = parent['id'] as int?;
      parentName = (parent['display_name'] ?? parent['name'])?.toString();
    }

    return StockLocation(
      id: json['id'] as int,
      name: (json['name'] ?? '').toString(),
      completeName: odooString(json['complete_name']),
      usage: (json['usage'] ?? 'internal').toString(),
      parentId: parentId,
      parentName: parentName,
    );
  }

  /// The map stored in the cache, in the shape [StockLocation.fromJson] reads.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'complete_name': completeName,
      'usage': usage,
      'location_id': parentId != null ? [parentId, parentName] : null,
    };
  }
}
