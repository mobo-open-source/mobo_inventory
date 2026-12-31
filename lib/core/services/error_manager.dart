import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../../../core/services/connectivity_service.dart';
import '../theme/app_theme.dart';

/// Turns errors into the title, message and icon that error screens show.
class ErrorManager {
  /// Classifies [error], which can be an exception or its text.
  ///
  /// The checks run in order: Odoo's own message for the user, access rights
  /// (`AccessError`), missing module, connection, sign-in, other missing
  /// permissions, then a general server error.
  static ErrorInfo analyzeError(Object error) {
    final errorString = OdooErrorMapper.textOf(error);

    if (OdooErrorMapper.businessMessage(error) != null) {
      return _serverError(error);
    }

    // First, because Odoo's text for it names the model and could be taken for
    // a missing module.
    if (errorString.contains('AccessError')) return _accessError;

    if (_isModuleError(errorString)) {
      return _createModuleError(errorString);
    }

    if (error is NoInternetException) {
      return ErrorInfo(
        type: ErrorType.network,
        title: 'No Internet Connection',
        message: 'Please check your Wi-Fi or mobile data and try again.',
        icon: Icons.wifi_off_rounded,
        color: StatusColors.blue,
      );
    }

    if (error is ServerUnreachableException) {
      return ErrorInfo(
        type: ErrorType.network,
        title: 'Server Unreachable',
        message:
            'Cannot connect to the server. Please check your network connection and server URL.',
        icon: Icons.cloud_off_rounded,
        color: StatusColors.orange,
      );
    }

    // Providers often store errors as text, which loses the exception type, so
    // connection failures are also recognised by their wording.
    if (_isNetworkError(errorString)) {
      return ErrorInfo(
        type: ErrorType.network,
        title: 'Connection Problem',
        message:
            'Could not reach the server. Please check your internet connection and try again.',
        icon: Icons.cloud_off_rounded,
        color: StatusColors.orange,
      );
    }

    if (_isAuthError(errorString)) {
      return ErrorInfo(
        type: ErrorType.authentication,
        title: 'Authentication Failed',
        message:
            'Your session has expired or credentials are invalid. Please sign in again.',
        icon: HugeIcons.strokeRoundedLockPassword,
        color: StatusColors.red,
      );
    }

    if (_isAccessError(errorString)) return _accessError;

    return _serverError(error);
  }

  static final ErrorInfo _accessError = ErrorInfo(
    type: ErrorType.permission,
    title: 'Access Denied',
    message:
        'You don\'t have permission to access this feature. Please contact your administrator.',
    icon: Icons.block_rounded,
    color: StatusColors.red,
  );

  static ErrorInfo _serverError(Object error) => ErrorInfo(
    type: ErrorType.server,
    title: 'Server Error',
    message: OdooErrorMapper.toUserMessage(error),
    icon: Icons.error_outline_rounded,
    color: StatusColors.red,
  );

  /// Whether the text reads like a missing Odoo module or model.
  static bool _isModuleError(String error) {
    final lowerError = error.toLowerCase();
    // A deleted record, whose text also says "does not exist".
    if (error.contains('MissingError')) return false;

    return OdooErrorMapper.missingModelPattern.hasMatch(error) ||
        lowerError.contains('data model') &&
            lowerError.contains('not available') ||
        lowerError.contains('missing module') ||
        lowerError.contains('model') && lowerError.contains('not found') ||
        lowerError.contains('model') && lowerError.contains('does not exist') ||
        lowerError.contains('module') && lowerError.contains('not installed') ||
        lowerError.contains('app') && lowerError.contains('not installed') ||
        lowerError.contains('required app') ||
        lowerError.contains('required module');
  }

  /// Whether the text reads like a connection failure.
  static bool _isNetworkError(String error) {
    final lowerError = error.toLowerCase();
    return lowerError.contains('socketexception') ||
        lowerError.contains('connection refused') ||
        lowerError.contains('connection reset') ||
        lowerError.contains('failed host lookup') ||
        lowerError.contains('network is unreachable') ||
        lowerError.contains('timeoutexception') ||
        lowerError.contains('timed out');
  }

