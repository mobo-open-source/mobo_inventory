/// Suspends the app lock while an account operation (sign-in, adding or
/// switching account) runs, and for a few seconds after it.
///
/// Every [startAccountOperation] needs a matching [endAccountOperation]. Until
/// then [shouldSkipBiometric] stays true.
class BiometricContextService {
  static final BiometricContextService _instance =
      BiometricContextService._internal();

  factory BiometricContextService() => _instance;

  BiometricContextService._internal();

  bool _isAccountOperation = false;
  DateTime? _lastAccountOperationTime;
  final List<String> _activeOperations = [];
  static const Duration _accountOperationGracePeriod = Duration(seconds: 3);

  /// Whether an account operation is running.
  bool get isAccountOperation => _isAccountOperation;

  /// Names of the operations still running.
  List<String> get activeOperations => List.unmodifiable(_activeOperations);

  /// Whether the app lock should be skipped, because an operation is running or
  /// ended within the grace period.
  bool get shouldSkipBiometric {
    if (_isAccountOperation) {
      return true;
    }

    if (_lastAccountOperationTime != null) {
      final timeSinceOperation = DateTime.now().difference(
        _lastAccountOperationTime!,
      );
      if (timeSinceOperation < _accountOperationGracePeriod) {
        return true;
      }
    }

    return false;
  }

  /// Marks the start of [operation].
  void startAccountOperation(String operation) {
    _activeOperations.add(operation);
    _isAccountOperation = true;
    _lastAccountOperationTime = DateTime.now();
  }

  /// Marks the end of [operation] and starts the grace period.
  void endAccountOperation(String operation) {
    _activeOperations.remove(operation);
    _isAccountOperation = _activeOperations.isNotEmpty;
    _lastAccountOperationTime = DateTime.now();
  }

  /// Forgets the running operations and the grace period.
  void reset() {
    _isAccountOperation = false;
    _lastAccountOperationTime = null;
    _activeOperations.clear();
  }
}
