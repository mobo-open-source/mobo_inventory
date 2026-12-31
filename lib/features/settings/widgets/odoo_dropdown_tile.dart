import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

/// Settings row showing one value out of a list of Odoo options.
class OdooDropdownTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final String? selectedValue;
  final List<Map<String, dynamic>> options;
  final bool isLoading;
  final Function(String?)? onChanged;
  final String displayKey;
  final String valueKey;
  final DateTime? lastUpdated;

  /// Shows the selected value as plain text instead of a dropdown. Defaults to
  /// true: language and timezone come from the Odoo user and are not editable
  /// from the app, so [onChanged] is only used when this is explicitly set to
  /// false.
  final bool isReadOnly;

  const OdooDropdownTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selectedValue,
    required this.options,
    required this.isLoading,
    this.onChanged,
    required this.displayKey,
    required this.valueKey,
    this.lastUpdated,
    this.isReadOnly = true,
  });

  /// Returns how long ago [dt] was, or its date after a day.
  String _formatLastUpdated(DateTime? dt) {
    if (dt == null) return '';
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} hr ago';
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bool hasCurrent = options.any(
      (option) => option[valueKey] == selectedValue,
    );
    final List<Map<String, dynamic>> effectiveOptions = hasCurrent
        ? options
        : [
            {valueKey: selectedValue, displayKey: selectedValue},
            ...options,
          ];

    final currentOption = effectiveOptions.firstWhere(
      (option) => option[valueKey] == selectedValue,
      orElse: () => {valueKey: selectedValue, displayKey: selectedValue},
    );
    final String selectedDisplayText =
        (currentOption[displayKey] ??
                currentOption[valueKey] ??
                selectedValue ??
                '')
            .toString();

    return ListTile(
      leading: Icon(
        icon,
        color: isDark ? Colors.white : Colors.black,
        size: 22,
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w500,
          color: isDark ? Colors.white : Colors.black87,
        ),
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 12,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
          if (lastUpdated != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Last updated • ${_formatLastUpdated(lastUpdated)}',
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? Colors.grey[500] : Colors.grey[500],
                ),
              ),
            ),
        ],
      ),
      trailing: (isLoading && options.isEmpty)
          ? const SizedBox(
              width: 140,
              height: 32,
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          : isReadOnly
          ? ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * .38,
              ),
              child: Text(
                selectedDisplayText,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 14,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
            )
          : SizedBox(
              width: MediaQuery.of(context).size.width * .35,
              child: DropdownButton<String>(
                isExpanded: true,
                value:
                    effectiveOptions.any(
                      (option) => option[valueKey] == selectedValue,
                    )
                    ? selectedValue
                    : null,
                onChanged: onChanged,
                underline: const SizedBox(),
                icon: Icon(
                  Icons.keyboard_arrow_down_sharp,
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                ),
                borderRadius: BorderRadius.circular(AppRadius.lg),
                elevation: 4,
                menuMaxHeight: 320,
                dropdownColor: isDark
                    ? AppTheme.darkPopupSurface
                    : Colors.white,
                selectedItemBuilder: (context) {
                  return effectiveOptions.map((option) {
                    final String displayText =
                        (option[displayKey] ?? option[valueKey] ?? '')
                            .toString();
                    return Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        displayText,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                    );
                  }).toList();
                },
                items: effectiveOptions.map((Map<String, dynamic> option) {
                  final String displayText =
                      (option[displayKey] ?? option[valueKey] ?? '').toString();

                  return DropdownMenuItem<String>(
                    value: option[valueKey],
                    child: Text(
                      displayText,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    );
  }
}
