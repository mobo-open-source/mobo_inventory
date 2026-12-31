import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/error_codes.dart' as auth_error;
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Unlocks the app with a fingerprint, a face or the device's own PIN, and
/// stores whether the user turned the lock on.
class BiometricService {
  static LocalAuthentication? _localAuth;
  static bool _isInitialized = false;

  static Future<void> _ensureInitialized() async {
    if (!_isInitialized) {
      _localAuth = LocalAuthentication();
      _isInitialized = true;
    }
  }

  @visibleForTesting
  static void setLocalAuthForTesting(LocalAuthentication auth) {
    _localAuth = auth;
    _isInitialized = true;
  }

  /// Whether the device supports biometrics. False when that cannot be read.
  static Future<bool> isBiometricAvailable() async {
    try {
      await _ensureInitialized();

      if (_localAuth == null) {
        return false;
      }

      final bool isDeviceSupported = await _localAuth!.isDeviceSupported();

      if (!isDeviceSupported) {
        return false;
      }

      final bool canCheckBiometrics = await _localAuth!.canCheckBiometrics;

      return canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  /// Returns the kinds of biometrics enrolled on the device.
  static Future<List<BiometricType>> getAvailableBiometrics() async {
    try {
      await _ensureInitialized();
      if (_localAuth == null) return [];

      return await _localAuth!.getAvailableBiometrics();
    } catch (e) {
      return [];
    }
  }

  /// Whether the user turned the app lock on.
  static Future<bool> isBiometricEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('biometric_enabled') ?? false;
  }

  /// Saves whether the app lock is on.
  static Future<void> setBiometricEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('biometric_enabled', enabled);
  }

  /// Asks the user to unlock and returns whether they did. The system dialog
  /// shows [reason].
  ///
  /// The device PIN, pattern or password is accepted too (`biometricOnly` is
  /// false).
  static Future<bool> authenticateWithBiometrics({
    String reason = 'Please authenticate to access the app',
  }) async {
    try {
      await _ensureInitialized();
      if (_localAuth == null) {
        return false;
      }

      final bool isAvailable = await isBiometricAvailable();
      if (!isAvailable) {
        return false;
      }

      final bool didAuthenticate = await _localAuth!.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );

      return didAuthenticate;
    } catch (_) {
      return false;
    }
  }

  /// Asks for the biometrics or the device's own PIN, pattern or password, and
  /// returns whether the app may open.
  ///
  /// A phone whose screen lock was removed has nothing left to ask for, and the
  /// user could never get in again: the app lock is then switched off and the
  /// app opens. A locked-out fingerprint or face is not that case, as the
  /// device's PIN still works.
  static Future<bool> unlock({required String reason}) async {
    try {
      await _ensureInitialized();
      final auth = _localAuth;
      if (auth == null) return false;
      if (await auth.isDeviceSupported()) {
        return await auth.authenticate(
          localizedReason: reason,
          options: const AuthenticationOptions(
            biometricOnly: false,
            stickyAuth: true,
            useErrorDialogs: true,
          ),
        );
      }
    } on PlatformException catch (e) {
      // Some phones only say there is no screen lock once they are asked.
      if (e.code != auth_error.passcodeNotSet &&
          e.code != auth_error.notAvailable) {
        return false;
      }
    } catch (_) {
      return false;
    }
    await setBiometricEnabled(false);
    return true;
  }

  /// Returns the name shown for [type].
  static String getBiometricTypeName(BiometricType type) {
    switch (type) {
      case BiometricType.face:
        return 'Face ID';
      case BiometricType.fingerprint:
        return 'Fingerprint';
      case BiometricType.iris:
        return 'Iris';
      case BiometricType.weak:
        return 'PIN/Pattern';
      case BiometricType.strong:
        return 'Strong Biometric';
    }
  }

  /// Returns the names of the biometrics enrolled on the device.
  static Future<List<String>> getAvailableBiometricNames() async {
    final types = await getAvailableBiometrics();
    return types.map((type) => getBiometricTypeName(type)).toList();
  }

  /// Whether the app lock is on and the device can show it.
  static Future<bool> shouldPromptBiometric() async {
    try {
      final isEnabled = await isBiometricEnabled();
      if (!isEnabled) {
        return false;
      }

      final isAvailable = await isBiometricAvailable();
      return isAvailable;
    } catch (e) {
      return false;
    }
  }

  /// Returns the text to show for a `local_auth` error.
  static String getErrorMessage(PlatformException e) {
    switch (e.code) {
      case 'NotAvailable':
        return 'Biometric authentication is not available on this device';
      case 'NotEnrolled':
        return 'No biometric credentials enrolled. Please set up biometric authentication in your device settings';
      case 'LockedOut':
        return 'Too many failed attempts. Please try again later';
      case 'PermanentlyLockedOut':
        return 'Biometric authentication is locked. Please use your device password';
      case 'PasscodeNotSet':
        return 'Please set up a device passcode first';
      case 'OtherOperatingSystem':
        return 'Biometric authentication is not supported on this platform';
      default:
        return 'Biometric authentication failed: ${e.message ?? 'Unknown error'}';
    }
  }

  /// Prepares the plugin ahead of the first unlock. Failures are ignored.
  static Future<void> initialize() async {
    try {
      await _ensureInitialized();

      await _localAuth?.isDeviceSupported();
    } catch (_) {
      // Asked again when the app is unlocked.
    }
  }
}
