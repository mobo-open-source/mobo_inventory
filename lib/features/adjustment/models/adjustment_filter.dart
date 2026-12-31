/// The filters of the stock count list, and the Odoo domain they stand for.
///
/// The list and its total are both read with [toDomain], so they cannot
/// disagree.
class AdjustmentFilter {
  /// Matches the product's name, reference or barcode. Ignored when
  /// [productId] is set.
  final String searchQuery;
  final int? productId;
  final int? locationId;
  final bool internalLocations;
  final bool transitLocations;

  /// Odoo's own `on_hand` flag: stock in a location of the company.
  final bool onHandFlag;
  final bool quantityPositive;
  final bool inStock;
  final bool negativeStock;

  /// Of [toApply], [countedSet] and [toCount] only the first one set applies,
  /// in that order.
  final bool toApply;
  final bool countedSet;
  final bool toCount;

  final bool conflicts;
  final bool reservedOnly;
  final bool mineOnly;

  /// Bounds on `inventory_date`, the date the count is scheduled for.
  final DateTime? incomingDateStart;
  final DateTime? incomingDateEnd;
  final bool incomingDateToToday;

  const AdjustmentFilter({
    this.searchQuery = '',
    this.productId,
    this.locationId,
    this.internalLocations = true,
    this.transitLocations = true,
    this.onHandFlag = false,
    this.quantityPositive = false,
    this.inStock = false,
    this.negativeStock = false,
    this.toApply = false,
    this.countedSet = false,
    this.toCount = false,
    this.conflicts = false,
    this.reservedOnly = false,
    this.mineOnly = false,
    this.incomingDateStart,
    this.incomingDateEnd,
    this.incomingDateToToday = false,
  });

  /// Builds the `stock.quant` domain. [userId] is the signed-in user, needed
  /// for [mineOnly].
  List<dynamic> toDomain({int? userId}) {
    final usages = [
      if (internalLocations) 'internal',
      if (transitLocations) 'transit',
    ];
    return [
      if (usages.isNotEmpty) ['location_id.usage', 'in', usages],
      if (productId != null)
        ['product_id', '=', productId]
      else if (searchQuery.isNotEmpty)
        ['product_id', 'ilike', searchQuery],
      if (locationId != null) ['location_id', '=', locationId],
      if (quantityPositive || inStock) ['quantity', '>', 0],
      if (negativeStock) ['quantity', '<', 0],
      if (onHandFlag) ['on_hand', '=', true],
      if (toApply) ...[
        ['inventory_quantity_set', '=', true],
        ['inventory_diff_quantity', '!=', 0],
      ] else if (countedSet)
        ['inventory_quantity_set', '=', true]
      else if (toCount)
        ['inventory_quantity_set', '=', false],
      if (conflicts) ['is_outdated', '=', true],
      if (reservedOnly) ['reserved_quantity', '>', 0],
      if (mineOnly && userId != null) ['user_id', '=', userId],
      if (incomingDateStart != null)
        ['inventory_date', '>=', _date(incomingDateStart!)],
      if (incomingDateEnd != null)
        ['inventory_date', '<=', _date(incomingDateEnd!)],
      if (incomingDateToToday) ['inventory_date', '<=', _date(DateTime.now())],
    ];
  }

  /// `inventory_date` is a plain date, so no time zone conversion applies.
  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
