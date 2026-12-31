import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../../core/theme/app_theme.dart';
import '../../design/mobo_tokens.dart';
import '../forms/field_label.dart';
import 'mobo_field_shell.dart';
import 'mobo_overlay_panel.dart';

/// Form field for picking several values, such as an Odoo many2many of taxes or
/// tags.
///
/// Closed, it shows the selection as removable chips: the first
/// [maxVisibleChips], then a "+N more" chip. A tap opens a panel under the
/// field with a search box and one checkbox row per option. Ticks are reported
/// through [onChanged] straight away; "Done" or a tap outside only closes the
/// panel.
class MoboMultiSelectField<T> extends StatefulWidget {
  const MoboMultiSelectField({
    super.key,
    required this.label,
    required this.items,
    required this.displayText,
    required this.onChanged,
    this.selectedItems = const [],
    this.panelTitle,
    this.hintText = 'Select...',
    this.searchHintText = 'Search...',
    this.isRequired = false,
    this.isLoading = false,
    this.enabled = true,
    this.maxVisibleChips = 2,
    this.compareFn,
    this.validator,
  });

  final String label;
  final List<T> items;
  final List<T> selectedItems;
  final String Function(T) displayText;
  final ValueChanged<List<T>> onChanged;

  /// Heading inside the panel; defaults to "Select <label>".
  final String? panelTitle;
  final String hintText;
  final String searchHintText;
  final bool isRequired;
  final bool isLoading;
  final bool enabled;
  final int maxVisibleChips;

  /// Decides whether two options are the same; `==` when null.
  ///
  /// Pass one for types without their own equality, such as Odoo record maps.
  final bool Function(T, T)? compareFn;
  final String? Function(List<T>)? validator;

  @override
  State<MoboMultiSelectField<T>> createState() =>
      _MoboMultiSelectFieldState<T>();
}

