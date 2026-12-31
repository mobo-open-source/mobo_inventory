import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';
import 'dashboard_stat_card.dart';
import '../../../core/theme/app_theme.dart';

/// Placeholder for the overview cards while their counts load.
///
/// Matches the size and surface of [DashboardStatCard], so nothing jumps when
/// they arrive.
class DashboardStatsShimmer extends StatelessWidget {
  const DashboardStatsShimmer({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final shimmerBase = AppTheme.shimmerBase(isDark);

    Widget bar(double width, double height, double radius) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: shimmerBase,
        borderRadius: BorderRadius.circular(radius),
      ),
    );

    Widget card() => Container(
      constraints: const BoxConstraints(minHeight: DashboardStatCard.minHeight),
      padding: const EdgeInsets.all(14),
      decoration: DashboardStatCard.decoration(isDark, Colors.black),
      child: Shimmer.fromColors(
        baseColor: shimmerBase,
        highlightColor: AppTheme.shimmerHighlight(isDark),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(48, 22, 6),
                  const SizedBox(height: 8),
                  bar(96, 15, 4),
                  const SizedBox(height: 6),
                  bar(80, 11, 4),
                ],
              ),
            ),
            const SizedBox(width: 8),
            bar(36, 36, 10),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: DashboardStatCard.rows([for (var i = 0; i < 4; i++) card()]),
    );
  }
}
