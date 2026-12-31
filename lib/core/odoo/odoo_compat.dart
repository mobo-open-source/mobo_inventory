import 'odoo_version.dart';

/// Field names and write rules that differ between Odoo 16, 17, 18, 19 and 20.
class OdooCompat {
  final int major;
  const OdooCompat(this.major);

  /// Returns the rules for the server of the active session.
  ///
  /// Nothing is cached here: [OdooVersion.major] reads the live session on
  /// every call, so switching or adding an account takes effect at once.
  static Future<OdooCompat> current() async =>
      OdooCompat(await OdooVersion.major());

  /// Odoo 19 removed `mobile` from `res.partner`, merging it into `phone`.
  bool get hasMobileField => major < 19;

  /// Whether `phone` can be written on the user's own `res.users` record.
  ///
  /// `res.users.write` bypasses access rights only when every key of the write
  /// is in `SELF_WRITEABLE_FIELDS`. Odoo 19 added `phone` to that list. Odoo 16
  /// to 18 must write the number on `res.partner`, which needs
  /// `base.group_partner_manager`.
  bool get userPhoneIsSelfWritable => major >= 19;

  /// Odoo 19 removed `name` from `stock.move`.
  bool get stockMoveHasName => major < 19;

  /// Odoo 20 renamed `stock.move.product_uom` to `uom_id`; reading or writing
  /// the old name fails the whole call with "Invalid field".
  String get stockMoveUomField => major >= 20 ? 'uom_id' : 'product_uom';

  /// Odoo 20 renamed `mrp.production.product_uom_id` to `uom_id`.
  String get mrpProductionUomField => major >= 20 ? 'uom_id' : 'product_uom_id';

  /// Odoo 19 removed `stock.picking.move_ids_without_package`; `move_ids` holds
  /// the same moves there.
  String get pickingMoveIdsField =>
      major >= 19 ? 'move_ids' : 'move_ids_without_package';

  /// Odoo 19 removed `stock.picking.date`. From then on transfers are grouped
  /// and sorted by `scheduled_date`.
  bool get pickingHasDateField => major < 19;

  /// Whether `read_group` still returns the dict rows the app reads.
  ///
  /// Odoo 20 gave `read_group` a new signature (`domain, groupby, aggregates`)
  /// and tuple results. `formatted_read_group`, available from 19 on, returns
  /// dict rows.
  bool get hasLegacyReadGroup => major < 20;

  /// Context that lets a transfer with a zero-quantity line be confirmed.
  ///
  /// Odoo 20 asks about such a line through a wizard first; this key skips the
  /// question. Earlier releases never ask.
  Map<String, dynamic> get confirmPickingContext =>
      major >= 20 ? const {'skip_zero_demand_check': true} : const {};

  /// Odoo 17 merged `stock.move.quantity_done` and the reserved quantity into
  /// one `quantity` field, which is what `button_validate` moves.
  String get stockMoveQuantityField =>
      major >= 17 ? 'quantity' : 'quantity_done';

  /// Odoo 17 added `stock.move.picked`; a move with a quantity but not picked
  /// is left for a backorder.
  bool get stockMoveHasPicked => major >= 17;

  /// The field that holds a quantity typed over a reordering rule's computed
  /// quantity to order.
  ///
  /// Odoo 18 added `qty_to_order_manual`. Before that, `qty_to_order` itself is
  /// stored and writable.
  String get orderpointManualQtyField =>
      major >= 18 ? 'qty_to_order_manual' : 'qty_to_order';

  /// The done quantity of a `stock.move.line`.
  String get moveLineQuantityField => major >= 17 ? 'quantity' : 'qty_done';

  /// Odoo 20 replaced `SELF_WRITEABLE_FIELDS` with `user_writeable=True` on
  /// each field, and `action_id` is no longer one of them.
  Set<String> get userSelfWritableFields => {
    'signature',
    if (major < 20) 'action_id',
    'company_id',
    'email',
    'name',
    'image_1920',
    'lang',
    'tz',
    if (userPhoneIsSelfWritable) 'phone',
  };

  /// Whether the server is outside the range of releases the app supports.
  bool get isUntested =>
      major < OdooVersion.minSupported || major > OdooVersion.maxSupported;

  @override
  String toString() => 'OdooCompat(major: $major)';
}
