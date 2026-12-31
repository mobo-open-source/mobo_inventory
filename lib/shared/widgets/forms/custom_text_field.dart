import 'package:flutter/material.dart';

import '../mobo/mobo_text_field.dart';

/// Labelled text field for create and edit forms, drawn by [MoboTextField].
///
/// [isDark] and [showBorder] have no effect: the field takes the brightness
/// from the theme and always draws its own border.
class CustomTextField extends StatelessWidget {
  final TextEditingController controller;
  final String labelText;
  final String? hintText;
  final String? Function(String?)? validator;
  final bool isDark;

  /// Marks the label with a red asterisk.
  ///
  /// It is not inferred from [validator], because optional fields can have a
  /// validator too.
  final bool isRequired;
  final bool showBorder;
  final TextInputType? keyboardType;
  final int? maxLines;
  final Widget? suffixIcon;
  final ValueChanged<String>? onChanged;

  const CustomTextField({
    required this.controller,
    required this.labelText,
    this.hintText,
    this.validator,
    this.isDark = false,
    this.isRequired = false,
    this.showBorder = false,
    this.keyboardType,
    this.maxLines = 1,
    this.suffixIcon,
    this.onChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return MoboTextField(
      controller: controller,
      label: labelText,
      isRequired: isRequired,
      hintText: hintText,
      validator: validator,
      onChanged: onChanged,
      keyboardType: keyboardType,
      maxLines: maxLines,
      suffixIcon: suffixIcon,
    );
  }
}