  /// Whether the text reads like a failed or expired sign-in.
  static bool _isAuthError(String error) {
    final lowerError = error.toLowerCase();
    return lowerError.contains('authentication') ||
        lowerError.contains('401') ||
        lowerError.contains('unauthorized') ||
        lowerError.contains('session') && lowerError.contains('invalid') ||
        lowerError.contains('session') && lowerError.contains('expired') ||
        lowerError.contains('uid') && lowerError.contains('context');
  }

  /// Whether the text reads like missing access rights.
  static bool _isAccessError(String error) {
    final lowerError = error.toLowerCase();
    return lowerError.contains('access denied') ||
        lowerError.contains('accesserror') ||
        lowerError.contains('permission') && lowerError.contains('denied');
  }

  /// Builds the "Module Not Installed" error, naming the model and the app
  /// found in the text.
  static ErrorInfo _createModuleError(String errorString) {
    String? modelName;
    String? moduleName;

    final keyErrorMatch = RegExp(
      r"KeyError: '([a-zA-Z0-9_.]+)'",
    ).firstMatch(errorString);
    if (keyErrorMatch != null) {
      modelName = keyErrorMatch.group(1);
    }

    if (modelName == null) {
      final modelMatch = RegExp(
        r'"([a-zA-Z0-9_.]+)" data model',
      ).firstMatch(errorString);
      if (modelMatch != null) {
        modelName = modelMatch.group(1);
      }
    }

    if (modelName == null) {
      final stockMatch = RegExp(
        r'(stock\.[a-zA-Z0-9_.]+)',
      ).firstMatch(errorString);
      if (stockMatch != null) {
        modelName = stockMatch.group(1);
      }
    }

    if (modelName == null) {
      final productMatch = RegExp(
        r'(product\.[a-zA-Z0-9_.]+)',
      ).firstMatch(errorString);
      if (productMatch != null) {
        modelName = productMatch.group(1);
      }
    }

    if (modelName != null) {
      moduleName = _getModuleNameFromModel(modelName);
    } else {
      final lowerError = errorString.toLowerCase();
      if (lowerError.contains('stock') ||
          lowerError.contains('inventory') ||
          lowerError.contains('warehouse')) {
        moduleName = 'Inventory';
        modelName = 'stock';
      } else if (lowerError.contains('product')) {
        moduleName = 'Product';
        modelName = 'product';
      }
    }

    final displayModuleName = moduleName ?? 'Required Module';
    final displayModelName = modelName ?? 'a required data model';

    return ErrorInfo(
      type: ErrorType.moduleNotInstalled,
      title: 'Module Not Installed',
      message:
          'Missing Module: The "$displayModelName" data model is not available.\n\n'
          '📦 Required App: $displayModuleName\n'
          'This feature needs the "$displayModuleName" app to be installed on your Odoo server.\n\n'
          'Please contact your administrator to install the required app.',
      icon: Icons.extension_off_rounded,
      color: StatusColors.orange,
      moduleName: displayModuleName,
      modelName: modelName,
    );
  }

  /// Returns the name of the Odoo app that provides [model].
  static String _getModuleNameFromModel(String model) {
    final lowerModel = model.toLowerCase();

    if (lowerModel.startsWith('stock.') || lowerModel == 'stock') {
      return 'Inventory';
    }

    if (lowerModel.startsWith('product.') || lowerModel == 'product') {
      return 'Product';
    }

    if (lowerModel.startsWith('mrp.')) {
      return 'Manufacturing';
    }

    if (lowerModel.startsWith('sale.')) {
      return 'Sales';
    }

    if (lowerModel.startsWith('purchase.')) {
      return 'Purchase';
    }

    if (lowerModel.startsWith('account.')) {
      return 'Accounting';
    }

    if (lowerModel.startsWith('hr.')) {
      return 'HR';
    }

    if (lowerModel == 'res.partner') {
      return 'Contacts';
    }

    return 'Unknown Module';
  }
}

/// What an error screen shows for one error.
class ErrorInfo {
  final ErrorType type;
  final String title;
  final String message;
  final IconData icon;
  final Color color;
  final String? moduleName;
  final String? modelName;

  const ErrorInfo({
    required this.type,
    required this.title,
    required this.message,
    required this.icon,
    required this.color,
    this.moduleName,
    this.modelName,
  });
}

/// Kind of problem an [ErrorInfo] describes.
enum ErrorType {
  moduleNotInstalled,
  network,
  server,
  authentication,
  permission,
  noData,
  general,
}
