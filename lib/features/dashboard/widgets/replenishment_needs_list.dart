import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';
import '../../../core/theme/app_theme.dart';
import '../models/replenishment_need.dart';
import 'dashboard_empty_card.dart';

/// The dashboard's Products Needing Replenishment section.
class ReplenishmentNeedsList extends StatelessWidget {
  final List<ReplenishmentNeed> items;
  final bool isLoading;
  final VoidCallback? onSeeAll;

  const ReplenishmentNeedsList({
    super.key,
    required this.items,
    this.isLoading = false,
    this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Products Needing Replenishment',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : AppTheme.textPrimary,
              ),
            ),
            const Spacer(),
            if (onSeeAll != null)
              TextButton(onPressed: onSeeAll, child: const Text('See all')),
          ],
        ),
        const SizedBox(height: 12),
        if (isLoading && items.isEmpty)
          _shimmerList(context)
        else if (items.isEmpty)
          const DashboardEmptyCard(
            icon: Icons.check_circle_outline_rounded,
            title: 'Nothing to replenish',
            subtitle: 'All products are above minimum stock',
          )
        else
          // Stacked, so each card has the full width for the product's name.
          ListView.separated(
            physics: const NeverScrollableScrollPhysics(),
            shrinkWrap: true,
            // Unclipped, so the cards' shadows aren't cut at the edges.
            clipBehavior: Clip.none,
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (ctx, i) => _tile(context, items[i]),
          ),
      ],
    );
  }

  /// Formats a quantity, grouped in thousands: `-76,660`.
  ///
  /// Whole ones have no decimals, fractional ones (kg, m) have two.
  static String _qty(double v) {
    final fixed = v == v.roundToDouble()
        ? v.abs().toStringAsFixed(0)
        : v.abs().toStringAsFixed(2);
    final parts = fixed.split('.');
    final digits = parts[0];
    final grouped = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
      grouped.write(digits[i]);
    }
    final decimals = parts.length > 1 ? '.${parts[1]}' : '';
    return '${v < 0 ? '-' : ''}$grouped$decimals';
  }

  /// One product to reorder: its location, quantities and stock-level bar.
  Widget _tile(BuildContext context, ReplenishmentNeed n) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.cardDecoration(isDark),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.inventory_2_outlined,
              color: AppTheme.primaryColor,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            n.productName,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primaryColor,
                            ),
                          ),
                          if (n.locationName.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              n.locationName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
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
                    _toOrderPill(n),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _metric(context, 'On hand', n.onHand)),
                    Expanded(child: _metric(context, 'Forecast', n.forecast)),
                    Expanded(child: _metric(context, 'Min', n.minQty)),
                    if (n.maxQty > 0)
                      Expanded(child: _metric(context, 'Max', n.maxQty)),
                  ],
                ),
                const SizedBox(height: 10),
                _stockLevelBar(context, n),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The quantity to order in a filled pill, with "To Order" beneath it.
  Widget _toOrderPill(ReplenishmentNeed n) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 110),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor,
              borderRadius: BorderRadius.circular(20),
            ),
            // A long quantity scales down rather than widening the pill.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _qty(n.toOrder),
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'To Order',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppTheme.primaryColor,
            ),
          ),
        ],
      ),
    );
  }

  /// A labelled quantity, the value beneath the label.
  Widget _metric(BuildContext context, String label, double value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? Colors.grey[400]! : Colors.grey[600]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                // Faded: solid, this grey looks darker than the thin label.
                color: muted.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Padding(
          // Lines up with the label, past the dot (4) and its gap (6).
          padding: const EdgeInsets.only(left: 10),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _qty(value),
              maxLines: 1,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : AppTheme.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Shows how far the forecast is towards the rule's maximum, or towards its
  /// minimum when no maximum is set.
  ///
  /// Brand colour below the minimum, orange under half, green otherwise. It
  /// uses the forecast because that is what Odoo reorders on.
  Widget _stockLevelBar(BuildContext context, ReplenishmentNeed n) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final double target = n.maxQty > 0
        ? n.maxQty
        : (n.minQty > 0 ? n.minQty : 1);
    final double pct = (n.forecast / target).clamp(0.0, 1.0);
    final Color barColor = n.forecast < n.minQty
        ? AppTheme.primaryColor
        : (pct < 0.5 ? StatusColors.orange : StatusColors.green);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: LinearProgressIndicator(
        minHeight: 6,
        value: pct,
        color: barColor,
        backgroundColor: isDark ? Colors.white12 : Colors.grey[200],
      ),
    );
  }

  Widget _shimmerList(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Shimmer.fromColors(
      baseColor: AppTheme.shimmerBase(isDark),
      highlightColor: AppTheme.shimmerHighlight(isDark),
      child: Column(
        children: List.generate(3, (i) => i)
            .map(
              (_) => Container(
                margin: const EdgeInsets.only(bottom: 12),
                height: 120,
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[850] : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}
