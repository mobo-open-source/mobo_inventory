import 'dart:io' show Platform;
import 'package:flutter/services.dart';

/// Haptic feedback, named by what it tells the user.
class HapticsService {
  HapticsService._();

  /// Plays a click for a changed selection.
  static Future<void> selection() async {
    await HapticFeedback.selectionClick();
  }

  /// Plays a light impact.
  static Future<void> light() async {
    await HapticFeedback.lightImpact();
  }

  /// Plays a medium impact.
  static Future<void> medium() async {
    await HapticFeedback.mediumImpact();
  }

  /// Plays a heavy impact.
  static Future<void> heavy() async {
    await HapticFeedback.heavyImpact();
  }

  /// Plays a medium impact and a click for a successful action.
  static Future<void> success() async {
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await HapticFeedback.selectionClick();
  }

  /// Plays a light impact for a warning.
  static Future<void> warning() async {
    await HapticFeedback.lightImpact();
  }

  /// Plays a heavy impact for an error.
  static Future<void> error() async {
    await HapticFeedback.heavyImpact();
  }

  /// Whether the platform has haptic feedback.
  static bool get isSupported => Platform.isAndroid || Platform.isIOS;
}
