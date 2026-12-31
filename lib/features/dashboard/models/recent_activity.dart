import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../core/theme/app_theme.dart';

/// A recently changed transfer.
class RecentActivity {
  final int id;
  final String name;
  final String model;
  final String type;
  final String state;
  final DateTime date;

  RecentActivity({
    required this.id,
    required this.name,
    required this.model,
    required this.type,
    required this.state,
    required this.date,
  });

  /// Reads a `stock.picking` row, dated by its schedule or else its last
  /// change.
  factory RecentActivity.fromPicking(Map<String, dynamic> data) {
    return RecentActivity(
      id: data['id'] as int,
      name: (data['name'] ?? '').toString(),
      model: 'stock.picking',
      type: (data['picking_type_code'] ?? '').toString(),
      state: (data['state'] ?? '').toString(),
      date:
          _parseDate(data['scheduled_date']) ??
          _parseDate(data['write_date']) ??
          DateTime.now(),
    );
  }

  /// Parses an Odoo datetime string; null when empty or invalid.
  static DateTime? _parseDate(dynamic v) {
    if (v == null) return null;
    try {
      if (v is String && v.isNotEmpty) {
        return DateTime.tryParse(v);
      }
    } catch (_) {}
    return null;
  }

  /// The icon for the transfer's direction.
  IconData iconForType() {
    switch (type) {
      case 'incoming':
        return Icons.call_received_outlined;
      case 'outgoing':
        return Icons.call_made_outlined;
      case 'internal':
        return Icons.sync_alt;
      default:
        return HugeIcons.strokeRoundedCalendar03;
    }
  }

  Color colorForState(BuildContext context) {
    return StatusColors.forState(state);
  }
}
