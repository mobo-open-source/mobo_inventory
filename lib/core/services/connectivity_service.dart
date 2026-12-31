import 'dart:async';
import 'dart:io';
import 'package:meta/meta.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

/// Watches the connection and whether the current server's host name resolves.
///
/// A server on the local network counts as online without any internet access.
class ConnectivityService {
  ConnectivityService._();
  static ConnectivityService _instance = ConnectivityService._();
  static ConnectivityService get instance => _instance;

  @visibleForTesting
  static void setInstanceForTesting(ConnectivityService service) {
    _instance = service;
  }

  final Connectivity _connectivity = Connectivity();
  final StreamController<bool> _internetController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _serverController =
      StreamController<bool>.broadcast();
  StreamSubscription<List<ConnectivityResult>>? _monitoring;
  bool _lastInternetReachable = true;
  bool _lastServerReachable = true;
  String? _currentServerUrl;

  /// Emits true when the internet comes back and false when it is lost.
  Stream<bool> get onInternetChanged => _internetController.stream;

  /// Emits true when the server becomes reachable and false when it stops being
  /// so.
  Stream<bool> get onServerChanged => _serverController.stream;

  /// Checks now, and again on every change of network. Later calls only check
  /// now.
  void startMonitoring() {
    unawaited(_probe());
    _monitoring ??= _connectivity.onConnectivityChanged.listen(
      (_) => unawaited(_probe()),
    );
  }

  /// Checks the connection, then the server, whose answer depends on it.
  ///
  /// Nothing waits for it, so it must not throw. After a failure the last known
  /// answers stay.
  Future<void> _probe() async {
    try {
      await _probeInternet();
      await _probeServer();
    } catch (_) {
      // The next change of network checks again.
    }
  }

  /// Checks the connection and announces a change.
  Future<void> _probeInternet() async {
    final reachable = await hasInternetAccess();
    if (reachable != _lastInternetReachable) {
      _lastInternetReachable = reachable;
      _internetController.add(reachable);
    }
  }

  /// Checks the current server and announces a change. Without a connection, the
  /// server counts as unreachable.
  Future<void> _probeServer() async {
    final url = _currentServerUrl;
    if (url == null) return;

    if (!_lastInternetReachable) {
      if (_lastServerReachable != false) {
        _lastServerReachable = false;
        _serverController.add(false);
      }
      return;
    }
    var reachable = true;
    try {
      await ensureServerReachable(url);
    } catch (_) {
      reachable = false;
    }
    // The answer for a server that was replaced meanwhile says nothing.
    if (url != _currentServerUrl || reachable == _lastServerReachable) return;
    _lastServerReachable = reachable;
    _serverController.add(reachable);
  }

  /// Whether the device has any network connection. It may still have no
  /// internet.
  Future<bool> isNetworkAvailable() async {
    final List<ConnectivityResult> results = await _connectivity
        .checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  }

  /// Whether there is a network, and the current server or the internet can be
  /// found on it.
  ///
  /// With [host], only whether that host can be looked up in DNS.
  Future<bool> hasInternetAccess({String? host}) async {
    if (host != null) return _resolves(host);
    if (!await isNetworkAvailable()) return false;

    final serverHost = Uri.tryParse(_currentServerUrl ?? '')?.host ?? '';
    if (serverHost.isNotEmpty && await _resolves(serverHost)) return true;
    return _resolves('example.com');
  }

  /// Whether [host] can be looked up in DNS within three seconds.
  Future<bool> _resolves(String host) async {
    try {
      final result = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 3));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Throws a [NoInternetException] when the device has no network at all.
  ///
  /// A network without internet access is fine here: the server may be on it.
  /// [ensureServerReachable] tells whether it is.
  Future<void> ensureInternetOrThrow() async {
    if (await isNetworkAvailable()) return;
    throw NoInternetException(
      'No network connection. Please check Wi‑Fi or mobile data.',
    );
  }

  /// Throws a [ServerUnreachableException] when the host name of [serverUrl]
  /// cannot be resolved. Does not check that Odoo answers there.
  Future<void> ensureServerReachable(String serverUrl) async {
    try {
      final uri = Uri.parse(serverUrl);
      final host = uri.host.isNotEmpty ? uri.host : serverUrl;
      final res = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 3));
      if (res.isEmpty) {
        throw ServerUnreachableException('Unable to reach server host: $host');
      }
    } on Exception {
      throw ServerUnreachableException(
        'Unable to reach server. Please verify the URL and network.',
      );
    }
  }

  /// Sets the server to watch and checks it at once. Null stops watching.
  void setCurrentServerUrl(String? serverUrl) {
    _currentServerUrl = serverUrl;
    unawaited(_probe());
  }

  /// Result of the last server check. True when no server is set.
  bool get lastKnownServerReachable =>
      _currentServerUrl == null ? true : _lastServerReachable;
}

/// Thrown when the device has no internet connection.
class NoInternetException implements Exception {
  final String message;
  NoInternetException(this.message);
  @override
  String toString() => 'NoInternetException: $message';
}

/// Thrown when the server's address cannot be reached.
class ServerUnreachableException implements Exception {
  final String message;
  ServerUnreachableException(this.message);
  @override
  String toString() => 'ServerUnreachableException: $message';
}
