import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// One bordered label and value box in the field rows of a [StatusInfoCard].
class StatusInfoField {
  final IconData? icon;
  final String label;
  final String value;

  const StatusInfoField({this.icon, required this.label, required this.value});
}

/// Header card at the top of a detail screen.
///
/// Shows the title with a status badge beside it, an optional subtitle, and the
/// [fields] underneath, two per row.
class StatusInfoCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String statusLabel;
  final Color statusColor;
  final List<StatusInfoField> fields;

  const StatusInfoCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.statusLabel,
    required this.statusColor,
    this.fields = const [],
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppTheme.cardDecoration(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryColor,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 13,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              StatusColors.buildStatusBadge(
                statusLabel,
                statusColor,
                isDark: isDark,
              ),
            ],
          ),
          ..._buildFieldRows(isDark),
        ],
      ),
    );
  }

  /// Lays the fields out two per row; an odd last field keeps its half width.
  List<Widget> _buildFieldRows(bool isDark) {
    final rows = <Widget>[];
    for (var i = 0; i < fields.length; i += 2) {
      final left = fields[i];
      final right = i + 1 < fields.length ? fields[i + 1] : null;
      rows.add(const SizedBox(height: 16));
      rows.add(
        Row(
          children: [
            Expanded(child: _buildField(left, isDark)),
            if (right != null) ...[
              const SizedBox(width: 12),
              Expanded(child: _buildField(right, isDark)),
            ] else
              const Spacer(),
          ],
        ),
      );
    }
    return rows;
  }

  static const double _iconSize = 16;
  static const double _iconGap = 8;

  /// Draws one field, with the value lined up under the label text, not the
  /// icon.
  Widget _buildField(StatusInfoField field, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[850] : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.grey[800]! : Colors.grey[200]!,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (field.icon != null) ...[
                Icon(
                  field.icon,
                  size: _iconSize,
                  color: isDark ? Colors.grey[400] : Colors.grey[700],
                ),
                const SizedBox(width: _iconGap),
              ],
              Expanded(
                child: Text(
                  field.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: EdgeInsets.only(
              left: field.icon != null ? _iconSize + _iconGap : 0,
            ),
            child: Text(
              field.value,
              style: TextStyle(
                fontSize: 14,
                color: isDark ? Colors.white : Colors.black87,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
