import 'package:flutter/material.dart';

import 'mobo_search_filter_bar.dart';

/// Search field with an optional filter button.
///
/// The same bar as [MoboSearchFilterBar], without extra actions in the field.
class MoboSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final VoidCallback? onFilterTap;
  final ValueChanged<String>? onChanged;
  final bool readOnly;
  final bool hasActiveFilter;

  const MoboSearchBar({
    super.key,
    required this.controller,
    this.hintText = 'Search...',
    this.onFilterTap,
    this.onChanged,
    this.readOnly = false,
    this.hasActiveFilter = false,
  });

  @override
  Widget build(BuildContext context) {
    return MoboSearchFilterBar(
      controller: controller,
      hintText: hintText,
      onFilterTap: onFilterTap,
      onChanged: onChanged,
      readOnly: readOnly,
      hasActiveFilter: hasActiveFilter,
    );
  }
}
