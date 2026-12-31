import 'package:dropdown_search/dropdown_search.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../../core/const/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../design/mobo_tokens.dart';
import 'field_label.dart';

/// Labelled single-select dropdown with a search box in its popup.
///
/// Built on [DropdownSearch]. [displayText] gives an option's label and
/// [compareFn] decides whether two options are the same (`==` when null). Set
/// [showSearch] to false for a short list. [isLoading] shows a spinner in the
/// field while the options load.
class MoboSearchDropdownField<T> extends StatelessWidget {
  final String label;
  final bool isRequired;
  final T? selectedItem;
  final List<T> items;
  final String Function(T) displayText;
  final ValueChanged<T?> onChanged;
  final String hintText;
  final bool isDark;
  final bool isLoading;
  final String searchHint;
  final bool showSearch;
  final bool Function(T, T)? compareFn;

  /// Draws the field like the `MoboFormField`s of a `MoboFormCard`: a small
  /// grey label, a 50px box and an upright hint.
  final bool compact;

  const MoboSearchDropdownField({
    super.key,
    required this.label,
    required this.items,
    required this.displayText,
    required this.onChanged,
    required this.isDark,
    this.selectedItem,
    this.isRequired = false,
    this.hintText = 'Select...',
    this.isLoading = false,
    this.searchHint = 'Search...',
    this.showSearch = true,
    this.compareFn,
    this.compact = false,
  });

  /// [items] with the current selection moved to the top.
  List<T> get _orderedItems {
    final selected = selectedItem;
    if (selected == null) return items;
    bool same(T a) => compareFn?.call(a, selected) ?? a == selected;
    final index = items.indexWhere(same);
    if (index <= 0) return items;
    return [items[index], ...items.where((e) => !same(e))];
  }

  @override
  Widget build(BuildContext context) {
    final items = _orderedItems;
    final bgColor = isDark ? Colors.grey[850]! : AppTheme.inputFill;
    final textColor = isDark ? Colors.white : Colors.black87;
    final hintColor = isDark ? Colors.grey[400]! : Colors.grey[600]!;
    final iconColor = isDark ? Colors.grey[400]! : Colors.grey[600]!;
    final popupBg = isDark ? AppTheme.darkPopupSurface : Colors.white;
    final searchFill = isDark ? Colors.grey[850]! : const Color(0xFFF3F4F6);
    final hintStyle = compact
        ? AppTheme.fieldHintStyle(isDark)
        : GoogleFonts.manrope(
            fontSize: 16,
            fontWeight: FontWeight.w400,
            color: hintColor,
            fontStyle: FontStyle.italic,
          );
    final valueStyle = compact
        ? AppTheme.fieldValueStyle(isDark)
        : GoogleFonts.manrope(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: textColor,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (compact) ...[
          FieldLabel(label, isRequired: isRequired),
          const SizedBox(height: 10),
        ] else ...[
          _buildLabel(),
          const SizedBox(height: 8),
        ],
        DropdownSearch<T>(
          items: items,
          selectedItem: selectedItem,
          onChanged: onChanged,
          itemAsString: displayText,
          compareFn: compareFn,

          dropdownBuilder: (context, selected) {
            if (isLoading) {
              return Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: primaryColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text('Loading...', style: hintStyle),
                ],
              );
            }
            return Text(
              selected != null ? displayText(selected) : hintText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: selected == null ? hintStyle : valueStyle,
            );
          },

          // A 40px button, so it does not stretch the field past 56px.
          dropdownButtonProps: DropdownButtonProps(
            icon: compact
                ? Icon(
                    HugeIcons.strokeRoundedArrowDown01,
                    size: 22,
                    color: AppTheme.fieldIconColor(isDark),
                  )
                : Icon(Icons.keyboard_arrow_down_rounded, color: iconColor),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          ),

          dropdownDecoratorProps: DropDownDecoratorProps(
            textAlignVertical: TextAlignVertical.center,
            // dropdownBuilder draws the hint. The compact style passes it here
            // too, because it gives the box the height of a text field.
            dropdownSearchDecoration: compact
                ? AppTheme.fieldDecoration(isDark, hintText: hintText)
                : InputDecoration(
                    isDense: true,
                    constraints: const BoxConstraints(
                      minHeight: MoboSpacing.fieldMinHeight,
                      maxHeight: MoboSpacing.fieldMinHeight,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    filled: true,
                    fillColor: bgColor,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: AppTheme.restingBorderSide(isDark),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: AppTheme.restingBorderSide(isDark),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: const BorderRadius.all(Radius.circular(12)),
                      borderSide: BorderSide(color: primaryColor, width: 1.5),
                    ),
                    disabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: AppTheme.restingBorderSide(isDark),
                    ),
                  ),
          ),

