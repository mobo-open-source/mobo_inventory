import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../../core/theme/app_theme.dart';

/// Small coloured badge for the state of a record.
///
/// The named factories turn an Odoo state into its label and colour. The plain
/// constructor shows [status] as it is, in grey, unless a [style] is given.
class StatusBadge extends StatelessWidget {
  final String status;
  final StatusBadgeStyle? style;

  const StatusBadge({super.key, required this.status, this.style});

  /// Badge for the state of a transfer (`stock.picking`).
  factory StatusBadge.transfer(String state) {
    return StatusBadge(status: state, style: _getTransferStyle(state));
  }

  /// Badge for the state of a sales order (`sale.order`).
  factory StatusBadge.order(String state) {
    return StatusBadge(status: state, style: _getOrderStyle(state));
  }

  /// Badge for the state of an invoice (`account.move`).
  factory StatusBadge.invoice(String state) {
    return StatusBadge(status: state, style: _getInvoiceStyle(state));
  }

  /// Label and colour of a transfer state.
  ///
  /// `waiting` and `confirmed` both read "Waiting". An unknown state is shown
  /// as it is, in grey.
  static StatusBadgeStyle _getTransferStyle(String state) {
    switch (state.toLowerCase()) {
      case 'draft':
        return StatusBadgeStyle(
          label: 'Draft',
          color: StatusColors.forState('draft'),
          icon: HugeIcons.strokeRoundedPencilEdit02,
        );
      case 'waiting':
        return StatusBadgeStyle(
          label: 'Waiting',
          color: StatusColors.forState('waiting'),
          icon: Icons.hourglass_empty,
        );
      case 'confirmed':
        return StatusBadgeStyle(
          label: 'Waiting',
          color: StatusColors.forState('waiting'),
          icon: Icons.hourglass_empty,
        );
      case 'assigned':
        return StatusBadgeStyle(
          label: 'Ready',
          color: StatusColors.forState('assigned'),
          icon: Icons.assignment_turned_in_outlined,
        );
      case 'done':
        return StatusBadgeStyle(
          label: 'Done',
          color: StatusColors.forState('done'),
          icon: Icons.check_circle,
        );
      case 'cancel':
      case 'cancelled':
        return StatusBadgeStyle(
          label: 'Cancelled',
          color: StatusColors.forState('cancel'),
          icon: Icons.cancel_outlined,
        );
      default:
        return StatusBadgeStyle(label: state, color: StatusColors.grey);
    }
  }

  static StatusBadgeStyle _getOrderStyle(String state) {
    switch (state.toLowerCase()) {
      case 'draft':
        return StatusBadgeStyle(label: 'Draft', color: StatusColors.orange);
      case 'sent':
        return StatusBadgeStyle(label: 'Sent', color: StatusColors.blue);
      case 'sale':
        return StatusBadgeStyle(label: 'Sale Order', color: StatusColors.green);
      case 'done':
        return StatusBadgeStyle(label: 'Done', color: StatusColors.green);
      case 'cancel':
        return StatusBadgeStyle(label: 'Cancelled', color: StatusColors.red);
      default:
        return StatusBadgeStyle(label: state, color: StatusColors.grey);
    }
  }

  static StatusBadgeStyle _getInvoiceStyle(String state) {
    switch (state.toLowerCase()) {
      case 'draft':
        return StatusBadgeStyle(label: 'Draft', color: StatusColors.orange);
      case 'posted':
        return StatusBadgeStyle(label: 'Posted', color: StatusColors.green);
      case 'paid':
        return StatusBadgeStyle(label: 'Paid', color: StatusColors.green);
      case 'cancel':
        return StatusBadgeStyle(label: 'Cancelled', color: StatusColors.red);
      default:
        return StatusBadgeStyle(label: state, color: StatusColors.grey);
    }
  }

  @override
  Widget build(BuildContext context) {
    final badgeStyle =
        style ?? StatusBadgeStyle(label: status, color: StatusColors.grey);

    return StatusColors.buildStatusBadge(
      badgeStyle.label,
      badgeStyle.color,
      isDark: Theme.of(context).brightness == Brightness.dark,
    );
  }
}

/// The label and colour of a [StatusBadge]. The [icon] is not drawn.
class StatusBadgeStyle {
  final String label;
  final Color color;
  final IconData? icon;

  const StatusBadgeStyle({required this.label, required this.color, this.icon});
}
