import 'dart:convert';
import 'dart:io';

import 'device_user_agent.dart';

/// Thrown when the server refuses to list its databases (`list_db = False`).
class DatabaseListAccessDenied implements Exception {
  const DatabaseListAccessDenied();

  @override
  String toString() => 'DatabaseListAccessDenied';
}

/// Reads the list of databases of an Odoo server.
class DatabaseService {
  /// Returns the databases the server at [url] lists. A missing scheme is read
  /// as `https://`.
  ///
  /// Throws [DatabaseListAccessDenied] when the server refuses to list them, and
  /// the original network or format error when it cannot be reached or does not
  /// answer with JSON, so the caller can tell the user what to change.
  Future<List<String>> fetchDatabaseList(String url) async {
    final httpClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..idleTimeout = const Duration(seconds: 10);
    try {
      String normalizedUrl = url.trim();
      if (!normalizedUrl.startsWith('http://') &&
          !normalizedUrl.startsWith('https://')) {
        normalizedUrl = 'https://$normalizedUrl';
      }
      if (normalizedUrl.endsWith('/')) {
        normalizedUrl = normalizedUrl.substring(0, normalizedUrl.length - 1);
      }

      final request = await httpClient.postUrl(
        Uri.parse('$normalizedUrl/web/database/list'),
      );

      request.headers.set('Content-Type', 'application/json');
      request.headers.set(HttpHeaders.userAgentHeader, DeviceUserAgent.value);
      request.write(
        jsonEncode({'jsonrpc': '2.0', 'method': 'call', 'params': {}, 'id': 1}),
      );

      final response = await request.close();
      final responseBody = await response.transform(utf8.decoder).join();

      final jsonResponse = jsonDecode(responseBody);
      if (jsonResponse['result'] is List) {
        return (jsonResponse['result'] as List)
            .map((db) => db.toString())
            .toList();
      }
      if (_isAccessDenied(jsonResponse['error'])) {
        throw const DatabaseListAccessDenied();
      }
      return [];
    } finally {
      httpClient.close();
    }
  }

  /// Whether [error] is the refusal of a server with `list_db = False`.
  ///
  /// Odoo 20 words it differently ("Database management functions blocked,
  /// ..."), so the exception name is checked as well as the text.
  static bool _isAccessDenied(dynamic error) {
    if (error is! Map) return false;
    final data = error['data'];
    final name = (data is Map ? data['name'] : null)?.toString() ?? '';
    final message =
        '${error['message'] ?? ''} ${data is Map ? data['message'] ?? '' : ''}'
            .toLowerCase();
    return name.contains('AccessDenied') ||
        message.contains('access denied') ||
        message.contains('database management functions blocked');
  }
}
