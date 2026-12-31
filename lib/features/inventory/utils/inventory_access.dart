import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/services/access_rights_service.dart';

/// The inventory screens' view of the user's Odoo access rights.
///
/// Wraps [AccessRightsService], which fails open: an action is allowed until
/// Odoo has said no. Without that service in the widget tree everything is
/// allowed too.
class InventoryAccess {
  const InventoryAccess._(this._service);

  final AccessRightsService? _service;

  /// Reads the rights from [context] and rebuilds the caller when they change.
  ///
  /// Call it from `build`.
  static InventoryAccess watch(BuildContext context) {
    try {
      return InventoryAccess._(context.watch<AccessRightsService>());
    } on ProviderNotFoundException {
      return const InventoryAccess._(null);
    }
  }

  bool _can(String model, String operation) =>
      _service?.can(model, operation) ?? true;

  /// Whether the user may create products.
  bool get canCreateProducts =>
      _can('product.template', 'create') && _can('product.product', 'create');

  /// Whether the user may edit a product's details.
  bool get canEditProducts =>
      _can('product.template', 'write') && _can('product.product', 'write');

  /// Whether the user may archive a product variant.
  bool get canArchiveProducts => _can('product.product', 'write');

  /// Whether the user may record a stock count.
  bool get canCountStock => _can('stock.quant', 'write');

  /// Whether the user may apply a stock count
  /// (`stock.quant.action_apply_inventory`).
  bool get canApplyInventoryAdjustment =>
      _service?.canApplyInventoryAdjustment ?? true;
}
