import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

/// Pill that names the current grouping above a list.
///
/// It matches the `ActiveFiltersBadge` it sits beside: black with white text,
/// inverted in dark mode, and the same height.
class GroupByPill extends StatelessWidget {
  final String label;
  final ThemeData theme;

  const GroupByPill({super.key, required this.label, required this.theme});

  @override
  Widget build(BuildContext context) {
    final isDark = theme.brightness == Brightness.dark;
    final foreground = isDark ? Colors.black : Colors.white;
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isDark ? Colors.white : Colors.black,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HugeIcon(
            icon: HugeIcons.strokeRoundedLayer,
            size: 16,
            color: foreground,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }
}
