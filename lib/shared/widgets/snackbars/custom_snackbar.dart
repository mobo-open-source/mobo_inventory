import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// The kinds of [CustomSnackbar], each with its own icon and colours.
enum SnackbarType { info, success, warning, error }

/// Shows short messages near the bottom of the screen.
///
/// A message is a dialog route on the root navigator, not a Material
/// [SnackBar]. It blocks the page until it closes: after its duration, on a tap
/// outside it, on a sideways swipe or with its close button. Close a page or
/// dialog before showing a message, because a later `Navigator.pop` would close
/// the message instead.
///
/// The context needs a [Navigator] above it. A message that cannot be shown is
/// dropped without an error, so it never breaks the calling code.
class CustomSnackbar {
  /// Shows [message] under [title] for [duration].
  ///
  /// Does nothing when [context] is no longer mounted.
  static void show({
    required BuildContext context,
    required String title,
    required String message,
    SnackbarType type = SnackbarType.info,
    Duration duration = const Duration(seconds: 3),
  }) {
    _showOverlaySnackbar(context, title, message, type, duration);
  }

  /// Pushes the message as a dialog route and closes it after [duration].
  static void _showOverlaySnackbar(
    BuildContext context,
    String title,
    String message,
    SnackbarType type,
    Duration duration,
  ) {
    try {
      if (!context.mounted) {
        return;
      }

      bool isDark = false;
      try {
        isDark = Theme.of(context).brightness == Brightness.dark;
      } catch (e) {
        // Without a theme the light colours are used.
      }

      final colors = _getColorsForType(type, isDark);

      showDialog(
        context: context,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.1),
        builder: (dialogContext) {
          // Closes this snackbar only. `Navigator.pop` would close whatever
          // route is on top, which can be the page itself.
          final route = ModalRoute.of(dialogContext);
          void safePop() {
            final navigator = route?.navigator;
            if (route == null || navigator == null || !route.isActive) return;
            try {
              if (route.isCurrent) {
                navigator.pop();
              } else {
                navigator.removeRoute(route);
              }
            } catch (e) {
              // The route is already gone.
            }
          }

          Future.delayed(duration, () {
            safePop();
          });

          return Material(
            color: Colors.transparent,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Dismissible(
                key: UniqueKey(),
                direction: DismissDirection.horizontal,
                onDismissed: (direction) {
                  safePop();
                },
                child: Container(
                  margin: const EdgeInsets.only(
                    bottom: 100,
                    left: 16,
                    right: 16,
                  ),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colors.backgroundColor,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: colors.iconBackgroundColor,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            colors.icon,
                            size: 16,
                            color: colors.iconColor,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: Colors.white,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                message,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? Colors.grey[300]
                                      : Colors.grey[100],
                                ),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () {
                            safePop();
                          },
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.close,
                              size: 16,
                              color: isDark
                                  ? Colors.grey[300]
                                  : Colors.grey[100],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    } catch (e) {
      // No navigator above the context: the message is dropped.
    }
  }

  /// The icon and colours for [type].
  static _SnackbarColors _getColorsForType(SnackbarType type, bool isDark) {
    switch (type) {
      case SnackbarType.info:
        return _SnackbarColors(
          icon: Icons.info_outline,
          iconColor: StatusColors.infoIcon,
          iconBackgroundColor: StatusColors.backgroundDark(StatusColors.blue),
          backgroundColor: isDark
              ? const Color(0xFF2D3748)
              : const Color(0xFF4A5568),
        );
      case SnackbarType.success:
        return _SnackbarColors(
          icon: Icons.check_circle_outline,
          iconColor: StatusColors.successIcon,
          iconBackgroundColor: StatusColors.backgroundDark(StatusColors.green),
          backgroundColor: isDark
              ? const Color(0xFF2D4A3D)
              : const Color(0xFF4A6B5A),
        );
      case SnackbarType.warning:
        return _SnackbarColors(
          icon: Icons.warning_outlined,
          iconColor: StatusColors.warningIcon,
          iconBackgroundColor: StatusColors.backgroundDark(StatusColors.orange),
          backgroundColor: isDark
              ? const Color(0xFF4A3D2D)
              : const Color(0xFF6B5A4A),
        );
      case SnackbarType.error:
        return _SnackbarColors(
          icon: Icons.error_outline,
          iconColor: StatusColors.errorIcon,
          iconBackgroundColor: StatusColors.backgroundDark(StatusColors.red),
          backgroundColor: isDark
              ? const Color(0xFF4A2D2D)
              : const Color(0xFF6B4A4A),
        );
    }
  }

  /// Shows a green success message for 3 seconds.
  static void showSuccess(BuildContext context, String message) {
    show(
      context: context,
      title: 'Success',
      message: message,
      type: SnackbarType.success,
    );
  }

  /// Shows a red error message for 5 seconds.
  static void showError(BuildContext context, String message) {
    show(
      context: context,
      title: 'Error',
      message: message,
      type: SnackbarType.error,
      duration: const Duration(seconds: 5),
    );
  }

  /// Shows a neutral message for 3 seconds.
  static void showInfo(BuildContext context, String message) {
    show(
      context: context,
      title: 'Info',
      message: message,
      type: SnackbarType.info,
    );
  }

  /// Shows an orange warning for 4 seconds.
  static void showWarning(BuildContext context, String message) {
    show(
      context: context,
      title: 'Warning',
      message: message,
      type: SnackbarType.warning,
      duration: const Duration(seconds: 4),
    );
  }

  /// Tells the user that the device has no internet connection.
  static void showOffline(BuildContext context) {
    show(
      context: context,
      title: 'You are offline',
      message:
          'No internet connection. Please check your Wi-Fi or mobile data.',
      type: SnackbarType.error,
      duration: const Duration(seconds: 5),
    );
  }

  /// Tells the user that the Odoo server cannot be reached.
  static void showServerUnreachable(BuildContext context) {
    show(
      context: context,
      title: 'Server unreachable',
      message:
          'Cannot reach the server. Please verify the server URL and your network connection.',
      type: SnackbarType.error,
      duration: const Duration(seconds: 5),
    );
  }

  /// Shows an error message with the title "Network Error".
  static void showNetworkError(BuildContext context, String message) {
    show(
      context: context,
      title: 'Network Error',
      message: message,
      type: SnackbarType.error,
      duration: const Duration(seconds: 5),
    );
  }
}

/// The icon and colours of one [SnackbarType].
class _SnackbarColors {
  final IconData icon;
  final Color iconColor;
  final Color iconBackgroundColor;
  final Color backgroundColor;

  _SnackbarColors({
    required this.icon,
    required this.iconColor,
    required this.iconBackgroundColor,
    required this.backgroundColor,
  });
}
