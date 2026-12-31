import 'package:odoo_rpc/odoo_rpc.dart';

import '../services/connectivity_service.dart';

/// Turns Odoo and connectivity errors into messages for the user.
class OdooErrorMapper {
  /// Returned when an error matches nothing more specific.
  ///
  /// Public so callers such as `OfflineErrorHandler` can tell an unrecognised
  /// error from a mapped one.
  static const String fallbackMessage =
      'Unexpected server error. Please try again or contact support.';

  /// Matches the `KeyError` Odoo raises for a model it does not have. Only model
  /// names have a dot, so a missing dictionary key is not mistaken for one.
  static final RegExp missingModelPattern = RegExp(
    r"KeyError: '([a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)+)'",
  );

  /// The text of [error] to recognise it by: for an Odoo error, the exception
  /// class and its message.
  ///
  /// Odoo's traceback is left out. It names so many modules, fields and
  /// functions that almost any wording can be found in it.
  static String textOf(Object error) {
    final data = _errorData(error);
    if (data == null) return error.toString();
    final name = data['name']?.toString() ?? '';
    final message = data['message']?.toString() ?? '';
    if (name.endsWith('KeyError')) {
      return "KeyError: '${message.replaceAll("'", '')}'";
    }
    return '$name: $message';
  }

  /// Odoo's own sentence when [error] was raised for the user to read (a
  /// `UserError`, `ValidationError` or `RedirectWarning`), else null.
  static String? businessMessage(Object error) {
    final data = _errorData(error);
    if (data == null) return null;
    final name = data['name']?.toString() ?? '';
    final isForUser =
        name.endsWith('RedirectWarning') ||
        name.endsWith('UserError') ||
        name.endsWith('ValidationError');
    if (!isForUser) return null;

    // For a RedirectWarning, Odoo 18 and 19 join every argument into
    // `message`, which puts the action and the button text after the sentence.
    // The first argument is the sentence alone.
    final arguments = data['arguments'];
    if (arguments is List && arguments.isNotEmpty) {
      final first = arguments.first;
      if (first is String && first.trim().isNotEmpty) return first.trim();
    }
    final message = data['message']?.toString() ?? '';
    final actionStart = message.indexOf('\n{');
    final sentence =
        (actionStart == -1 ? message : message.substring(0, actionStart))
            .trim();
    return sentence.isEmpty ? null : sentence;
  }

  /// The `data` Odoo sends with a JSON-RPC error; null for other errors.
  static Map? _errorData(Object error) {
    if (error is! OdooException) return null;
    final body = error.error;
    final data = body is Map ? body['data'] : null;
    return data is Map ? data : null;
  }

  /// Returns a readable message for [error].
  ///
  /// Connectivity errors are recognised by type, and an error Odoo raised for
  /// the user keeps Odoo's own words. Other errors are matched by their text, in
  /// this order: access denied, deleted record, missing model, missing page,
  /// invalid session, unknown database. Falls back to [fallbackMessage].
  static String toUserMessage(Object error) {
    final raw = textOf(error);

    if (error is NoInternetException) {
      return 'No internet connection. Please check Wi‑Fi or mobile data and try again.';
    }
    if (error is ServerUnreachableException) {
      return 'Cannot reach the server. Please verify the server URL and your network connection.';
    }

    final ownMessage = businessMessage(error);
    if (ownMessage != null) return ownMessage;

    if (raw.contains('Access Denied') || raw.contains('AccessError')) {
      return 'Access Denied. You don\'t have permission to access this feature. Please contact your administrator to grant the necessary access rights.';
    }

    if (raw.contains('MissingError')) {
      return 'This record no longer exists. It may have been deleted in Odoo.';
    }

    final match = missingModelPattern.firstMatch(raw);
    if (match != null) {
      final model = match.group(1) ?? '';
      final hint = _moduleHintForModel(model);
      final message = StringBuffer(
        'Missing Module: The "$model" data model is not available.\n\n',
      );
      if (hint != null) {
        message.write(hint);
      } else {
        message.write(
          'This feature requires a module that is not installed on your Odoo server.',
        );
      }
      message.write(
        '\n\nPlease contact your administrator to install the required app.',
      );
      return message.toString();
    }

    if (raw.contains('model') &&
        (raw.contains('not found') || raw.contains('does not exist'))) {
      return 'Required module not found. The feature you\'re trying to access requires an Odoo app that is not installed. Please contact your administrator.';
    }

    if (raw.contains('werkzeug.exceptions.NotFound') ||
        raw.contains('404 Not Found')) {
      return 'Server resource not found. This may indicate:\n'
          '• Missing Odoo modules/apps\n'
          '• Insufficient permissions\n'
          '• Incorrect server configuration\n\n'
          'Please verify your access rights and installed apps.';
    }

    if (raw.contains('authentication') ||
        (raw.contains('uid') && raw.contains('context'))) {
      return 'Authentication failed or your session is invalid. Please sign in again and retry.';
    }

    if (raw.contains('database') && raw.contains('not exist')) {
      return 'Database not found. Please verify your database name and server configuration.';
    }

    return fallbackMessage;
  }

  /// Names the Odoo app that provides [model], or null for an unknown model.
  static String? _moduleHintForModel(String model) {
    switch (model) {
      case 'stock.picking':
      case 'stock.picking.type':
        return '📦 Required App: Inventory\n'
            'This feature needs the "Inventory" app to manage stock transfers and operations.';

      case 'stock.move':
      case 'stock.move.line':
        return '📦 Required App: Inventory\n'
            'This feature needs the "Inventory" app to track stock movements.';

      case 'stock.quant':
      case 'stock.location':
      case 'stock.warehouse':
        return '📦 Required App: Inventory\n'
            'This feature needs the "Inventory" app to manage warehouses and stock quantities.';

      case 'product.product':
      case 'product.template':
        return '🏷️ Required App: Product (Sales/Inventory)\n'
            'This feature needs the "Product" module which comes with Sales or Inventory apps.';

      case 'product.category':
        return '🏷️ Required App: Product\n'
            'This feature needs product categorization which comes with Sales or Inventory apps.';

      case 'mrp.production':
      case 'mrp.bom':
      case 'mrp.workcenter':
        return '🏭 Required App: Manufacturing\n'
            'This feature needs the "Manufacturing" app to manage production orders.';

      case 'purchase.order':
      case 'purchase.order.line':
        return '🛒 Required App: Purchase\n'
            'This feature needs the "Purchase" app to manage supplier orders.';

      case 'sale.order':
      case 'sale.order.line':
        return '💰 Required App: Sales\n'
            'This feature needs the "Sales" app to manage customer orders.';

      case 'account.move':
      case 'account.invoice':
        return '💳 Required App: Accounting\n'
            'This feature needs the "Accounting" app to manage invoices and journal entries.';

      case 'hr.employee':
      case 'hr.attendance':
        return '👥 Required App: HR/Attendance\n'
            'This feature needs the "Employees" or "Attendance" app.';

      case 'res.partner':
        return '👤 Required App: Contacts\n'
            'This feature needs the "Contacts" app (usually installed by default).';

      default:
        return null;
    }
  }
}
