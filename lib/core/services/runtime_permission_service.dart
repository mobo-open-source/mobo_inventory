import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../shared/widgets/dialogs/common_dialog.dart';

/// Asks for device permissions and leads the user to Settings when only that
/// can grant them.
class RuntimePermissionService {
  /// Asks for the microphone and returns whether it was granted.
  ///
  /// When the permission is permanently denied, the system no longer asks. A
  /// dialog then offers to open Settings, unless [showRationale] is false.
  static Future<bool> requestMicrophonePermission(
    BuildContext context, {
    bool showRationale = true,
  }) async {
    final status = await Permission.microphone.status;

    if (status.isGranted) {
      return true;
    }

    if (status.isDenied) {
      final result = await Permission.microphone.request();
      return result.isGranted;
    }

    if (status.isPermanentlyDenied) {
      if (showRationale && context.mounted) {
        await _showPermissionDialog(
          context,
          'Microphone Permission',
          'Voice search requires microphone access. Please enable it in settings.',
        );
      }
      return false;
    }

    return false;
  }

  /// Asks for the camera and returns whether it was granted. Behaves like
  /// [requestMicrophonePermission].
  static Future<bool> requestCameraPermission(
    BuildContext context, {
    bool showRationale = true,
  }) async {
    final status = await Permission.camera.status;

    if (status.isGranted) {
      return true;
    }

    if (status.isDenied) {
      final result = await Permission.camera.request();
      return result.isGranted;
    }

    if (status.isPermanentlyDenied) {
      if (showRationale && context.mounted) {
        await _showPermissionDialog(
          context,
          'Camera Permission',
          'Barcode scanning requires camera access. Please enable it in settings.',
        );
      }
      return false;
    }

    return false;
  }

  /// Explains an `image_picker` failure caused by missing access or a missing
  /// camera. Returns true when [error] was one and has been shown.
  ///
  /// iOS asks for the camera once. After a refusal every attempt fails with
  /// `camera_access_denied` and no prompt, so Settings is the only way back.
  /// Android reports the same code for a refused permission.
  ///
  /// The picker's own error is read instead of checking with
  /// `permission_handler` first, which on iOS reports the camera as denied
  /// unless the Podfile enables its camera macro.
  static Future<bool> handleImagePickerError(
    BuildContext context,
    Object error,
  ) async {
    if (error is! PlatformException) return false;

    switch (error.code) {
      case 'camera_access_denied':
        await _showPermissionDialog(
          context,
          'Camera Access Needed',
          'Camera access is turned off for this app. Turn it on in Settings '
              'to take a photo, or choose one from the gallery instead.',
        );
        return true;
      case 'photo_access_denied':
        await _showPermissionDialog(
          context,
          'Photo Access Needed',
          'Photo access is turned off for this app. Turn it on in Settings '
              'to choose a photo.',
        );
        return true;
      case 'camera_access_restricted':
      case 'photo_access_restricted':
        // Parental controls or a device policy: Settings cannot lift it.
        await _showNotice(
          context,
          'Access Restricted',
          'This device does not allow the app to use the camera or photos.',
        );
        return true;
      case 'no_available_camera':
        await _showNotice(
          context,
          'No Camera Found',
          'This device has no camera available. Choose a photo from the '
              'gallery instead.',
        );
        return true;
    }
    return false;
  }

  /// Shows a message with only an OK button.
  static Future<void> _showNotice(
    BuildContext context,
    String title,
    String message,
  ) {
    return showDialog<void>(
      context: context,
      builder: (context) => CommonDialog(
        title: title,
        message: message,
        primaryLabel: 'OK',
        onPrimary: () => Navigator.pop(context),
      ),
    );
  }

  /// Shows a message that offers to open the app's Settings page.
  static Future<void> _showPermissionDialog(
    BuildContext context,
    String title,
    String message,
  ) async {
    final shouldOpenSettings = await showDialog<bool>(
      context: context,
      builder: (context) => CommonDialog(
        title: title,
        message: message,
        secondaryLabel: 'Not Now',
        onSecondary: () => Navigator.pop(context, false),
        primaryLabel: 'Open Settings',
        onPrimary: () => Navigator.pop(context, true),
      ),
    );

    if (shouldOpenSettings == true) {
      await openAppSettings();
    }
  }
}
