import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hugeicons/hugeicons.dart';

/// Shows an image from Odoo, or a placeholder icon when there is none.
///
/// Takes the picture as raw [imageBytes] or as the [imageBase64] text Odoo
/// returns; [imageBytes] wins when both are set. SVG images, which Odoo uses
/// for generated avatars, are drawn as well. Empty data, `'false'` or text that
/// is not base64 shows [fallbackIcon], a user icon by default. Set
/// [borderRadius] to half of [size] for a round avatar.
class OdooAvatar extends StatelessWidget {
  final String? imageBase64;
  final Uint8List? imageBytes;
  final double size;
  final double iconSize;
  final BoxFit fit;
  final Color? placeholderColor;
  final Color? iconColor;
  final BorderRadius? borderRadius;
  final dynamic fallbackIcon;

  const OdooAvatar({
    super.key,
    this.imageBase64,
    this.imageBytes,
    this.size = 40.0,
    this.iconSize = 20.0,
    this.fit = BoxFit.cover,
    this.placeholderColor,
    this.iconColor,
    this.borderRadius,
    this.fallbackIcon,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectivePlaceholderColor =
        placeholderColor ?? (isDark ? Colors.grey[700] : Colors.grey[300]);
    final effectiveIconColor =
        iconColor ?? (isDark ? Colors.grey[400] : Colors.grey[600]);

    Widget content;

    if (imageBytes != null && imageBytes!.isNotEmpty) {
      content = _buildImageFromBytes(
        imageBytes!,
        effectivePlaceholderColor!,
        effectiveIconColor!,
      );
    } else if (imageBase64 != null &&
        imageBase64!.isNotEmpty &&
        imageBase64 != 'false') {
      try {
        final cleanedBase64 = imageBase64!.replaceAll(RegExp(r'\s+'), '');
        final decodedBytes = const Base64Decoder().convert(cleanedBase64);
        content = _buildImageFromBytes(
          decodedBytes,
          effectivePlaceholderColor!,
          effectiveIconColor!,
        );
      } catch (e) {
        content = _buildPlaceholder(
          effectivePlaceholderColor!,
          effectiveIconColor!,
        );
      }
    } else {
      content = _buildPlaceholder(
        effectivePlaceholderColor!,
        effectiveIconColor!,
      );
    }

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: content);
    }
    return content;
  }

  /// Draws [bytes] as an SVG or a bitmap, judging by their first 100 bytes.
  Widget _buildImageFromBytes(
    Uint8List bytes,
    Color placeholderColor,
    Color iconColor,
  ) {
    bool isSvg = false;
    if (bytes.length > 10) {
      try {
        final head = utf8.decode(
          bytes.sublist(0, math.min(100, bytes.length)),
          allowMalformed: true,
        );
        if (head.contains('<svg')) {
          isSvg = true;
        }
      } catch (_) {
        // Not readable as text, so it is drawn as a bitmap.
      }
    }

    if (isSvg) {
      return SvgPicture.memory(
        bytes,
        width: size,
        height: size,
        fit: fit,
        placeholderBuilder: (context) =>
            _buildPlaceholder(placeholderColor, iconColor),
      );
    } else {
      return Image.memory(
        bytes,
        width: size,
        height: size,
        fit: fit,
        errorBuilder: (context, error, stackTrace) =>
            _buildPlaceholder(placeholderColor, iconColor),
      );
    }
  }

  Widget _buildPlaceholder(Color color, Color iconColor) {
    return Container(
      width: size,
      height: size,
      color: color,
      child: Center(
        child: Icon(
          fallbackIcon ?? HugeIcons.strokeRoundedUser,
          size: iconSize,
          color: iconColor,
        ),
      ),
    );
  }
}
