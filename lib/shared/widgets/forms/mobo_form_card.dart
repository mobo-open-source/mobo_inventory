import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// Titled card that groups the related fields of a form.
///
/// Draws the [title], a thin line, then the [children] with [spacing] between
/// them.
class MoboFormCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final double spacing;

  const MoboFormCard({
    super.key,
    required this.title,
    required this.children,
    this.spacing = 10,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: AppTheme.cardDecoration(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppTheme.labelColor(isDark),
              ),
            ),
          ),
          Divider(
            height: 1,
            color: isDark ? Colors.grey[700] : Colors.grey[200],
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: spacing,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}
