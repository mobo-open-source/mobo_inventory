import '../../../core/exceptions/app_exceptions.dart';
import '../../../core/odoo/odoo_compat.dart';
import '../../../core/odoo/odoo_datetime.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../models/transfer_model.dart';
import '../utils/transfer_state_helper.dart';
import '../../../core/odoo/odoo_read_group.dart';

/// One group of a server-side group-by: a readable [label], how many
/// transfers it holds, and the Odoo [domain] that selects exactly them.
class TransferGroup {
  final String label;
  final int count;
  final List<dynamic> domain;

  const TransferGroup({
    required this.label,
    required this.count,
    required this.domain,
  });
}

/// Service for interacting with Odoo's `stock.picking` and `stock.move` models.
class TransferService {
  /// Checks whether an active internal operation type exists.
  ///
  /// Returns null when there is one, or when the lookup itself fails, and
  /// otherwise a message telling the user what to enable.
  ///
  /// Odoo archives the "Internal Transfers" type while the warehouse's
  /// "Storage Locations" setting is off, so a missing type and an archived
  /// one have the same cause and get the same message.
  Future<String?> checkInternalOperationTypeStatus() async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'stock.picking.type',
        'method': 'search_read',
        'args': [
          [
            ['code', '=', 'internal'],
          ],
        ],
        'kwargs': {
          'fields': ['id', 'active'],
          'context': {'active_test': false},
        },
      });

      final list = (result as List).cast<Map<String, dynamic>>();
      final hasActive = list.any((r) => r['active'] == true);
      if (!hasActive) {
        return 'Internal transfers require the "Storage Locations" setting '
            'to be enabled. Go to Inventory > Configuration > Settings and '
            'turn on Storage Locations to access internal transfers.';
      }

      return null;
    } catch (e) {
      // The list fetch that follows reports its own error.
      return null;
    }
  }

  /// Fetches one page of the internal transfers that match the filters.
  ///
  /// A [domainOverride], such as a [TransferGroup.domain], replaces them all.
  Future<List<InternalTransfer>> fetchTransfers({
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
    int limit = 50,
    int offset = 0,
    List<dynamic>? domainOverride,
  }) async {
    List<dynamic> domain = [
      ['picking_type_code', '=', 'internal'],
    ];
    if (domainOverride != null) domain = List<dynamic>.from(domainOverride);

    if (domainOverride == null && states != null && states.isNotEmpty) {
      if (states.length == 1) {
        domain.add(['state', '=', states.first]);
      } else {
        for (int i = 0; i < states.length - 1; i++) {
          domain.add('|');
        }
        for (final state in states) {
          domain.add(['state', '=', state]);
        }
      }
    }

    if (domainOverride == null) {
      domain.addAll(
        odooDayRangeDomain('scheduled_date', start: startDate, end: endDate),
      );
    }

    if (domainOverride == null &&
        searchQuery != null &&
        searchQuery.isNotEmpty) {
      domain.add('|');
      domain.add(['name', 'ilike', searchQuery]);
      domain.add(['origin', 'ilike', searchQuery]);
    }

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.picking',
      'method': 'search_read',
      'args': [domain],
      'kwargs': {
        'fields': [
          'id',
          'name',
          'picking_type_id',
          'location_id',
          'location_dest_id',
          'scheduled_date',
          'date_done',
          'state',
          'origin',
          'user_id',
        ],
        'limit': limit,
        'offset': offset,
        'order': 'scheduled_date desc, id desc',
      },
    });

    if (result is List) {
      return result.map((json) => InternalTransfer.fromJson(json)).toList();
    }

    return [];
  }

  /// Counts the internal transfers that match the filters, or returns 0 when
  /// the request fails.
  Future<int> getTransferCount({
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    try {
      List<dynamic> domain = [
        ['picking_type_code', '=', 'internal'],
      ];

      if (states != null && states.isNotEmpty) {
        if (states.length == 1) {
          domain.add(['state', '=', states.first]);
        } else {
          for (int i = 0; i < states.length - 1; i++) {
            domain.add('|');
          }
          for (final state in states) {
            domain.add(['state', '=', state]);
          }
        }
      }

      domain.addAll(
        odooDayRangeDomain('scheduled_date', start: startDate, end: endDate),
      );

      if (searchQuery != null && searchQuery.isNotEmpty) {
        domain.add('|');
        domain.add(['name', 'ilike', searchQuery]);
        domain.add(['origin', 'ilike', searchQuery]);
      }

      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'stock.picking',
        'method': 'search_count',
        'args': [domain],
        'kwargs': {},
      });

      final count = result as int? ?? 0;
      return count;
    } catch (e) {
      return 0;
    }
  }

  /// Reads a transfer with its moves, or null when it does not exist.
  ///
  /// A move without a unit price gets its product's sales price.
  Future<InternalTransfer?> fetchTransferDetails(int transferId) async {
    final moveIdsField = (await OdooCompat.current()).pickingMoveIdsField;

    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'stock.picking',
      'method': 'read',
      'args': [
        [transferId],
        [
          'id',
          'name',
          'picking_type_id',
          'location_id',
          'location_dest_id',
          'scheduled_date',
          'date_done',
          'state',
          'origin',
          'user_id',
          moveIdsField,
        ],
      ],
      'kwargs': {},
    });

    if (result is List && result.isNotEmpty) {
      final transferData = result.first as Map<String, dynamic>;

      final moveIds = transferData[moveIdsField];
      List<TransferLine> moveLines = [];

      if (moveIds is List && moveIds.isNotEmpty) {
        final compat = await OdooCompat.current();
        final movesResult = await OdooSessionManager.callKwWithCompany({
          'model': 'stock.move',
          'method': 'read',
          'args': [
            moveIds,
            [
              'id',
              'product_id',
              'product_uom_qty',
              compat.stockMoveUomField,
              'price_unit',
            ],
          ],
          'kwargs': {},
        });

        if (movesResult is List) {
          final List<Map<String, dynamic>> moves = movesResult
              .map((m) => Map<String, dynamic>.from(m))
              .toList();

          for (var move in moves) {
            final price = (move['price_unit'] as num?)?.toDouble() ?? 0.0;
            if (price == 0) {
              try {
                final productId = _extractId(move['product_id']);
                if (productId != null) {
                  final productData =
                      await OdooSessionManager.callKwWithCompany({
                        'model': 'product.product',
                        'method': 'read',
                        'args': [
                          [productId],
                          ['list_price'],
                        ],
                        'kwargs': {},
                      });
                  if (productData is List && productData.isNotEmpty) {
                    move['price_unit'] =
                        (productData.first['list_price'] as num?)?.toDouble() ??
                        0.0;
                  }
                }
              } catch (_) {
                // The line is shown without a price.
              }
            }
          }

          moveLines = moves.map((json) => TransferLine.fromJson(json)).toList();
        }
      }

      return InternalTransfer.fromJson(
        transferData,
      ).copyWith(moveLines: moveLines);
    }

    return null;
  }

  /// Groups the internal transfers that match the filters by [groupByField].
  ///
  /// [groupByField] is a key [groupField] understands. Returns an empty list
  /// when the request fails.
  Future<List<TransferGroup>> fetchGroupSummary({
    required String groupByField,
    String? searchQuery,
    List<String>? states,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    try {
      List<dynamic> domain = [
        ['picking_type_code', '=', 'internal'],
      ];

      if (states != null && states.isNotEmpty) {
        if (states.length == 1) {
          domain.add(['state', '=', states.first]);
        } else {
          for (int i = 0; i < states.length - 1; i++) {
            domain.add('|');
          }
          for (final state in states) {
            domain.add(['state', '=', state]);
          }
        }
      }

      domain.addAll(
        odooDayRangeDomain('scheduled_date', start: startDate, end: endDate),
      );

      if (searchQuery != null && searchQuery.isNotEmpty) {
        domain.add('|');
        domain.add(['name', 'ilike', searchQuery]);
        domain.add(['origin', 'ilike', searchQuery]);
      }

      final field = groupField(groupByField);

      final result = await OdooReadGroup.counts(
        model: 'stock.picking',
        domain: domain,
        groupBy: field,
      );

      final groups = <TransferGroup>[];

      for (final group in result) {
        final rawDomain = group['__domain'];
        groups.add(
          TransferGroup(
            label: _groupLabel(group[field], groupByField),
            count: (group['__count'] as num?)?.toInt() ?? 0,
            // Odoo's own domain for this group: the filters above plus
            // this group's value, so its rows are exactly its count.
            domain: rawDomain is List
                ? List<dynamic>.from(rawDomain)
                : [
                    ...domain,
                    [field, '=', group[field] ?? false],
                  ],
          ),
        );
      }

      return groups;
    } catch (e) {
      return [];
    }
  }

  /// The granularities Odoo can bucket a date group by.
  static const dateUnits = ['year', 'quarter', 'month', 'week', 'day'];

  /// Returns the unit of a date group-by (`date:week` → `week`).
  ///
  /// Falls back to `day` when none is given or it is not one of [dateUnits].
  static String dateUnitOf(String groupBy) {
    final unit = groupBy.contains(':') ? groupBy.split(':').last : '';
    return dateUnits.contains(unit) ? unit : 'day';
  }

  /// Returns the `read_group` field behind a group-by key.
  ///
  /// `date` and `date:<unit>` group by the scheduled date, the date every row
  /// shows. The picking's own `date` field is its creation date and does not
  /// exist from Odoo 19.
  static String groupField(String groupBy) =>
      groupBy == 'date' || groupBy.startsWith('date:')
      ? 'scheduled_date:${dateUnitOf(groupBy)}'
      : groupBy;

  /// Returns the name a group is shown under.
  ///
  /// Odoo returns selection fields as their raw key (priority `'1'`, state
  /// `'assigned'`), so those are translated here.
  String _groupLabel(dynamic value, String groupByField) {
    final isDate = groupByField == 'date' || groupByField.startsWith('date:');
    if (value == null || value == false) {
      if (isDate) return 'No Date';
      switch (groupByField) {
        case 'priority':
          return 'Normal';
        default:
          return 'Not Set';
      }
    }
    if (value is List && value.length > 1) {
      return value[1].toString();
    }
    switch (groupByField) {
      case 'priority':
        return value.toString() == '1' ? 'Urgent' : 'Normal';
      case 'state':
        return TransferStateHelper.getStateLabel(value.toString());
    }
    return value.toString();
  }

  /// Returns the id in a many2one value: an `[id, name]` pair, the string form
  /// of one, or a plain id.
  dynamic _extractId(dynamic value) {
    if (value == null) return null;

    if (value is List && value.isNotEmpty) {
      return value[0];
    }

    if (value is String && value.startsWith('[')) {
      try {
        final match = RegExp(r'\[(\d+)').firstMatch(value);
        if (match != null) {
          return int.parse(match.group(1)!);
        }
      } catch (_) {
        // Not an id.
      }
    }

    return value;
  }

  /// Reads the company of a location, or null when it has none.
  ///
  /// Sent without the company context, so a location outside the active
  /// company is found too. Callers need it to build `allowed_company_ids`.
  Future<int?> fetchLocationCompanyId(int? locationId) async {
    if (locationId == null) return null;
    try {
      final res = await OdooSessionManager.safeCallKwWithoutCompany({
        'model': 'stock.location',
        'method': 'read',
        'args': [
          [locationId],
          ['company_id'],
        ],
        'kwargs': {},
      });
      if (res is List && res.isNotEmpty) {
        final cmp = Map<String, dynamic>.from(res.first)['company_id'];
        if (cmp is int) return cmp;
        if (cmp is List && cmp.isNotEmpty) return cmp.first as int?;
      }
    } catch (_) {}
    return null;
  }

  /// Builds the x2many commands that turn [original] into [lines].
  ///
  /// A line keeps its move through its `id`: a changed quantity or price is
  /// written, an unchanged line sends nothing, a line without an `id` is
  /// created with [newMoveVals], and a move no longer listed is deleted.
  static List<List<dynamic>> moveCommands({
    required List<TransferLine> original,
    required List<Map<String, dynamic>> lines,
    required Map<String, dynamic> Function(Map<String, dynamic> line)
    newMoveVals,
  }) {
    final byId = {
      for (final line in original)
        if (line.id != null) line.id!: line,
    };
    final keptIds = <int>{};
    final commands = <List<dynamic>>[];

    for (final line in lines) {
      final id = line['id'];
      final before = id is int ? byId[id] : null;
      if (before == null) {
        commands.add([0, 0, newMoveVals(line)]);
        continue;
      }
      keptIds.add(before.id!);

      final quantity = (line['quantity'] as num?)?.toDouble();
      final price = (line['unit_price'] as num?)?.toDouble();
      final vals = <String, dynamic>{
        if (quantity != null && quantity != before.quantity)
          'product_uom_qty': quantity,
        if (price != null && price != before.unitPrice) 'price_unit': price,
      };
      if (vals.isNotEmpty) commands.add([1, before.id, vals]);
    }

    for (final id in byId.keys) {
      if (!keptIds.contains(id)) commands.add([2, id, 0]);
    }
    return commands;
  }

  /// Saves an edited transfer in a single write, so either every change is
  /// applied or none is.
  ///
  /// [original] is the transfer as it was read from the server. Only what
  /// differs from it is sent, which keeps the reservations and links of the
  /// lines the user did not touch.
  Future<bool> updateInternalTransfer({
    required InternalTransfer original,
    int? locationId,
    int? locationDestId,
    DateTime? scheduledDate,
    required List<Map<String, dynamic>> moveLines,
  }) async {
    final transferId = original.id!;

    int? pickingCompanyId;
    try {
      final readRes = await OdooSessionManager.safeCallKwWithoutCompany({
        'model': 'stock.picking',
        'method': 'read',
        'args': [
          [transferId],
          ['company_id'],
        ],
        'kwargs': {},
      });
      if (readRes is List && readRes.isNotEmpty) {
        final company = (readRes.first as Map)['company_id'];
        final id = company is List && company.isNotEmpty
            ? company.first
            : company;
        if (id is int) pickingCompanyId = id;
      }
    } catch (_) {
      // The write below still runs in the selected company.
    }

    final srcCompanyId = await fetchLocationCompanyId(locationId);
    final dstCompanyId = await fetchLocationCompanyId(locationDestId);
    final allowed = <int>{
      if (pickingCompanyId != null) pickingCompanyId,
      if (srcCompanyId != null) srcCompanyId,
      if (dstCompanyId != null) dstCompanyId,
    }.toList();

    final compat = await OdooCompat.current();
    final sourceId = locationId ?? original.locationId;
    final destId = locationDestId ?? original.locationDestId;

    // Odoo computes scheduled_date from the moves' `date`, so a new move must
    // carry it or the transfer is rescheduled to now.
    final moveDate = scheduledDate != null
        ? formatOdooDateTime(scheduledDate)
        : original.scheduledDate;

    final commands = moveCommands(
      original: original.moveLines,
      lines: moveLines,
      newMoveVals: (line) => {
        'product_id': _extractId(line['product_id']),
        'product_uom_qty': line['quantity'],
        compat.stockMoveUomField: _extractId(line['product_uom']),
        'location_id': sourceId,
        'location_dest_id': destId,
        'price_unit': (line['unit_price'] as num?)?.toDouble() ?? 0.0,
        if (moveDate != null) 'date': moveDate,
        // Makes Odoo confirm a line added to a transfer that is already
        // confirmed. Without it the line stays in draft.
        if (original.state != 'draft') 'additional': true,
        if (compat.stockMoveHasName)
          'name': line['product_name'] ?? 'Internal Transfer',
      },
    );

    final vals = <String, dynamic>{
      if (locationId != null && locationId != original.locationId)
        'location_id': locationId,
      if (locationDestId != null && locationDestId != original.locationDestId)
        'location_dest_id': locationDestId,
      if (scheduledDate != null &&
          scheduledDate != parseOdooDateTime(original.scheduledDate))
        'scheduled_date': formatOdooDateTime(scheduledDate),
      if (commands.isNotEmpty) 'move_ids': commands,
    };
    if (vals.isEmpty) return true;

    final result = await OdooSessionManager.callKwWithCompany(
      {
        'model': 'stock.picking',
        'method': 'write',
        'args': [
          [transferId],
          vals,
        ],
        'kwargs': {'context': compat.confirmPickingContext},
      },
      companyId: pickingCompanyId,
      allowedCompanyIds: allowed,
    );
    return result == true;
  }

  /// Cancels a transfer, in the company it belongs to.
  Future<bool> cancelInternalTransfer(int transferId) async {
    final readRes = await OdooSessionManager.safeCallKwWithoutCompany({
      'model': 'stock.picking',
      'method': 'read',
      'args': [
        [transferId],
        ['company_id'],
      ],
      'kwargs': {},
    });
    int? companyId;
    if (readRes is List && readRes.isNotEmpty) {
      final item = Map<String, dynamic>.from(readRes.first);
      final cmp = item['company_id'];
      if (cmp is int) {
        companyId = cmp;
      } else if (cmp is List && cmp.isNotEmpty) {
        final first = cmp.first;
        if (first is int) companyId = first;
      }
    }

    final allowed = companyId != null ? [companyId] : <int>[];

    await OdooSessionManager.callKwWithCompany(
      {
        'model': 'stock.picking',
        'method': 'action_cancel',
        'args': [
          [transferId],
        ],
        'kwargs': {},
      },
      companyId: companyId,
      allowedCompanyIds: allowed,
    );

    return true;
  }

  /// Confirms a draft transfer, in the company it belongs to.
  Future<bool> markAsTodo(int transferId) async {
    final readRes = await OdooSessionManager.safeCallKwWithoutCompany({
      'model': 'stock.picking',
      'method': 'read',
      'args': [
        [transferId],
        ['company_id'],
      ],
      'kwargs': {},
    });

    int? pickingCompanyId;
    if (readRes is List && readRes.isNotEmpty) {
      final item = Map<String, dynamic>.from(readRes.first);
      final company = item['company_id'];
      if (company is int) {
        pickingCompanyId = company;
      } else if (company is List && company.isNotEmpty) {
        final first = company.first;
        if (first is int) pickingCompanyId = first;
      }
    }

    final singleAllowed = pickingCompanyId != null
        ? [pickingCompanyId]
        : <int>[];

    await OdooSessionManager.callKwWithCompany(
      {
        'model': 'stock.picking',
        'method': 'action_confirm',
        'args': [
          [transferId],
        ],
        'kwargs': {
          'context': (await OdooCompat.current()).confirmPickingContext,
        },
      },
      companyId: pickingCompanyId,
      allowedCompanyIds: singleAllowed,
    );

    return true;
  }

  /// Validates a transfer for its full demand, completing the stock movement.
  ///
  /// Throws a [ValidationException] when Odoo answers with a wizard (a
  /// backorder, expired lots, a quality check): the transfer is not done yet.
  Future<bool> validateTransfer(int transferId) async {
    final readRes = await OdooSessionManager.safeCallKwWithoutCompany({
      'model': 'stock.picking',
      'method': 'read',
      'args': [
        [transferId],
        ['company_id'],
      ],
      'kwargs': {},
    });
    int? companyId;
    if (readRes is List && readRes.isNotEmpty) {
      final item = Map<String, dynamic>.from(readRes.first);
      final cmp = item['company_id'];
      if (cmp is int) {
        companyId = cmp;
      } else if (cmp is List && cmp.isNotEmpty) {
        final first = cmp.first;
        if (first is int) companyId = first;
      }
    }

    final allowed = companyId != null ? [companyId] : <int>[];
    final compat = await OdooCompat.current();
    final context = compat.confirmPickingContext;

    Future<dynamic> call(
      String model,
      String method,
      List<dynamic> args, [
      Map<String, dynamic> kwargs = const {},
    ]) => OdooSessionManager.callKwWithCompany(
      {'model': model, 'method': method, 'args': args, 'kwargs': kwargs},
      companyId: companyId,
      allowedCompanyIds: allowed,
    );

    // Odoo 17+ processes only each move's `quantity` and refuses a transfer
    // without any, so reserve what is on hand, then fill up to the demand.
    await call(
      'stock.picking',
      'action_assign',
      [
        [transferId],
      ],
      {'context': context},
    );

    final moveIdsField = compat.pickingMoveIdsField;
    final pickingRes = await call('stock.picking', 'read', [
      [transferId],
      [moveIdsField],
    ]);
    final moveIds = pickingRes is List && pickingRes.isNotEmpty
        ? pickingRes.first[moveIdsField]
        : null;

    if (moveIds is List && moveIds.isNotEmpty) {
      final qtyField = compat.stockMoveQuantityField;
      final moves = await call('stock.move', 'read', [
        moveIds,
        [
          'state',
          'product_uom_qty',
          qtyField,
          if (compat.stockMoveHasPicked) 'picked',
        ],
      ]);
      if (moves is List) {
        for (final move in moves.cast<Map<String, dynamic>>()) {
          if (move['state'] == 'done' || move['state'] == 'cancel') continue;
          final demand = (move['product_uom_qty'] as num?) ?? 0;
          final quantity = (move[qtyField] as num?) ?? 0;
          if (demand <= 0 && quantity <= 0) continue;

          final vals = <String, dynamic>{
            if (quantity < demand) qtyField: demand,
            if (compat.stockMoveHasPicked && move['picked'] != true)
              'picked': true,
          };
          if (vals.isNotEmpty) {
            await call('stock.move', 'write', [
              [move['id']],
              vals,
            ]);
          }
        }
      }
    }

    final result = await call(
      'stock.picking',
      'button_validate',
      [
        [transferId],
      ],
      {'context': context},
    );

    // A window action means Odoo stopped to ask something.
    if (result is Map && result['type'] == 'ir.actions.act_window') {
      final step = result['name']?.toString();
      throw ValidationException(
        'Odoo needs another confirmation to finish this transfer'
        '${step != null && step.isNotEmpty ? ' ($step)' : ''}. '
        'Please complete it in Odoo.',
      );
    }

    return true;
  }
}
