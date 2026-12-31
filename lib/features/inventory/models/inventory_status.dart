/// Whether the Inventory app is installed and open to the current user.
class InventoryStatus {
  final bool isInstalled;
  final bool hasAccess;

  /// Why Inventory is unavailable, worded for the user.
  final String? message;

  const InventoryStatus({
    required this.isInstalled,
    required this.hasAccess,
    this.message,
  });
}
