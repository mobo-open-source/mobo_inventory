/// Base class of the errors raised by the inventory services.
abstract class InventoryException implements Exception {
  final String message;
  final String? code;
  final Map<String, dynamic>? details;

  const InventoryException(this.message, {this.code, this.details});

  @override
  String toString() => 'InventoryException: $message';
}

/// A request that failed because of the connection, for the reason in [type].
class NetworkException extends InventoryException {
  final NetworkErrorType type;

  const NetworkException(super.message, this.type, {super.code, super.details});

  @override
  String toString() =>
      'NetworkException(${type.toString().split('.').last}): $message';
}

/// The reasons for a [NetworkException].
enum NetworkErrorType {
  connectionTimeout,
  serverUnavailable,
  noConnection,
  authenticationFailed,
  rateLimited,
  unknown,
}

/// Input that was refused. [userMessage] is the text to show, and [field] the
/// input it concerns.
class ValidationException extends InventoryException {
  final String? field;
  final String userMessage;

  const ValidationException(
    super.message,
    this.userMessage, {
    this.field,
    super.code,
    super.details,
  });

  @override
  String toString() =>
      'ValidationException${field != null ? '($field)' : ''}: $userMessage';
}

/// Local data that no longer matches the server, as described by [type].
class SyncException extends InventoryException {
  final SyncErrorType type;

  const SyncException(super.message, this.type, {super.code, super.details});

  @override
  String toString() =>
      'SyncException(${type.toString().split('.').last}): $message';
}

/// The reasons for a [SyncException].
enum SyncErrorType {
  statusConflict,
  concurrentModification,
  dataInconsistency,
  versionMismatch,
  unknown,
}

/// An error answer from the Odoo server.
class OdooApiException extends InventoryException {
  final int statusCode;
  final String? endpoint;

  const OdooApiException(
    super.message,
    this.statusCode, {
    this.endpoint,
    super.code,
    super.details,
  });

  @override
  String toString() =>
      'OdooApiException($statusCode${endpoint != null ? ' - $endpoint' : ''}): $message';
}

/// An operation that breaks the business rule named in [rule].
class BusinessRuleException extends InventoryException {
  final String rule;

  const BusinessRuleException(
    super.message,
    this.rule, {
    super.code,
    super.details,
  });

  @override
  String toString() => 'BusinessRuleException($rule): $message';
}

/// An [operation] the user's access rights do not allow.
class PermissionException extends InventoryException {
  final String operation;

  const PermissionException(
    super.message,
    this.operation, {
    super.code,
    super.details,
  });

  @override
  String toString() => 'PermissionException($operation): $message';
}

/// A record that could not be found.
class DataNotFoundException extends InventoryException {
  final String resourceType;
  final int? resourceId;

  const DataNotFoundException(
    super.message,
    this.resourceType, {
    this.resourceId,
    super.code,
    super.details,
  });

  @override
  String toString() =>
      'DataNotFoundException($resourceType${resourceId != null ? ' #$resourceId' : ''}): $message';
}
