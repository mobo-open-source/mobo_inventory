/// The counts on the dashboard's overview cards, and which cards to show.
class DashboardStats {
  final int totalWarehouses;
  final int totalLocations;
  final int deliveryOrders;
  final int readyToDeliver;
  final int receipts;
  final int readyToReceive;
  final int internalTransfers;
  final int readyToTransfer;

  /// Point of Sale transfers to process.
  ///
  /// Kept apart from [deliveryOrders], as in Odoo's Inventory Overview.
  final int posOrders;

  final int manufacturingOrders;
  final int readyToProduce;
  final int negativeQuants;

  /// False when the user may not read warehouses.
  final bool showWarehouses;

  /// False when the user may not read locations, or when Odoo's "Storage
  /// Locations" setting is off.
  ///
  /// Odoo hides its Locations menu with the setting off.
  final bool showLocations;

  /// False when the user may not read transfers (`stock.picking`).
  ///
  /// The Receipts, Delivery Orders and Internal Transfers cards are then
  /// hidden.
  final bool showPickings;

  /// False when the `mrp` (Manufacturing) module isn't installed or the user
  /// may not read its orders.
  final bool showManufacturing;

  /// False when there is no Point of Sale operation type.
  final bool showPosOrders;

  DashboardStats({
    required this.totalWarehouses,
    required this.totalLocations,
    required this.deliveryOrders,
    required this.readyToDeliver,
    required this.receipts,
    required this.readyToReceive,
    required this.internalTransfers,
    required this.readyToTransfer,
    required this.manufacturingOrders,
    required this.readyToProduce,
    required this.negativeQuants,
    this.posOrders = 0,
    this.showWarehouses = true,
    this.showLocations = true,
    this.showPickings = true,
    this.showManufacturing = true,
    this.showPosOrders = false,
  });

  /// Every count at zero, for use before the first load.
  factory DashboardStats.empty() {
    return DashboardStats(
      totalWarehouses: 0,
      totalLocations: 0,
      deliveryOrders: 0,
      readyToDeliver: 0,
      receipts: 0,
      readyToReceive: 0,
      internalTransfers: 0,
      readyToTransfer: 0,
      manufacturingOrders: 0,
      readyToProduce: 0,
      negativeQuants: 0,
    );
  }
}
