import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import 'field_label.dart';

/// Labelled text field for a `MoboFormCard`.
///
/// Draws the label, a filled box and any error under the box. [validator] gets
/// the current text of [controller], including text set from code. A [maxLines]
/// above 1 makes the box that many lines tall and uses the multiline keyboard.
class MoboFormField extends StatelessWidget {
  final String label;
  final bool isRequired;
  final TextEditingController controller;
  final String hintText;
  final int maxLines;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;
  final IconData? prefixIcon;

  /// Text shown before the value, such as a currency symbol.
  ///
  /// Unlike [InputDecoration.prefixText] it stays visible while the field is
  /// empty and unfocused. It is not drawn when there is a [prefixIcon].
  final String? prefixText;
  final Widget? suffixWidget;
  final bool readOnly;
  final VoidCallback? onTap;
  final bool isDark;

  const MoboFormField({
    super.key,
    required this.label,
    required this.controller,
    required this.hintText,
    required this.isDark,
    this.isRequired = false,
    this.maxLines = 1,
    this.keyboardType,
    this.textInputAction,
    this.validator,
    this.onChanged,
    this.onFieldSubmitted,
    this.prefixIcon,
    this.prefixText,
    this.suffixWidget,
    this.readOnly = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return LabeledField(
      label: label,
      isRequired: isRequired,
      child: FormField<String>(
        // The FormField's own value misses text written straight to the
        // controller, such as a loaded record or a scanned barcode.
        validator: validator == null
            ? null
            : (_) => validator!(controller.text),
        // Clears an error as soon as the text is valid, not at the next save.
        autovalidateMode: AutovalidateMode.onUserInteractionIfError,
        builder: (field) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              minLines: maxLines,
              maxLines: maxLines,
              readOnly: readOnly,
              onTap: onTap,
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              keyboardType: maxLines > 1
                  ? TextInputType.multiline
                  : keyboardType,
              textInputAction: textInputAction,
              onChanged: (value) {
                field.didChange(value);
                onChanged?.call(value);
              },
              onSubmitted: onFieldSubmitted,
              cursorColor: AppTheme.primaryColor,
              style: AppTheme.fieldValueStyle(isDark),
              decoration: AppTheme.fieldDecoration(
                isDark,
                hintText: hintText,
                prefixIcon: _buildPrefix(),
                suffixIcon: suffixWidget,
                hasError: field.hasError,
              ),
            ),
            if (field.hasError) FieldError(field.errorText!),
          ],
        ),
      ),
    );
  }

  /// The leading [prefixIcon] or [prefixText], if any.
  Widget? _buildPrefix() {
    final color = AppTheme.fieldIconColor(isDark);
    if (prefixIcon != null) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(prefixIcon, size: 22, color: color),
      );
    }
    if (prefixText != null) {
      return Padding(
        padding: const EdgeInsets.only(left: 16, right: 4),
        child: Text(
          prefixText!,
          style: AppTheme.fieldValueStyle(isDark).copyWith(color: color),
        ),
      );
    }
    return null;
  }
}
