import '../../../core/utils/base64_utils.dart';

/// A product with its stock quantities: a single variant or a template row.
class InventoryProduct {
  final int id;
  final String name;
  final String displayname;
  final String? defaultCode;
  final String? barcode;
  final double qtyOnHand;
  final double qtyIncoming;
  final double qtyOutgoing;

  /// The forecasted quantity (`virtual_available`), not the stock on hand.
  final double qtyAvailable;

  /// On hand minus reserved (`free_qty`).
  final double freeQty;
  final double avgCost;
  final double totalValue;

  /// Sales price: a variant's `lst_price`, which includes its extras, or a
  /// template's `list_price`.
  final double listPrice;
  final List? uomId;
  final List? categId;
  final String? imageSmall;

  /// The `product.template` this row stands for; null for a single variant.
  ///
  /// The product list shows templates, as Odoo's Products menu does.
  final int? templateId;

  /// How many active variants a template row has.
  ///
  /// [id] is the first of them, or 0 when there is none (an archived template).
  final int variantCount;

  InventoryProduct({
    required this.id,
    required this.name,
    required this.displayname,
    this.defaultCode,
    this.barcode,
    required this.qtyOnHand,
    required this.qtyIncoming,
    required this.qtyOutgoing,
    required this.qtyAvailable,
    required this.freeQty,
    required this.avgCost,
    required this.totalValue,
    this.listPrice = 0.0,
    this.uomId,
    this.categId,
    this.imageSmall,
    this.templateId,
    this.variantCount = 1,
  });

  /// Reads a `product.template` row.
  ///
  /// [freeQty] is summed from its variants, as `free_qty` is not a template
  /// field.
  factory InventoryProduct.fromTemplateJson(
    Map<String, dynamic> json, {
    double freeQty = 0,
  }) {
    final variant = json['product_variant_id'];
    final p = InventoryProduct.fromJson({
      ...json,
      'id': variant is List && variant.isNotEmpty ? variant.first : 0,
      'free_qty': freeQty,
    });
    return InventoryProduct(
      id: p.id,
      name: p.name,
      displayname: p.displayname,
      defaultCode: p.defaultCode,
      barcode: p.barcode,
      qtyOnHand: p.qtyOnHand,
      qtyIncoming: p.qtyIncoming,
      qtyOutgoing: p.qtyOutgoing,
      qtyAvailable: p.qtyAvailable,
      freeQty: p.freeQty,
      avgCost: p.avgCost,
      totalValue: p.totalValue,
      listPrice: p.listPrice,
      uomId: p.uomId,
      categId: p.categId,
      imageSmall: p.imageSmall,
      templateId: json['id'] is int ? json['id'] as int : null,
      variantCount: (json['product_variant_count'] as num?)?.toInt() ?? 0,
    );
  }

  /// Reads a `product.product` row; any empty field may be `false`.
  ///
  /// Without a `total_value`, the value is the on-hand quantity times the cost.
  factory InventoryProduct.fromJson(Map<String, dynamic> json) {
    String? safeString(dynamic value) {
      if (value == null || value == false) return null;
      return value.toString();
    }

    String? safeBinary(dynamic value) {
      final b64 = odooBinaryToBase64(value);
      return b64.isEmpty ? null : b64;
    }

    List<dynamic>? parseM2O(dynamic value) {
      if (value == null || value == false) return null;
      if (value is List) return value;
      if (value is Map) {
        final id = value['id'];
        final name = value['display_name'] ?? value['name'];
        return [id, if (name != null) name.toString()];
      }
      return null;
    }

    String resolveDisplayName(Map<String, dynamic> j) {
      final raw = j.containsKey('display_name')
          ? j['display_name']
          : (j.containsKey('displayname') ? j['displayname'] : j['name']);

      if (raw == null || raw == false) return '';
      if (raw is List && raw.length > 1) return raw[1]?.toString() ?? '';
      if (raw is Map) {
        final dn = raw['display_name'] ?? raw['name'];
        return dn?.toString() ?? '';
      }
      return raw.toString();
    }

    double asDouble(dynamic v) {
      if (v == null || v == false) return 0.0;
      if (v is num) return v.toDouble();
      final s = v.toString();
      return double.tryParse(s) ?? 0.0;
    }

    final qtyAvailableOnHand = asDouble(json['qty_available']);
    final stdPrice = asDouble(json['standard_price'] ?? json['avg_cost']);
    final computedTotalValue = asDouble(
      json['total_value'] ?? (qtyAvailableOnHand * stdPrice),
    );

    return InventoryProduct(
      id: (json['id'] is int)
          ? json['id'] as int
          : int.tryParse('${json['id']}') ?? 0,
      name: safeString(json['name']) ?? '',
      displayname: resolveDisplayName(json),
      defaultCode: safeString(json['default_code']),
      barcode: safeString(json['barcode']),
      qtyOnHand: qtyAvailableOnHand,
      qtyIncoming: asDouble(json['incoming_qty']),
      qtyOutgoing: asDouble(json['outgoing_qty']),
      qtyAvailable: asDouble(
        json['virtual_available'] ?? json['qty_available'],
      ),
      freeQty: asDouble(json['free_qty']),
      avgCost: stdPrice,
      totalValue: computedTotalValue,
      listPrice: asDouble(json['lst_price'] ?? json['list_price']),
      uomId: parseM2O(json['uom_id']),
      categId: parseM2O(json['categ_id']),
      imageSmall: safeBinary(json['image_128']),
    );
  }

  String get categoryName =>
      categId != null && categId!.length > 1 ? categId![1].toString() : '';

  String get uomName =>
      uomId != null && uomId!.length > 1 ? uomId![1].toString() : 'Units';

  /// An id that is unique within a list; [id] is 0 for every archived template.
  int get listId => templateId ?? id;

  /// Whether an action on this row can go straight to [id].
  ///
  /// True for a variant, or a template with exactly one active variant.
  /// Otherwise the user picks one.
  bool get hasSingleVariant =>
      templateId == null || (variantCount == 1 && id != 0);
}
