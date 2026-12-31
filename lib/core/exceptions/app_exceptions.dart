/// Base class of the app's typed errors, with a message for the user and the
/// original error in [cause].
abstract class AppException implements Exception {
  final String message;
  final String? code;
  final Object? cause;
  AppException(this.message, {this.code, this.cause});
  @override
  String toString() => '$runtimeType: $message';
}

/// The device is offline, or the connection failed or timed out.
class NetworkException extends AppException {
  NetworkException(super.message, {super.code, super.cause});
}

/// The server could not be reached.
class ServerException extends AppException {
  ServerException(super.message, {super.code, super.cause});
}

/// The session has expired or the sign-in was refused.
class AuthException extends AppException {
  AuthException(super.message, {super.code, super.cause});
}

/// The data entered is not valid.
class ValidationException extends AppException {
  ValidationException(super.message, {super.code, super.cause});
}

/// An error that matches none of the other types.
class UnknownException extends AppException {
  UnknownException(super.message, {super.code, super.cause});
}