/// Holds the current selection and runs the options panel.
class _MoboMultiSelectFieldState<T> extends State<MoboMultiSelectField<T>>
    with MoboOverlayPanelMixin<MoboMultiSelectField<T>> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  /// The selection, kept here so ticks show before the parent rebuilds this
  /// widget.
  late List<T> _selected = List<T>.from(widget.selectedItems);

  /// The selection when the panel opened, which decides what is listed first.
  ///
  /// Using the live selection would make a row jump to the top the moment it is
  /// ticked.
  List<T> _pinned = const [];

  bool get _enabled => widget.enabled && !widget.isLoading;

  @override
  void didUpdateWidget(covariant MoboMultiSelectField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameList(oldWidget.selectedItems, widget.selectedItems)) {
      _selected = List<T>.from(widget.selectedItems);
    }
    // Options often arrive from a provider while the panel is open.
    if (oldWidget.items != widget.items) refreshPanel();
  }

  @override
  void dispose() {
    disposePanel();
    _searchController.dispose();
    super.dispose();
  }

  bool _same(T a, T b) => widget.compareFn?.call(a, b) ?? a == b;

  bool _sameList(List<T> a, List<T> b) =>
      a.length == b.length && a.every((x) => b.any((y) => _same(x, y)));

  bool _isSelected(T item) => _selected.any((e) => _same(e, item));

  /// The options matching the query, with those in [_pinned] first.
  List<T> get _visibleItems {
    final query = _query.trim().toLowerCase();
    final matches = query.isEmpty
        ? widget.items
        : widget.items
              .where(
                (item) =>
                    widget.displayText(item).toLowerCase().contains(query),
              )
              .toList();
    bool pinned(T item) => _pinned.any((e) => _same(e, item));
    return [...matches.where(pinned), ...matches.where((e) => !pinned(e))];
  }

  /// Stores the selection, reports it to the parent and redraws the panel.
  void _setSelected(List<T> next) {
    setState(() => _selected = next);
    widget.onChanged(List<T>.from(next));
    refreshPanel();
  }

  void _toggle(T item) {
    _setSelected(
      _isSelected(item)
          ? _selected.where((e) => !_same(e, item)).toList()
          : [..._selected, item],
    );
  }

  void _open() {
    if (!_enabled || isPanelOpen) return;
    _query = '';
    _searchController.clear();
    _pinned = List<T>.from(_selected);
    openPanel(searchable: true, builder: _buildPanel, onBarrierTap: _close);
  }

  /// Closes the panel and unfocuses its search box, so no keyboard is left up.
  void _close() {
    FocusManager.instance.primaryFocus?.unfocus();
    closePanel();
  }

  void _onQueryChanged(String value) {
    _query = value;
    refreshPanel();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;

    return FormField<List<T>>(
      initialValue: _selected,
      validator: widget.validator == null
          ? null
          : (_) => widget.validator!(_selected),
      builder: (field) => CompositedTransformTarget(
        link: layerLink,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LabeledField(
              label: widget.label,
              isRequired: widget.isRequired,
              child: Opacity(
                opacity: _enabled ? 1 : 0.6,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _enabled
                      ? () => isPanelOpen ? _close() : _open()
                      : null,
                  child: _buildBox(colors, hasError: field.hasError),
                ),
              ),
            ),
            if (field.hasError) FieldError(field.errorText!),
          ],
        ),
      ),
    );
  }

  /// The closed field, which keeps a visible outline at rest.
  Widget _buildBox(MoboColors colors, {required bool hasError}) {
    final idle = OutlineInputBorder(
      borderRadius: BorderRadius.circular(MoboRadius.field),
      borderSide: BorderSide(
        color: hasError
            ? colors.error
            : colors.isDark
            ? Colors.grey[700]!
            : Colors.grey[300]!,
      ),
    );

    return InputDecorator(
      isFocused: isPanelOpen,
      decoration:
          AppTheme.fieldDecoration(
            colors.isDark,
            suffixIcon: SizedBox(
              width: 48,
              child: AnimatedRotation(
                turns: isPanelOpen ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  HugeIcons.strokeRoundedArrowDown01,
                  size: 22,
                  color: AppTheme.fieldIconColor(colors.isDark),
                ),
              ),
            ),
          ).copyWith(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
            border: idle,
            enabledBorder: idle,
          ),
      // With the padding, one row of chips is as tall as the 50px text fields.
      child: Container(
        constraints: const BoxConstraints(minHeight: 34),
        alignment: Alignment.centerLeft,
        child: _buildValue(colors),
      ),
    );
  }

  Widget _buildValue(MoboColors colors) {
    if (widget.isLoading) {
      return Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colors.primary,
            ),
          ),
          const SizedBox(width: 10),
          Text('Loading...', style: AppTheme.fieldHintStyle(colors.isDark)),
        ],
      );
    }
    if (_selected.isEmpty) {
      return Text(
        widget.hintText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTheme.fieldHintStyle(colors.isDark),
      );
    }

    final visible = _selected.take(widget.maxVisibleChips).toList();
    final hidden = _selected.length - visible.length;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final item in visible) _chip(colors, item),
        if (hidden > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: colors.isDark ? Colors.grey[700] : Colors.grey[200],
              borderRadius: BorderRadius.circular(MoboRadius.chip),
            ),
            child: Text(
              '+$hidden more',
              style: MoboType.chip(
                colors.isDark ? Colors.grey[200]! : Colors.grey[700]!,
              ),
            ),
          ),
      ],
    );
  }

  Widget _chip(MoboColors colors, T item) {
    // The pale light-mode tint is too bright on a dark form.
    final foreground = colors.isDark ? AppTheme.darkActiveText : colors.primary;
    return Container(
      padding: const EdgeInsets.only(left: 10, right: 4, top: 3, bottom: 3),
      decoration: BoxDecoration(
        color: colors.isDark ? AppTheme.darkActiveFill : colors.primaryTint,
        borderRadius: BorderRadius.circular(MoboRadius.chip),
        border: Border.all(
          color: colors.isDark
              ? AppTheme.darkActiveBorder
              : colors.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              widget.displayText(item),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MoboType.chip(foreground),
            ),
          ),
          const SizedBox(width: 2),
          // A tap target of its own, so removing a chip does not open the
          // panel.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _enabled
                ? () => _setSelected(
                    _selected.where((e) => !_same(e, item)).toList(),
                  )
                : null,
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(Icons.close, size: 14, color: foreground),
            ),
          ),
        ],
      ),
    );
  }

  /// The panel: a title row with "Done", the search box and the options.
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: colors.divider)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.panelTitle ?? 'Select ${widget.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoboType.fieldValue(
                        colors.textPrimary,
                      ).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: _close,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      minimumSize: const Size(0, MoboSpacing.minTouchTarget),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Done',
                      style: MoboType.meta(
                        colors.primary,
                      ).copyWith(fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: MoboPanelSearchBox(
                controller: _searchController,
                hintText: widget.searchHintText,
                onChanged: _onQueryChanged,
              ),
            ),
            Flexible(child: _buildList(colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildList(MoboColors colors) {
    final items = _visibleItems;

    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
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
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final isSelected = _isSelected(item);
        return InkWell(
          onTap: () => _toggle(item),
          child: Padding(
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.displayText(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MoboType.body(colors.textPrimary),
                  ),
                ),
                Checkbox(
                  value: isSelected,
                  onChanged: (_) => _toggle(item),
                  activeColor: colors.primary,
                  side: BorderSide(color: colors.primary, width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(MoboRadius.checkbox),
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
