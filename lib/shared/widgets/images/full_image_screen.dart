import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../core/theme/app_theme.dart';

/// Full-screen image viewer with pinch and double-tap zoom.
///
/// The bar shows [imageName], with [title] under it when both are set and
/// differ, or [title] alone when there is no name. Data that cannot be decoded
/// shows an error icon.
///
/// `shared/widgets/full_image_screen.dart` has a simpler widget of the same
/// name, which the app's router opens.
class FullImageScreen extends StatefulWidget {
  final Uint8List imageBytes;
  final String? title;
  final String? imageName;

  const FullImageScreen({
    super.key,
    required this.imageBytes,
    this.title,
    this.imageName,
  });

  @override
  State<FullImageScreen> createState() => _FullImageScreenState();
}

/// Handles the double-tap zoom.
class _FullImageScreenState extends State<FullImageScreen> {
  final TransformationController _transformationController =
      TransformationController();

  /// Where the last double tap landed, which `onDoubleTap` itself does not
  /// tell.
  TapDownDetails? _doubleTapDetails;
  static const double _zoomScale = 2.5;

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  /// Zooms in around the tapped point, or back out when already zoomed.
  void _handleDoubleTap() {
    final matrix = _transformationController.value;
    if (matrix != Matrix4.identity()) {
      _transformationController.value = Matrix4.identity();
    } else if (_doubleTapDetails != null) {
      final position = _doubleTapDetails!.localPosition;
      _transformationController.value = Matrix4.identity()
        ..translate(
          -position.dx * (_zoomScale - 1),
          -position.dy * (_zoomScale - 1),
        )
        ..scale(_zoomScale);
    }
  }

  String _getDisplayTitle() {
    if (widget.imageName != null && widget.imageName!.isNotEmpty) {
      return widget.imageName!;
    }
    return widget.title ?? 'Image';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayTitle = _getDisplayTitle();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              displayTitle,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            if (widget.title != null &&
                widget.imageName != null &&
                widget.title != widget.imageName)
              Text(
                widget.title!,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black,
                ),
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: Icon(
            HugeIcons.strokeRoundedArrowLeft01,
            color: isDark ? Colors.white : Colors.black,
          ),
        ),
        backgroundColor: isDark ? Colors.grey[900] : Colors.grey[50],
        foregroundColor: Theme.of(context).primaryColor,
        elevation: 0,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            GestureDetector(
              onDoubleTapDown: (details) => _doubleTapDetails = details,
              onDoubleTap: _handleDoubleTap,
              child: SizedBox.expand(
                child: InteractiveViewer(
                  transformationController: _transformationController,
                  minScale: 1.0,
                  maxScale: 5.0,
                  boundaryMargin: EdgeInsets.zero,
                  constrained: true,
                  child: Image.memory(
                    widget.imageBytes,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => Center(
                      child: Icon(
                        Icons.error,
                        color: isDark
                            ? StatusColors.errorIcon
                            : StatusColors.red,
                        size: 48,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
