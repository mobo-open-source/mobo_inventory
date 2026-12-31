import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../../core/theme/app_theme.dart';
import '../../design/mobo_tokens.dart';
import '../mobo/mobo_field_shell.dart';
import '../mobo/mobo_overlay_panel.dart';

/// Form dropdown for values of any type, with an optional search.
///
/// The options open in a panel under the field. An item's `child` is drawn in
/// the panel and, unless the field is searchable, in the closed field as well.
/// A null [onChanged] disables the field.
///
/// [isDark], [showBorder] and [searchHintText] have no effect. The brightness
/// comes from the theme, the field always draws its own border, and the field
/// itself is the search box, showing [hintText].
class CustomGenericDropdownField<T> extends StatefulWidget {
  final T? value;
  final String labelText;
  final String? hintText;
  final ValueChanged<T?>? onChanged;
  final String? Function(T?)? validator;
  final bool isDark;
  final List<DropdownMenuItem<T>> items;
  final bool showBorder;

  /// Whether typing in the field searches the options.
  ///
  /// When null, it is on for lists of [searchThreshold] items or more, as long
  /// as every item has text to match.
  final bool? searchable;

  /// The text of an option, used for matching a query.
  ///
  /// Needed only where an item's `child` is not a [Text]; otherwise the text is
  /// read from it.
  final String Function(T value)? labelOf;

  final String searchHintText;

  /// Marks the label with a red asterisk.
  ///
  /// It is not inferred from [validator], because optional fields can have a
  /// validator too.
  final bool isRequired;

  /// Shows a clear button in place of the chevron once a value is chosen.
  ///
  /// Set it to false for a field the record cannot be saved without.
  final bool allowClear;

  /// Item count from which [searchable] defaults to on.
  static const int searchThreshold = 8;

  const CustomGenericDropdownField({
    super.key,
    required this.value,
    required this.labelText,
    required this.onChanged,
    this.validator,
    required this.items,
    this.hintText,
    this.isDark = false,
    this.showBorder = false,
    this.searchable,
    this.labelOf,
    this.searchHintText = 'Search...',
    this.isRequired = false,
    this.allowClear = true,
  });

  @override
  State<CustomGenericDropdownField<T>> createState() =>
      _CustomGenericDropdownFieldState<T>();
}

