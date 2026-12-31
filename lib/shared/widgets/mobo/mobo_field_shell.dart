import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../design/mobo_tokens.dart';

/// The frame shared by the Mobo text field and dropdown.
///
/// Draws the label, the filled box, the focus and error borders and the error
/// message around [child]. [isFocused] is a plain flag rather than a
/// `FocusNode`, because a dropdown shows the focus border while its panel is
/// open. [onTap] is ignored while the field is not [enabled].
class MoboFieldShell extends StatelessWidget {
  const MoboFieldShell({
    super.key,
    required this.child,
    this.label,
    this.isRequired = false,
    this.isFocused = false,
    this.errorText,
    this.enabled = true,
    this.onTap,
  });

  /// The field's own content, such as a value row or a `TextField`.
  final Widget child;

  final String? label;

  /// Appends a red ` *` after [label].
  final bool isRequired;

  /// Draws the focus border. Open dropdowns pass true.
  final bool isFocused;

  final String? errorText;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final hasError = errorText != null && errorText!.isNotEmpty;

    final field = Container(
      constraints: const BoxConstraints(minHeight: MoboSpacing.fieldMinHeight),
      alignment: Alignment.centerLeft,
      // A border pads its child by its own width, so the wider focus border
      // takes its extra pixel from the padding and the field keeps its size.
      padding: isFocused
          ? const EdgeInsets.symmetric(horizontal: 15, vertical: 7)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: colors.inputFill,
        borderRadius: BorderRadius.circular(MoboRadius.field),
        border: Border.all(
          color: hasError
              ? colors.error
              : isFocused
              ? colors.primary
              : AppTheme.restingBorderColor(colors.isDark),
          width: isFocused ? 2 : 1,
        ),
      ),
      child: child,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label!,
                    style: MoboType.label(colors.textPrimary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // A separate Text, so tests can still find the label by its own
                // words.
                if (isRequired)
                  Text(
                    ' *',
                    style: MoboType.label(
                      colors.error,
                    ).copyWith(fontWeight: FontWeight.bold),
                  ),
              ],
            ),
          ),
        ],
        Opacity(
          opacity: enabled ? 1 : 0.6,
          child: onTap == null || !enabled
              ? field
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap,
                  child: field,
                ),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4),
            child: Text(
              errorText!,
              style: MoboType.hint(colors.error, size: 12),
            ),
          ),
      ],
    );
  }
}

/// Search box at the top of a dropdown's overlay panel.
///
/// Its container draws the only border: transparent at rest, and the brand
/// colour with a slightly tighter corner while focused.
class MoboPanelSearchBox extends StatefulWidget {
  const MoboPanelSearchBox({
    super.key,
    required this.onChanged,
    this.controller,
    this.hintText = 'Search...',
    this.autofocus = false,
  });

  final ValueChanged<String> onChanged;
  final TextEditingController? controller;
  final String hintText;
  final bool autofocus;

  @override
  State<MoboPanelSearchBox> createState() => _MoboPanelSearchBoxState();
}

/// Rebuilds on focus changes to draw the focus border.
class _MoboPanelSearchBoxState extends State<MoboPanelSearchBox> {
  late final FocusNode _focusNode = FocusNode()..addListener(_onFocusChanged);

  @override
  void dispose() {
    _focusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    super.dispose();
  }

  void _onFocusChanged() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;

    return Container(
      decoration: BoxDecoration(
        color: colors.inputFill,
        borderRadius: BorderRadius.circular(
          _focusNode.hasFocus ? AppRadius.control : AppRadius.segment,
        ),
        border: Border.all(
          color: _focusNode.hasFocus ? colors.primary : Colors.transparent,
          width: _focusNode.hasFocus ? 1.5 : 1,
        ),
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: _focusNode,
        autofocus: widget.autofocus,
        onChanged: widget.onChanged,
        style: MoboType.body(colors.textPrimary),
        decoration: InputDecoration(
          isDense: true,
          hintText: widget.hintText,
          hintStyle: MoboType.hint(colors.textSecondary),
          prefixIcon: Icon(Icons.search, size: 20, color: colors.textSecondary),
          prefixIconConstraints: const BoxConstraints(minWidth: 40),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          // Without all three, the theme's outline shows inside the container's
          // own border.
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }
}
