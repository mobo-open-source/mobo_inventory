import '../../../core/exceptions/inventory_exceptions.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../models/adjustment_filter.dart';
import '../models/inventory_adjustment_model.dart';

/// Reads, records, applies and creates stock counts (`stock.quant`) in Odoo.
///
/// Quant calls carry the `inventory_mode` context, as Odoo's Physical Inventory
/// screen does.
class AdjustmentService {
  static const Map<String, dynamic> _inventoryContext = {
    'inventory_mode': true,
    'no_at_date': true,
  };

  /// Loads one page of the stock lines matching [filter].
  Future<List<InventoryAdjustment>> fetchAdjustments(
    AdjustmentFilter filter, {
    int offset = 0,
    int limit = 20,
  }) async {
    final rows = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.quant',
      'method': 'search_read',
      'args': [await _domainOf(filter)],
      'kwargs': {
        'fields': const [
          'product_id',
          'product_categ_id',
          'location_id',
          'company_id',
          'lot_id',
          'quantity',
          'inventory_quantity',
          'inventory_quantity_set',
          'inventory_date',
          'user_id',
        ],
        'offset': offset,
        'limit': limit,
        'order':
            'location_id ASC, inventory_date ASC, product_id ASC, package_id ASC, lot_id ASC, owner_id ASC, id ASC',
        'context': _inventoryContext,
      },
    });
    if (rows is! List) return [];
    return rows
        .map(
          (row) => InventoryAdjustment.fromJson(
            Map<String, dynamic>.from(row as Map),
          ),
        )
        .toList();
  }

  /// Counts the stock lines matching [filter].
  Future<int> getAdjustmentCount(AdjustmentFilter filter) async {
    final count = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.quant',
      'method': 'search_count',
      'args': [await _domainOf(filter)],
      'kwargs': {'context': _inventoryContext},
    });
    return count is int ? count : 0;
  }

  Future<List<dynamic>> _domainOf(AdjustmentFilter filter) async {
    final session = filter.mineOnly
        ? await OdooSessionManager.getCurrentSession()
        : null;
    return filter.toDomain(userId: session?.userId);
  }

  /// Records [countedQuantity] as the count of [quantId] without applying it.
  ///
  /// The stock itself only changes once [applyAdjustment] runs.
  Future<bool> updateInventoryQuantity({
    required int quantId,
    required double countedQuantity,
  }) async {
    await OdooSessionManager.callKwWithCompany({
      'model': 'stock.quant',
      'method': 'write',
      'args': [
        [quantId],
        {'inventory_quantity': countedQuantity, 'inventory_quantity_set': true},
      ],
      'kwargs': {'context': _inventoryContext},
    });

    return true;
  }

  /// Applies the recorded count of [quantId], so that the stock matches it.
  ///
  /// Throws a [ValidationException] when the count is not applied because Odoo
  /// asks something first, or because a serial number is already assigned, and
  /// an [OdooApiException] for any other failure.
  Future<bool> applyAdjustment(int quantId) async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'stock.quant',
        'method': 'action_apply_inventory',
        'args': [
          [quantId],
        ],
        'kwargs': {'context': _inventoryContext},
      });

      // A window action means Odoo opened a wizard instead of applying.
      if (result is Map && result['type'] == 'ir.actions.act_window') {
        throw ValidationException(
          'Inventory adjustment not applied',
          _wizardMessage(result),
          details: {'quant_id': quantId, 'wizard': result['res_model']},
        );
      }

      return true;
    } on ValidationException {
      rethrow;
    } catch (e) {
      final raw = e.toString();

      final isValidation = raw.contains('odoo.exceptions.ValidationError');
      final mentionsSerial = raw.toLowerCase().contains('serial number');
      if (isValidation && mentionsSerial) {
        String? product;
        String? serial;
        final reg = RegExp(
          r'Product:\s*([^,\n]+),\s*Serial Number:\s*([^\n]+)',
        );
        final matches = reg.allMatches(raw).toList();
        for (final m in matches) {
          final p = m.group(1)?.trim();
          final s = m.group(2)?.trim();
          final looksHuman =
              (p != null && !p.contains('%(')) &&
              (s != null && !s.contains('%('));
          if (looksHuman) {
            product = p;
            serial = s;
            break;
          }
        }

        final userMsg = serial != null && product != null
            ? 'The serial number $serial for product "$product" is already assigned. Select a different lot/serial, undo the counted serial, or resolve the duplicate in Odoo.'
            : 'The serial number you entered is already assigned. Select a different lot/serial, undo the counted serial, or resolve the duplicate in Odoo.';

        throw ValidationException(
          'Serial number already assigned',
          userMsg,
          details: {
            if (product != null) 'product': product,
            if (serial != null) 'serial_number': serial,
            'quant_id': quantId,
          },
        );
      }

      throw OdooApiException(
        'Failed to apply adjustment',
        500,
        details: {'error': raw, 'quant_id': quantId},
      );
    }
  }

  /// Explains why Odoo opened the wizard in [action] and what to do about it.
  static String _wizardMessage(Map<dynamic, dynamic> action) {
    switch (action['res_model']) {
      case 'stock.inventory.conflict':
        return 'The stock of this product changed after it was counted, so the count was not applied. Refresh the list, count it again and apply.';
      case 'stock.track.confirmation':
        return 'This product is tracked by lot or serial number, so the count was not applied. Add the lot or serial number in Odoo first.';
      default:
        final name = action['name']?.toString() ?? '';
        return 'Odoo needs another confirmation${name.isEmpty ? '' : ' ($name)'}, so the count was not applied. Finish it in Odoo.';
    }
  }

  /// Creates a counted quant for a product that has no stock line yet.
  ///
  /// The quant has no lot or serial number. Returns its id, or null when Odoo
  /// returns no record. Throws a [ValidationException] when the product is not
  /// storable.
  Future<int?> createInventoryLine({
    required int productId,
    required int locationId,
    required double countedQuantity,
    DateTime? inventoryDate,
  }) async {
    try {
      final dateStr = inventoryDate != null
          ? "${inventoryDate.year}-${inventoryDate.month.toString().padLeft(2, '0')}-${inventoryDate.day.toString().padLeft(2, '0')}"
          : null;

      // In inventory mode Odoo refuses a create with any field it does not
      // expect, so only these are sent.
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'stock.quant',
        'method': 'create',
        'args': [
          {
            'product_id': productId,
            'location_id': locationId,
            'inventory_quantity': countedQuantity,
            if (dateStr != null) 'inventory_date': dateStr,
          },
        ],
        'kwargs': {'context': _inventoryContext},
      });

      final id = result is List && result.isNotEmpty ? result.first : result;
      return id is int ? id : null;
    } catch (e) {
      final errorStr = e.toString();
      if (errorStr.contains('ValidationError') &&
          errorStr.contains(
            'Quants cannot be created for consumables or services',
          )) {
        throw ValidationException(
          'Invalid product type',
          'Inventory adjustments can only be created for storable products. This product is a consumable or service type and cannot have inventory counted.',
          details: {'product_id': productId, 'location_id': locationId},
        );
      }

      rethrow;
    }
  }

  /// Loads up to 100 internal locations, ordered by their full name.
  Future<List<Map<String, dynamic>>> fetchLocations() async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.location',
      'method': 'search_read',
      'args': [
        [
          ['usage', '=', 'internal'],
        ],
      ],
      'kwargs': {
        'fields': ['id', 'name', 'complete_name'],
        'limit': 100,
        'order': 'complete_name asc',
      },
    });

    if (result is List) {
      return result.cast<Map<String, dynamic>>();
    }

    return [];
  }
}
