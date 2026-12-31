import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// The label above a form field, with a red ` *` when [isRequired].
class FieldLabel extends StatelessWidget {
  final String text;
  final bool isRequired;

  const FieldLabel(this.text, {super.key, this.isRequired = false});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final style = AppTheme.fieldLabelStyle(isDark);
    if (!isRequired) return Text(text, style: style);

    return Text.rich(
      TextSpan(
        text: text,
        style: style,
        children: const [
          TextSpan(
            text: ' *',
            style: TextStyle(
              color: StatusColors.red,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

/// A [FieldLabel] above its [child], with the standard gap between them.
class LabeledField extends StatelessWidget {
  final String label;
  final bool isRequired;
  final Widget child;

  const LabeledField({
    super.key,
    required this.label,
    required this.child,
    this.isRequired = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(label, isRequired: isRequired),
        const SizedBox(height: 10),
        child,
      ],
    );
  }
}

/// The red error message under an invalid field.
class FieldError extends StatelessWidget {
  final String message;

  const FieldError(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 4),
      child: Text(
        message,
        style: const TextStyle(color: StatusColors.red, fontSize: 12),
      ),
    );
  }
}
