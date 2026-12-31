import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../loaders/loading_widget.dart';

/// Blocking loading dialog over the whole app.
///
/// The user cannot dismiss it, so every [show] needs a [hide], also when the
/// work fails.
class LoadingDialog {
  /// The loading dialogs showing, newest last.
  ///
  /// [hide] closes one of these rather than whatever route is on top, which can
  /// be another dialog or the page itself.
  static final List<Route<void>> _open = [];

  /// Opens the dialog with an optional [message] under the animation.
  static void show(BuildContext context, {String? message}) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.2),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (ctx) => PopScope(
        canPop: false,
        child: Center(
          child: IntrinsicWidth(
            child: Card(
              color: isDark ? AppTheme.darkSurface : Colors.white,
              elevation: 0,
              shadowColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 22,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    LoadingWidget(
                      color: theme.primaryColor,
                      size: 48,
                      variant: LoadingVariant.staggeredDots,
                    ),
                    if (message != null && message.trim().isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: isDark ? Colors.grey[300] : Colors.black87,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _open.add(route);
    navigator.push(route).whenComplete(() => _open.remove(route));
  }

  /// Closes the newest loading dialog; does nothing when none is showing.
  static void hide(BuildContext context) {
    while (_open.isNotEmpty) {
      final route = _open.removeLast();
      final navigator = route.navigator;
      if (!route.isActive || navigator == null) continue;
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
      return;
    }
  }
}
