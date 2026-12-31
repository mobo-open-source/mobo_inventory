import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:meta/meta.dart';

/// Stores passwords in the platform's secure storage: encrypted preferences on
/// Android, the Keychain on iOS.
class SecureStorageService {
  static SecureStorageService _instance = SecureStorageService._internal();
  static SecureStorageService get instance => _instance;
  SecureStorageService._internal();

  @visibleForTesting
  static void setInstanceForTesting(SecureStorageService service) {
    _instance = service;
  }

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  /// Saves [password] under [key]. An empty password is ignored.
  Future<void> storePassword(String key, String password) async {
    if (password.isEmpty) return;
    await _storage.write(key: key, value: password);
  }

  /// Returns the password saved under [key], or null.
  Future<String?> getPassword(String key) async {
    return await _storage.read(key: key);
  }

  /// Deletes the password saved under [key].
  Future<void> deletePassword(String key) async {
    await _storage.delete(key: key);
  }

  /// Deletes every entry whose key contains [pattern].
  Future<void> deletePasswordsByPattern(String pattern) async {
    final allKeys = await _storage.readAll();
    final keys = allKeys.keys.toList();
    for (final key in keys) {
      if (key.contains(pattern)) {
        await _storage.delete(key: key);
      }
    }
  }

  /// Deletes every entry.
  Future<void> clearAll() async {
    await _storage.deleteAll();
  }

  /// Whether a non-empty password is saved under [key].
  Future<bool> hasPassword(String key) async {
    final value = await _storage.read(key: key);
    return value != null && value.isNotEmpty;
  }
}
