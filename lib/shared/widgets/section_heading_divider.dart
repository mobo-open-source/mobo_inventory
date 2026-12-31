import 'package:flutter/material.dart';

/// The thin grey line under a section heading inside a card.
///
/// [gapAbove] and [gapBelow] space it from the heading and the content. Set
/// [bleed] to the card's own side padding to make the line run the full width
/// of the card instead of stopping short of each side.
class SectionHeadingDivider extends StatelessWidget {
  final double gapAbove;
  final double gapBelow;
  final double bleed;

  const SectionHeadingDivider({
    super.key,
    this.gapAbove = 10,
    this.gapBelow = 12,
    this.bleed = 0,
  });

  /// Line colour: `grey[200]`, or `grey[700]` in dark mode.
  static Color color(bool isDark) =>
      isDark ? Colors.grey[700]! : Colors.grey[200]!;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.only(top: gapAbove, bottom: gapBelow),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth + bleed * 2;
          return SizedBox(
            height: 1,
            child: OverflowBox(
              minWidth: width,
              maxWidth: width,
              child: Divider(height: 1, thickness: 1, color: color(isDark)),
            ),
          );
        },
      ),
    );
  }
}
