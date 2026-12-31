import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../forms/mobo_date_picker.dart';

/// From and To date pickers for a filter sheet.
///
/// A start date after the end date outlines both fields in red and shows
/// [rangeError] beneath them. Check [isValid] before applying, so a reversed
/// range is never sent as a filter.
class DateRangeFilterFields extends StatelessWidget {
  final DateTime? startDate;
  final DateTime? endDate;
  final ValueChanged<DateTime?> onStartChanged;
  final ValueChanged<DateTime?> onEndChanged;

  /// Text of the From field while it is empty.
  final String startPlaceholder;

  /// Text of the To field while it is empty.
  final String endPlaceholder;

  const DateRangeFilterFields({
    super.key,
    required this.startDate,
    required this.endDate,
    required this.onStartChanged,
    required this.onEndChanged,
    this.startPlaceholder = 'Select start date',
    this.endPlaceholder = 'Select end date',
  });

  /// Message shown for a reversed range.
  static const String rangeError = 'Start date cannot be after end date';

  /// Whether [start] to [end] is a usable range. Either end may be open.
  static bool isValid(DateTime? start, DateTime? end) {
    if (start == null || end == null) return true;
    return !DateUtils.dateOnly(start).isAfter(DateUtils.dateOnly(end));
  }

  @override
  Widget build(BuildContext context) {
    final hasError = !isValid(startDate, endDate);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildField(
          context,
          hasError: hasError,
          value: startDate,
          label: 'From',
          placeholder: startPlaceholder,
          onTap: () async {
            final date = await MoboDatePicker.show(
              context: context,
              initialDate: startDate ?? DateTime.now(),
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
            );
            if (date != null) onStartChanged(date);
          },
          onClear: () => onStartChanged(null),
        ),
        const SizedBox(height: 8),
        _buildField(
          context,
          hasError: hasError,
          value: endDate,
          label: 'To',
          placeholder: endPlaceholder,
          onTap: () async {
            final date = await MoboDatePicker.show(
              context: context,
              initialDate: endDate ?? DateTime.now(),
              firstDate: startDate ?? DateTime(2000),
              lastDate: DateTime(2100),
            );
            if (date != null) onEndChanged(date);
          },
          onClear: () => onEndChanged(null),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: hasError
              ? const Padding(
                  key: ValueKey('range-error'),
                  padding: EdgeInsets.only(top: 4, left: 4),
                  child: Text(
                    rangeError,
                    style: TextStyle(color: AppTheme.error, fontSize: 12),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildField(
    BuildContext context, {
    required bool hasError,
    required DateTime? value,
    required String label,
    required String placeholder,
    required VoidCallback onTap,
    required VoidCallback onClear,
  }) {
    return DateFilterField(
      text: value != null
          ? '$label: ${DateFormat('MMM dd, yyyy').format(value)}'
          : placeholder,
      isSet: value != null,
      hasError: hasError,
      onTap: onTap,
      onClear: onClear,
    );
  }
}

/// One date field of a filter sheet, showing [text].
///
/// A picked date ([isSet]) is drawn like an active filter chip and gets a clear
/// button; an empty one looks like an unselected option. The height is fixed so
/// the field is the same size either way. The clear button is not an
/// [IconButton], which would stretch the row to its own 48px tap target.
class DateFilterField extends StatelessWidget {
  final String text;
  final bool isSet;
  final bool hasError;
  final VoidCallback onTap;
  final VoidCallback onClear;

  const DateFilterField({
    super.key,
    required this.text,
    required this.isSet,
    required this.onTap,
    required this.onClear,
    this.hasError = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconColor = isDark ? Colors.white70 : Colors.grey[600]!;
    final activeColor = isDark
        ? AppTheme.darkActiveText
        : AppTheme.primaryColor;
    final fill = !isDark
        ? AppTheme.primaryWashSolid
        : (isSet ? AppTheme.darkActiveFill : AppTheme.darkOptionFill);
    final outline = isSet
        ? (isDark
              ? AppTheme.darkActiveBorder
              : AppTheme.primaryColor.withValues(alpha: 0.3))
        : (isDark ? AppTheme.darkOptionBorder : Colors.grey[300]!);
    final borderRadius = BorderRadius.circular(AppRadius.control);

    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: borderRadius,
        side: BorderSide(color: hasError ? AppTheme.error : outline),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: borderRadius,
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.only(left: 14, right: 6),
            child: Row(
              children: [
                HugeIcon(
                  icon: HugeIcons.strokeRoundedCalendar03,
                  size: 16,
                  color: isSet ? activeColor : iconColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: isSet ? FontWeight.w500 : FontWeight.w400,
                      color: isSet ? activeColor : iconColor,
                    ),
                  ),
                ),
                if (isSet)
                  InkResponse(
                    onTap: onClear,
                    radius: 18,
                    child: SizedBox.square(
                      dimension: 32,
                      child: Icon(
                        Icons.clear,
                        size: 16,
                        color: isDark ? activeColor : Colors.grey[600],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
