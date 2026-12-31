import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

/// Sweeps a highlight across [child] while content loads.
///
/// Only the painted parts of [child] take the effect, so give it solid shapes.
/// [duration] is the time of one sweep. This is not the `Shimmer` of the
/// `shimmer` package, which other widgets use; a file that needs both must
/// import one of them with a prefix.
class Shimmer extends StatefulWidget {
  final Widget child;
  final Duration duration;
  const Shimmer({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 1200),
  });

  @override
  State<Shimmer> createState() => _ShimmerState();
}

/// Runs the repeating sweep animation.
class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = AppTheme.shimmerBase(isDark);
    final highlight = AppTheme.shimmerHighlight(isDark);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return ShaderMask(
          shaderCallback: (rect) {
            final gradient = LinearGradient(
              colors: [base, highlight, base],
              stops: const [0.3, 0.5, 0.7],
              begin: Alignment(-1 - 2, 0),
              end: Alignment(1 + 2, 0),
              transform: _SlidingGradientTransform(
                slidePercent: _controller.value,
              ),
            );
            return gradient.createShader(rect);
          },
          blendMode: BlendMode.srcATop,
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// Moves the gradient across the child as [slidePercent] goes from 0 to 1.
class _SlidingGradientTransform extends GradientTransform {
  final double slidePercent;
  const _SlidingGradientTransform({required this.slidePercent});

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    return Matrix4.translationValues(
      bounds.width * (slidePercent * 2 - 1),
      0.0,
      0.0,
    );
  }
}

/// Rounded placeholder block with the [Shimmer] effect.
class SkeletonBox extends StatelessWidget {
  final double height;
  final double width;
  final BorderRadiusGeometry borderRadius;
  const SkeletonBox({
    super.key,
    required this.height,
    required this.width,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = isDark ? Colors.grey[800]! : Colors.grey[200]!;
    return ClipRRect(
      borderRadius: borderRadius,
      child: Shimmer(
        child: Container(height: height, width: width, color: color),
      ),
    );
  }
}

/// Placeholder for one line of text.
class SkeletonLine extends StatelessWidget {
  final double width;
  final double height;
  const SkeletonLine({
    super.key,
    this.width = double.infinity,
    this.height = 14,
  });

  @override
  Widget build(BuildContext context) {
    return SkeletonBox(
      height: height,
      width: width,
      borderRadius: BorderRadius.circular(4),
    );
  }
}
