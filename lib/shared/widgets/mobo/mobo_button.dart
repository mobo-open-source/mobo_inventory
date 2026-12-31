import 'package:flutter/material.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';

import '../../../core/theme/app_theme.dart';
import '../../design/mobo_tokens.dart';

/// The two looks of a [MoboButton].
enum MoboButtonVariant {
  /// The main action. Use one per screen or dialog.
  filled,

  /// Everything else, such as Cancel, Clear or Back.
  outlined,
}

/// The app's standard button, filled or outlined.
///
/// Both variants share their shape, height and label weight, so a Cancel/Save
/// pair sits level. The button fills the available width by default; set
/// [expand] to false where the width is unbounded, such as directly in a [Row].
class MoboButton extends StatelessWidget {
  const MoboButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = MoboButtonVariant.filled,
    this.icon,
    this.isLoading = false,
    this.loadingLabel,
    this.expand = true,
    this.danger = false,
  });

  /// Shorthand for the primary action.
  const MoboButton.filled({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.loadingLabel,
    this.expand = true,
    this.danger = false,
  }) : variant = MoboButtonVariant.filled;

  /// Shorthand for the secondary action.
  const MoboButton.outlined({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.loadingLabel,
    this.expand = true,
    this.danger = false,
  }) : variant = MoboButtonVariant.outlined;

  final String label;

  /// Null disables the button.
  ///
  /// Prefer a disabled button over leaving it out, so the layout stays in
  /// place.
  final VoidCallback? onPressed;

  final MoboButtonVariant variant;
  final IconData? icon;

  /// Shows a dot animation before [loadingLabel] and blocks taps, so a slow
  /// save cannot be submitted twice.
  final bool isLoading;

  /// The label while [isLoading], such as "Saving..."; [label] when null.
  final String? loadingLabel;

  /// False sizes the button to its label instead of the available width.
  final bool expand;

  /// Uses the error colour, for an action that destroys something.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final accent = danger ? colors.error : colors.primary;
    final enabled = onPressed != null && !isLoading;

    final child = isLoading
        ? Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              LoadingAnimationWidget.staggeredDotsWave(
                color: variant == MoboButtonVariant.filled
                    ? Colors.white
                    : accent,
                size: 20,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  loadingLabel ?? label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoboType.button(),
                ),
              ),
            ],
          )
        : Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: MoboType.button(),
                ),
              ),
            ],
          );

    final button = variant == MoboButtonVariant.filled
        ? ElevatedButton(
            onPressed: enabled ? onPressed : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.white,
              // Only an inactive button turns grey; a loading one keeps its
              // colour behind the animation.
              disabledBackgroundColor: isLoading
                  ? accent
                  : AppTheme.disabledButtonFillFor(
                      Theme.of(context).brightness == Brightness.dark,
                    ),
              disabledForegroundColor: isLoading
                  ? Colors.white
                  : AppTheme.disabledButtonText,
              elevation: 0,
              // Material still raises a pressed button when `elevation` is 0;
              // this hides that shadow.
              shadowColor: Colors.transparent,
              minimumSize: Size(0, MoboSpacing.buttonHeight),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MoboRadius.button),
              ),
            ),
            child: child,
          )
        : OutlinedButton(
            onPressed: enabled ? onPressed : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: accent,
              disabledForegroundColor: accent.withValues(alpha: 0.4),
              backgroundColor: Colors.transparent,
              minimumSize: Size(0, MoboSpacing.buttonHeight),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              side: BorderSide(
                color: enabled ? accent : accent.withValues(alpha: 0.4),
                width: 1.5,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MoboRadius.button),
              ),
            ),
            child: child,
          );

    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// An outlined and a filled button side by side at equal width.
///
/// Use it for Cancel/Save pairs; the primary action is on the right. While
/// [isLoading], the secondary button is disabled and the primary one shows its
/// progress.
class MoboButtonRow extends StatelessWidget {
  const MoboButtonRow({
    super.key,
    required this.secondaryLabel,
    required this.onSecondary,
    required this.primaryLabel,
    required this.onPrimary,
    this.isLoading = false,
    this.loadingLabel,
    this.danger = false,
    this.gap = 12,
  });

  final String secondaryLabel;
  final VoidCallback? onSecondary;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final bool isLoading;

  /// The primary label while [isLoading], such as "Saving...".
  final String? loadingLabel;
  final bool danger;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: MoboButton.outlined(
            label: secondaryLabel,
            onPressed: isLoading ? null : onSecondary,
          ),
        ),
        SizedBox(width: gap),
        Expanded(
          child: MoboButton.filled(
            label: primaryLabel,
            onPressed: onPrimary,
            isLoading: isLoading,
            loadingLabel: loadingLabel,
            danger: danger,
          ),
        ),
      ],
    );
  }
}
