import 'package:flutter/material.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import '../../../core/theme/app_theme.dart';

/// Loading animation, shown in place or as an overlay that blocks the screen.
///
/// With [overlay] it dims everything behind it and shows the animation and
/// [message] in a card; put it in a [Stack] above the content to block.
/// [barrierDismissible] then lets a tap on the dimmed area pop the current
/// route. [reduceMotion] shows a still hourglass icon instead of the animation.
class LoadingWidget extends StatelessWidget {
  const LoadingWidget({
    super.key,
    this.message,
    this.color,
    this.size = 40,
    this.variant = LoadingVariant.staggeredDots,
    this.reduceMotion = false,
    this.overlay = false,
    this.barrierDismissible = false,
  });

  final String? message;

  final Color? color;

  final double size;

  final LoadingVariant variant;

  final bool reduceMotion;

  final bool overlay;

  final bool barrierDismissible;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final resolvedColor = color ?? theme.primaryColor;

    final loader = _buildLoader(resolvedColor, isDark);

    if (!overlay) return loader;

    return Stack(
      children: [
        Semantics(
          container: true,
          label: 'Loading overlay',
          child: ModalBarrier(
            dismissible: barrierDismissible,
            color: Colors.black.withValues(alpha: 0.2),
          ),
        ),

        Center(
          child: Card(
            color: isDark ? AppTheme.darkSurface : Colors.white,
            elevation: 0,
            shadowColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _buildAnimated(resolvedColor, isDark),
                  if (message != null && message!.trim().isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      message!,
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
      ],
    );
  }

  /// The in-place form: the animation with the message under it.
  Widget _buildLoader(Color resolvedColor, bool isDark) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildAnimated(resolvedColor, isDark),
          if (message != null && message!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              message!,
              style: TextStyle(
                color: isDark ? Colors.grey[300] : Colors.black87,
                fontSize: 14,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  /// The animation of the chosen [variant], or a still icon with
  /// [reduceMotion].
  Widget _buildAnimated(Color resolvedColor, bool isDark) {
    if (reduceMotion) {
      return Icon(
        Icons.hourglass_empty_rounded,
        color: resolvedColor,
        size: size,
      );
    }

    switch (variant) {
      case LoadingVariant.fourRotatingDots:
        return LoadingAnimationWidget.fourRotatingDots(
          color: resolvedColor,
          size: size,
        );
      case LoadingVariant.staggeredDots:
        return LoadingAnimationWidget.staggeredDotsWave(
          color: resolvedColor,
          size: size,
        );
    }
  }
}

/// The animation a [LoadingWidget] plays.
enum LoadingVariant { staggeredDots, fourRotatingDots }
