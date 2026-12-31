import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../../shared/widgets/layout/collapsible_header_layout.dart';

/// An overview card: a count, its title and hint, and a tinted icon.
///
/// Tapping it opens the list the count stands for. Cards are laid out two to a
/// row with [rows].
class DashboardStatCard extends StatelessWidget {
  final String title;
  final Color color;
  final IconData icon;
  final String count;
  final String? subtitle;
  final VoidCallback onTap;

  const DashboardStatCard({
    super.key,
    required this.title,
    required this.color,
    required this.icon,
    required this.count,
    this.subtitle,
    required this.onTap,
  });

  /// Corner radius of the card.
  static const double radius = 12;

  /// The least height of a card, shared with the loading skeleton.
  static const double minHeight = 118;

  /// Gap between cards, across and down.
  static const double gap = 16;

  /// The card surface, shared with the loading skeleton.
  static BoxDecoration decoration(bool isDark, Color color) => BoxDecoration(
    color: isDark ? Colors.grey[850] : Colors.white,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: [
      BoxShadow(
        color: isDark
            ? Colors.black.withValues(alpha: 0.15)
            : color.withValues(alpha: 0.08),
        blurRadius: 6,
        offset: const Offset(0, 2),
      ),
    ],
  );

  /// Lays [cards] out two to a row, each row as tall as its tallest card.
  ///
  /// An odd card out keeps the width of the others.
  static Widget rows(List<Widget> cards) {
    return Column(
      children: [
        for (var i = 0; i < cards.length; i += 2) ...[
          if (i > 0) const SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[i]),
                const SizedBox(width: gap),
                Expanded(
                  child: i + 1 < cards.length
                      ? cards[i + 1]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hint = (subtitle ?? '').trim();

    return DecoratedBox(
      decoration: decoration(isDark, color),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: minHeight),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Shrinks a long count to fit instead of cutting it
                        // off.
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            count,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.grey[300] : Colors.grey[700],
                          ),
                        ),
                        if (hint.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            hint,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? Colors.grey[400]
                                  : Colors.grey[600],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: isDark ? 0.18 : 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 20, color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A grid layout for the cards, with more columns as the screen widens.
  ///
  /// The dashboard uses [rows]; only the layout tests use this one. On a short
  /// screen, such as a phone in landscape, tiles get a fixed height because a
  /// width-derived one would not fit. Given the [itemCount], the cards of an
  /// incomplete last row share that row's width.
  static SliverGridDelegate gridDelegate(
    BuildContext context,
    double width, {
    int itemCount = 0,
  }) {
    final crossAxisCount = width >= 1000
        ? 4
        : width >= 600
        ? 3
        : 2;
    return _FillLastRowGridDelegate(
      itemCount: itemCount,
      crossAxisCount: crossAxisCount,
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: 1.15,
      mainAxisExtent: isCompactHeight(context) ? 150 : null,
    );
  }
}

/// A fixed-column grid whose incomplete last row is shared by the cards in it.
///
/// Every tile keeps the same height, but a lone card spans the row, and two
/// cards in a three-column row take half each.
class _FillLastRowGridDelegate
    extends SliverGridDelegateWithFixedCrossAxisCount {
  const _FillLastRowGridDelegate({
    required this.itemCount,
    required super.crossAxisCount,
    super.mainAxisSpacing,
    super.crossAxisSpacing,
    super.childAspectRatio,
    super.mainAxisExtent,
  });

  final int itemCount;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final base = super.getLayout(constraints) as SliverGridRegularTileLayout;
    return _FillLastRowGridLayout(
      itemCount: itemCount,
      crossAxisCount: base.crossAxisCount,
      mainAxisStride: base.mainAxisStride,
      crossAxisStride: base.crossAxisStride,
      childMainAxisExtent: base.childMainAxisExtent,
      childCrossAxisExtent: base.childCrossAxisExtent,
      reverseCrossAxis: base.reverseCrossAxis,
    );
  }

  @override
  bool shouldRelayout(
    covariant SliverGridDelegateWithFixedCrossAxisCount old,
  ) =>
      super.shouldRelayout(old) ||
      (old is _FillLastRowGridDelegate && old.itemCount != itemCount);
}

/// The tile positions of [_FillLastRowGridDelegate].
class _FillLastRowGridLayout extends SliverGridRegularTileLayout {
  const _FillLastRowGridLayout({
    required this.itemCount,
    required super.crossAxisCount,
    required super.mainAxisStride,
    required super.crossAxisStride,
    required super.childMainAxisExtent,
    required super.childCrossAxisExtent,
    required super.reverseCrossAxis,
  });

  final int itemCount;

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final inLastRow = itemCount % crossAxisCount;
    final firstOfLastRow = itemCount - inLastRow;
    // Full rows, and a last row that is full too, are the regular grid.
    if (inLastRow == 0 || index < firstOfLastRow || index >= itemCount) {
      return super.getGeometryForChildIndex(index);
    }

    final gap = crossAxisStride - childCrossAxisExtent;
    final rowWidth =
        crossAxisCount * childCrossAxisExtent + (crossAxisCount - 1) * gap;
    final width = (rowWidth - (inLastRow - 1) * gap) / inLastRow;
    final start = (index - firstOfLastRow) * (width + gap);

    return SliverGridGeometry(
      scrollOffset: (index ~/ crossAxisCount) * mainAxisStride,
      crossAxisOffset: reverseCrossAxis ? rowWidth - start - width : start,
      mainAxisExtent: childMainAxisExtent,
      crossAxisExtent: width,
    );
  }
}