/// Runs the options panel and the search text of the field.
class _CustomGenericDropdownFieldState<T>
    extends State<CustomGenericDropdownField<T>>
    with MoboOverlayPanelMixin<CustomGenericDropdownField<T>> {
  late final TextEditingController _searchController = TextEditingController(
    text: _selectedLabel,
  );
  late final FocusNode _searchFocusNode = FocusNode()
    ..addListener(_onSearchFocusChanged);

  String _query = '';

  /// The label of the option the user last picked here.
  ///
  /// Options often come from a provider and are replaced as a whole, so the
  /// chosen value can be missing from the list by the time the field redraws.
  String? _pickedLabel;

  /// What a searchable field shows while it is closed.
  String get _selectedLabel {
    if (widget.value == null) return '';
    final selected = _selectedItem;
    if (selected != null) return _labelOf(selected) ?? _pickedLabel ?? '';
    return _pickedLabel ?? '';
  }

  bool get _enabled => widget.onChanged != null;

  /// The item of the current value, or null when it is not in the list.
  DropdownMenuItem<T>? get _selectedItem {
    for (final item in widget.items) {
      if (item.value == widget.value) return item;
    }
    return null;
  }

  /// The searchable text of [item], or null when it has none.
  String? _labelOf(DropdownMenuItem<T> item) {
    final value = item.value;
    if (widget.labelOf != null && value != null) return widget.labelOf!(value);
    final child = item.child;
    if (child is Text) return child.data;
    return null;
  }

  bool get _searchable =>
      widget.searchable ??
      // Only when every item has text, so the search never fails to filter part
      // of the list.
      (widget.items.length >= CustomGenericDropdownField.searchThreshold &&
          widget.items.every((item) => _labelOf(item) != null));

  /// The items matching the query, with the current value first.
  ///
  /// An item without text is always kept, so no option becomes unreachable.
  List<DropdownMenuItem<T>> get _visibleItems {
    final query = _query.toLowerCase();

    final matches = query.isEmpty
        ? [...widget.items]
        : widget.items.where((item) {
            final label = _labelOf(item);
            if (label == null) return true;
            return label.toLowerCase().contains(query);
          }).toList();

    final selectedIndex = matches.indexWhere((i) => i.value == widget.value);
    if (selectedIndex > 0) {
      final selected = matches.removeAt(selectedIndex);
      matches.insert(0, selected);
    }

    return matches;
  }

  @override
  void didUpdateWidget(covariant CustomGenericDropdownField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Follow a value changed by the parent, unless the user is typing a query.
    if (oldWidget.value != widget.value && !_searchFocusNode.hasFocus) {
      // The remembered label belongs to the old value.
      final selected = _selectedItem;
      if (selected != null) _pickedLabel = _labelOf(selected);
      _searchController.text = _selectedLabel;
    }
    // Options often arrive from a provider while the panel is open.
    if (oldWidget.items != widget.items) refreshPanel();
  }

  @override
  void dispose() {
    disposePanel();
    _searchFocusNode
      ..removeListener(_onSearchFocusChanged)
      ..dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// Opens the panel on focus, and restores the chosen value's label on blur so
  /// a half-typed query never looks like a selection.
  void _onSearchFocusChanged() {
    if (_searchFocusNode.hasFocus) {
      if (!isPanelOpen) _open();
      // Selected, so the first keystroke replaces the current value.
      _searchController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _searchController.text.length,
      );
    } else {
      _searchController.text = _selectedLabel;
      _query = '';
      refreshPanel();
    }
    if (mounted) setState(() {});
  }

  void _open() {
    // An old query would filter the list before the user has typed.
    _query = '';
    openPanel(
      searchable: _searchable,
      builder: _buildPanel,
      onBarrierTap: _searchable ? _closeAndUnfocus : null,
    );
  }

  void _toggle() {
    if (!_enabled) return;
    if (isPanelOpen) {
      _closeAndUnfocus();
    } else if (_searchable) {
      _searchFocusNode.requestFocus();
    } else {
      _open();
    }
  }

  /// Closes the panel and unfocuses the search text.
  ///
  /// Both are needed: if the field stays focused, tapping it again changes no
  /// focus and the panel never reopens.
  void _closeAndUnfocus() {
    _searchFocusNode.unfocus();
    closePanel();
  }

  void _onQueryChanged(String value) {
    _query = value;
    // The panel lives in the Overlay, so it has to be rebuilt separately.
    setState(() {});
    refreshPanel();
  }

  /// Selects [item], shows its label in the field and closes the panel.
  ///
  /// Rows must call this rather than the `onChanged` callback, or the closed
  /// field keeps its old text.
  void _pick(DropdownMenuItem<T> item) {
    // Set before unfocusing: the blur handler rewrites the text from the
    // current value, which the parent has not changed yet.
    _pickedLabel = _labelOf(item);
    _query = '';
    _searchController.text = _pickedLabel ?? '';
    _searchFocusNode.unfocus();
    closePanel();
    widget.onChanged?.call(item.value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final selected = _selectedItem;

    return FormField<T>(
      initialValue: widget.value,
      validator: widget.validator,
      builder: (field) {
        if (field.value != widget.value) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) field.didChange(widget.value);
          });
        }

        return CompositedTransformTarget(
          link: layerLink,
          child: MoboFieldShell(
            label: widget.labelText,
            isRequired: widget.isRequired,
            errorText: field.errorText,
            enabled: _enabled,
            isFocused: isPanelOpen,
            // A searchable field is a text input: the shell must not take the
            // tap that places the caret.
            onTap: _searchable ? null : _toggle,
            child: Row(
              children: [
                Expanded(
                  child: _searchable
                      ? _buildSearchInput(colors)
                      : selected == null
                      ? Text(
                          widget.hintText ?? 'Select',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MoboType.hint(
                            colors.isDark
                                ? Colors.grey[400]!
                                : Colors.grey[600]!,
                            size: 16,
                            italic: true,
                          ),
                        )
                      : DefaultTextStyle(
                          style: MoboType.fieldValue(
                            colors.textPrimary,
                          ).copyWith(fontSize: 16),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          child: selected.child,
                        ),
                ),
                _buildTrailing(colors, selected),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Clears the value, closes the panel and reports null.
  void _clear() {
    _pickedLabel = null;
    _query = '';
    _searchController.clear();
    _searchFocusNode.unfocus();
    closePanel();
    widget.onChanged?.call(null);
  }

  /// The clear button when there is a value to clear, otherwise the chevron.
  ///
  /// The chevron has a tap target of its own, because a tap on a searchable
  /// field places the caret instead of toggling the list.
  Widget _buildTrailing(MoboColors colors, DropdownMenuItem<T>? selected) {
    if (widget.allowClear && selected != null && _enabled) {
      // The bare icon is too small to tap; a near miss opens the list instead.
      return SizedBox(
        width: MoboSpacing.minTouchTarget,
        height: MoboSpacing.minTouchTarget,
        child: InkWell(
          onTap: _clear,
          borderRadius: BorderRadius.circular(MoboRadius.pill),
          child: Icon(Icons.close, size: 18, color: colors.textSecondary),
        ),
      );
    }

    return GestureDetector(
      onTap: _enabled ? _toggle : null,
      behavior: HitTestBehavior.opaque,
      child: AnimatedRotation(
        turns: isPanelOpen ? 0.5 : 0,
        duration: const Duration(milliseconds: 200),
        child: Icon(
          HugeIcons.strokeRoundedArrowDown01,
          size: 22,
          color: colors.isDark ? Colors.white : Colors.grey[700],
        ),
      ),
    );
  }

  /// The closed field as a text input, which is also the only search box.
  Widget _buildSearchInput(MoboColors colors) {
    return TextField(
      controller: _searchController,
      focusNode: _searchFocusNode,
      enabled: _enabled,
      onChanged: _onQueryChanged,
      style: MoboType.fieldValue(colors.textPrimary).copyWith(fontSize: 16),
      decoration: InputDecoration(
        isDense: true,
        isCollapsed: true,
        hintText: widget.hintText ?? 'Select',
        hintStyle: MoboType.hint(
          colors.isDark ? Colors.grey[400]! : Colors.grey[600]!,
          size: 16,
          italic: true,
        ),
        // Set for every state, or the theme's outline shows inside the shell's
        // own border.
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
      ),
    );
  }

  Widget _buildPanel(BuildContext context, double maxHeight) {
    final colors = context.mobo;

    return Material(
      elevation: 4,
      color: colors.popupSurface,
      surfaceTintColor: Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: colors.divider),
        ),
        child: _buildList(colors),
      ),
    );
  }

  Widget _buildList(MoboColors colors) {
    final items = _visibleItems;

    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        // Without heightFactor the panel stretches to its full height around a
        // single line.
        child: Center(
          heightFactor: 1,
          child: Text(
            _query.isEmpty ? 'No options' : 'No matches',
            style: MoboType.body(colors.textSecondary),
          ),
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final isSelected = item.value == widget.value;

        return InkWell(
          onTap: () => _pick(item),
          child: Container(
            color: isSelected ? colors.primaryTint : null,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: DefaultTextStyle(
                    style:
                        MoboType.fieldValue(
                          isSelected ? colors.primary : colors.textPrimary,
                        ).copyWith(
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: item.child,
                  ),
                ),
                if (isSelected)
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check,
                      size: 14,
                      color: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A [CustomGenericDropdownField] for `String` values, as most forms use.
class CustomDropdownField extends StatelessWidget {
  final String? value;
  final String labelText;
  final String? hintText;
  final ValueChanged<String?>? onChanged;
  final String? Function(String?)? validator;
  final bool isDark;
  final List<DropdownMenuItem<String>> items;
  final bool showBorder;
  final bool? searchable;
  final String searchHintText;
  final bool isRequired;
  final bool allowClear;

  const CustomDropdownField({
    required this.value,
    required this.labelText,
    required this.onChanged,
    this.validator,
    required this.items,
    this.hintText,
    this.isDark = false,
    this.showBorder = false,
    this.searchable,
    this.searchHintText = 'Search...',
    this.isRequired = false,
    this.allowClear = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return CustomGenericDropdownField<String>(
      value: value,
      labelText: labelText,
      hintText: hintText,
      onChanged: onChanged,
      validator: validator,
      items: items,
      searchable: searchable,
      searchHintText: searchHintText,
      isRequired: isRequired,
      allowClear: allowClear,
    );
  }
}
