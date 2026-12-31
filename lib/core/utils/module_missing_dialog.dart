import 'package:flutter/material.dart';

import '../../shared/widgets/dialogs/access_denied_dialog.dart';
import '../services/inventory_access_service.dart';

/// Shows a blocking dialog for a server without the Inventory module.
///
/// [onClose] runs after the dialog has been popped, so a caller in the middle
/// of a flow (adding or switching accounts) can leave it. Built on
/// [showAccessDeniedDialog], so both dialogs look and close the same way.
Future<void> showModuleMissingDialog(
  BuildContext context, {
  String actionLabel = 'Back to Login',
  VoidCallback? onClose,
}) {
  return showAccessDeniedDialog(
    context,
    title: 'Module Missing',
    message: InventoryAccessService.moduleMissingMessage,
    actionLabel: actionLabel,
    onClose: onClose,
  );
}
