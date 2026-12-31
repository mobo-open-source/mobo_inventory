import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';

/// Rounded-square checkbox in the brand colour, filled with a white check when
/// [value] is true.
///
/// A null [onChanged] disables taps but keeps the look, so a locked-on option
/// (such as the active company) still reads as ticked.
class MoboCheckbox extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final double size;
  final double radius;

  const MoboCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 22,
    this.radius = AppRadius.chip,
  });

  @override
  State<MoboCheckbox> createState() => _MoboCheckboxState();
}

/// Tracks the mouse, which tints an unticked box while over it.
class _MoboCheckboxState extends State<MoboCheckbox> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    const primary = AppTheme.primaryColor;
    final isDisabled = widget.onChanged == null;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: isDisabled ? null : () => widget.onChanged!(!widget.value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeInOut,
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            border: Border.all(color: primary, width: 2),
            color: widget.value
                ? primary
                : (_hovering
                      ? primary.withValues(alpha: 0.10)
                      : Colors.transparent),
          ),
          child: widget.value
              ? Icon(
                  Icons.check_rounded,
                  size: widget.size * 0.75,
                  color: Colors.white,
                )
              : null,
        ),
      ),
    );
  }
}
