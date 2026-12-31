import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:flutter_typeahead/flutter_typeahead.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/const/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import 'field_label.dart';

/// Labelled single-select dropdown that is searched by typing in the field
/// itself.
///
/// Looks like `MoboSearchDropdownField`, which has a separate search box in its
/// popup. [displayText] gives an option's label and [compareFn] decides whether
/// two options are the same (`==` when null). [onChanged] gets null when the
/// user clears the field. [searchHint] has no effect; the field shows
/// [hintText].
class MoboTypeaheadDropdownField<T> extends StatefulWidget {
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
  final bool Function(T, T)? compareFn;

  /// Draws the field like the `MoboFormField`s of a `MoboFormCard`.
  ///
  /// That means a small grey label, a 50px box, an upright hint, and the
  /// chevron still showing next to the clear button once a value is chosen.
  final bool compact;

  const MoboTypeaheadDropdownField({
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
    this.compareFn,
    this.compact = false,
  });

  @override
  State<MoboTypeaheadDropdownField<T>> createState() =>
      _MoboTypeaheadDropdownFieldState<T>();
}

/// Keeps the field's text in step with the selected option.
class _MoboTypeaheadDropdownFieldState<T>
    extends State<MoboTypeaheadDropdownField<T>> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  /// Whether the user has typed since the field gained focus.
  ///
  /// Until then the text is only the label of the current selection, so it is
  /// not used as a query and the field opens on the full list.
  bool _hasTypedSinceFocus = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _labelFor(widget.selectedItem));
    _focusNode = FocusNode();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(MoboTypeaheadDropdownField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follow a selection changed from outside, without overwriting what the
    // user is typing.
    if (!_focusNode.hasFocus &&
        !_isSame(oldWidget.selectedItem, widget.selectedItem)) {
      _controller.text = _labelFor(widget.selectedItem);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  bool _isSame(T? a, T? b) {
    if (widget.compareFn != null && a != null && b != null) {
      return widget.compareFn!(a, b);
    }
    return a == b;
  }

  String _labelFor(T? item) => item == null ? '' : widget.displayText(item);

  /// On focus, selects the shown label so typing replaces it. On blur, restores
  /// the label of the current selection.
  void _handleFocusChange() {
    if (mounted) setState(() {});
    if (_focusNode.hasFocus) {
      _hasTypedSinceFocus = false;
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    } else {
      final expected = _labelFor(widget.selectedItem);
      if (_controller.text != expected) {
        _controller.text = expected;
      }
    }
  }

  /// The options matching [search], with the current selection first.
  List<T> _suggestionsFor(String search) {
    final effective = _hasTypedSinceFocus ? search : '';
    final query = effective.trim().toLowerCase();
    final matches = query.isEmpty
        ? [...widget.items]
        : widget.items
              .where(
                (item) =>
                    widget.displayText(item).toLowerCase().contains(query),
              )
              .toList();

    final selected = widget.selectedItem;
    if (selected != null) {
      final index = matches.indexWhere((item) => _isSame(item, selected));
      if (index > 0) matches.insert(0, matches.removeAt(index));
    }
    return matches;
  }

  /// Clears the value and focuses the field, which opens the full list.
  ///
  /// Unfocusing here would undo the clear: the blur handler restores the label
  /// of the selected item, which the parent has not changed yet.
  void _clear() {
    widget.onChanged(null);
    _controller.clear();
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = widget.isDark ? Colors.grey[850]! : AppTheme.inputFill;
    final textColor = widget.isDark ? Colors.white : Colors.black87;
    final hintColor = widget.isDark ? Colors.grey[400]! : Colors.grey[600]!;
    final iconColor = widget.isDark ? Colors.grey[400]! : Colors.grey[600]!;
    final popupBg = widget.isDark ? AppTheme.darkPopupSurface : Colors.white;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.compact) ...[
          FieldLabel(widget.label, isRequired: widget.isRequired),
          const SizedBox(height: 10),
        ] else ...[
          _buildLabel(),
          const SizedBox(height: 8),
        ],
        TypeAheadField<T>(
          controller: _controller,
          focusNode: _focusNode,
          suggestionsCallback: _suggestionsFor,
          onSelected: (item) {
            widget.onChanged(item);
            setState(() => _controller.text = widget.displayText(item));
            _focusNode.unfocus();
          },
          constraints: const BoxConstraints(maxHeight: 320),
          builder: (context, controller, focusNode) {
            return ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                if (widget.compact) {
                  return TextField(
                    controller: controller,
                    focusNode: focusNode,
                    enabled: !widget.isLoading,
                    onChanged: (_) => _hasTypedSinceFocus = true,
                    cursorColor: primaryColor,
                    style: AppTheme.fieldValueStyle(widget.isDark),
                    decoration: AppTheme.fieldDecoration(
                      widget.isDark,
                      hintText: widget.isLoading
                          ? 'Loading...'
                          : widget.hintText,
                      prefixIcon: widget.isLoading ? _buildSpinner() : null,
                      suffixIcon: widget.isLoading
                          ? null
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (value.text.isNotEmpty)
                                  _buildClearButton(
                                    AppTheme.fieldIconColor(widget.isDark),
                                  ),
                                _buildChevronButton(),
                              ],
                            ),
                    ),
                  );
                }
                return TextField(
                  controller: controller,
                  focusNode: focusNode,
                  enabled: !widget.isLoading,
                  onChanged: (_) => _hasTypedSinceFocus = true,
                  textAlignVertical: TextAlignVertical.center,
                  style: GoogleFonts.manrope(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    // A 24px text line plus 16px above and below makes the
                    // field 56px tall. Pinning the height with `constraints`
                    // instead puts the text 4px off centre. The outline adds
                    // 4px on the left, so 14 lines the text up with the plain
                    // text fields.
                    contentPadding: const EdgeInsets.fromLTRB(14, 16, 16, 16),
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    filled: true,
                    fillColor: bgColor,
                    hintText: widget.isLoading ? 'Loading...' : widget.hintText,
                    hintStyle: GoogleFonts.manrope(
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                      color: hintColor,
                      fontStyle: FontStyle.italic,
                    ),
                    prefixIcon: widget.isLoading ? _buildSpinner() : null,
                    suffixIcon: widget.isLoading
                        ? null
                        : value.text.isNotEmpty
                        ? _buildClearButton(iconColor)
                        : _buildChevronButton(),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: AppTheme.restingBorderSide(widget.isDark),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: AppTheme.restingBorderSide(widget.isDark),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: primaryColor, width: 1.5),
                    ),
                    disabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: AppTheme.restingBorderSide(widget.isDark),
                    ),
                  ),
                );
              },
            );
          },
          decorationBuilder: (context, child) {
            return Material(
              type: MaterialType.card,
              elevation: 4,
              borderRadius: BorderRadius.circular(16),
              color: popupBg,
              child: child,
            );
          },
          itemBuilder: (context, item) {
            final isSelected = _isSame(item, widget.selectedItem);
            return Container(
              color: isSelected
                  ? (widget.isDark
                        ? Colors.white.withValues(alpha: 0.07)
                        : Colors.grey[100])
                  : Colors.transparent,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.displayText(item),
                      style: GoogleFonts.manrope(
                        fontSize: 14,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: isSelected
                            ? primaryColor
                            : (widget.isDark ? Colors.white : Colors.black87),
                      ),
                    ),
                  ),
                  if (isSelected)
                    Icon(Icons.check_rounded, color: primaryColor, size: 18),
                ],
              ),
            );
          },
          emptyBuilder: (context) => Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              child: Text(
                'No results for "${_controller.text}"',
                textAlign: TextAlign.center,
                style: GoogleFonts.manrope(
                  fontSize: 13,
                  color: widget.isDark ? Colors.grey[500] : Colors.grey[500],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSpinner() => Padding(
    padding: const EdgeInsets.all(14),
    child: SizedBox(
      width: 16,
      height: 16,
      child: CircularProgressIndicator(strokeWidth: 2, color: primaryColor),
    ),
  );

  Widget _buildClearButton(Color color) => IconButton(
    icon: Icon(Icons.close_rounded, size: 18, color: color),
    tooltip: 'Clear',
    onPressed: _clear,
  );

  /// The chevron, turned up while the list is open; it opens and closes the
  /// list.
  Widget _buildChevronButton() => IconButton(
    tooltip: 'Open',
    onPressed: () =>
        _focusNode.hasFocus ? _focusNode.unfocus() : _focusNode.requestFocus(),
    icon: AnimatedRotation(
      turns: _focusNode.hasFocus ? 0.5 : 0,
      duration: const Duration(milliseconds: 200),
      child: Icon(
        HugeIcons.strokeRoundedArrowDown01,
        size: 22,
        color: AppTheme.fieldIconColor(widget.isDark),
      ),
    ),
  );

  Widget _buildLabel() {
    return Text.rich(
      TextSpan(
        text: widget.label,
        style: GoogleFonts.manrope(
          fontSize: 16,
          fontWeight: FontWeight.normal,
          color: widget.isDark ? Colors.white : AppTheme.textPrimary,
        ),
        children: widget.isRequired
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