          popupProps: PopupProps.menu(
            containerBuilder: (ctx, popupWidget) =>
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  builder: (context, value, child) => Opacity(
                    opacity: value,
                    child: Transform.translate(
                      offset: Offset(0, -8 * (1 - value)),
                      child: Transform.scale(
                        scale: 0.96 + 0.04 * value,
                        alignment: Alignment.topCenter,
                        child: child,
                      ),
                    ),
                  ),
                  child: popupWidget,
                ),
            showSearchBox: showSearch,
            searchFieldProps: TextFieldProps(
              style: GoogleFonts.manrope(fontSize: 14, color: textColor),
              decoration: InputDecoration(
                hintText: searchHint,
                hintStyle: GoogleFonts.manrope(fontSize: 14, color: hintColor),
                filled: true,
                fillColor: searchFill,
                prefixIcon: Icon(Icons.search, size: 20, color: iconColor),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: primaryColor, width: 1.5),
                ),
              ),
            ),
            menuProps: MenuProps(
              backgroundColor: popupBg,
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            // 68px for the search box, 8px of padding and 52px per item. An
            // empty list keeps room for its message.
            constraints: BoxConstraints(
              maxHeight: items.isEmpty
                  ? (showSearch ? 184.0 : 96.0)
                  : ((showSearch ? 68.0 : 8.0) + 8.0 + items.length * 52.0)
                        .clamp(72.0, 320.0),
            ),
            emptyBuilder: (context, searchEntry) => Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 16,
                ),
                child: Text(
                  searchEntry.isNotEmpty
                      ? 'No results for "$searchEntry"'
                      : 'No data found',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.manrope(
                    fontSize: 13,
                    color: isDark ? Colors.grey[500] : Colors.grey[500],
                  ),
                ),
              ),
            ),
            itemBuilder: (context, item, isSelected) {
              final index = items.indexOf(item);
              final delay = (index < 0 ? 0 : index) * 30;
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: Duration(milliseconds: 160 + delay),
                curve: Curves.easeOut,
                builder: (context, value, child) => Opacity(
                  opacity: value,
                  child: Transform.translate(
                    offset: Offset(0, 10 * (1 - value)),
                    child: child,
                  ),
                ),
                child: Container(
                  color: isSelected
                      ? (isDark
                            ? Colors.white.withValues(alpha: 0.07)
                            : Colors.grey[100])
                      : Colors.transparent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          displayText(item),
                          style: GoogleFonts.manrope(
                            fontSize: 14,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: isSelected
                                ? primaryColor
                                : (isDark ? Colors.white : Colors.black87),
                          ),
                        ),
                      ),
                      if (isSelected)
                        Icon(
                          Icons.check_rounded,
                          color: primaryColor,
                          size: 18,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildLabel() {
    return Text.rich(
      TextSpan(
        text: label,
        style: GoogleFonts.manrope(
          fontSize: 16,
          fontWeight: FontWeight.normal,
          color: isDark ? Colors.white : AppTheme.textPrimary,
        ),
        children: isRequired
            ? const [
                TextSpan(
                  text: ' *',
                  style: TextStyle(
                    color: StatusColors.red,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ]
            : null,
      ),
    );
  }
}
