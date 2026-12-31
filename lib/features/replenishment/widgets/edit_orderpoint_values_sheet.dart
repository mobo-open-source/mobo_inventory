import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/decimal_input.dart';
import '../../../shared/widgets/forms/field_label.dart';
import '../../../shared/widgets/forms/mobo_search_dropdown_field.dart';

/// The values changed in [EditOrderpointValuesSheet]; an unchanged one is null.
class EditOrderpointValuesResult {
  final double? minQty;
  final double? maxQty;

  /// The order quantity the user typed over the computed one.
  final double? manualToOrderQty;
  final int? locationId;

  const EditOrderpointValuesResult({
    this.minQty,
    this.maxQty,
    this.manualToOrderQty,
    this.locationId,
  });
}

/// Bottom sheet for editing an orderpoint's location, minimum, maximum and
/// order quantity.
class EditOrderpointValuesSheet extends StatefulWidget {
  final double initialMin;
  final double initialMax;
  final double initialToOrder;
  final int? initialLocationId;
  final String initialLocationName;

  /// Loads the locations to choose from, as `id` and `complete_name` rows.
  ///
  /// The location field is hidden when this is null.
  final Future<List<Map<String, dynamic>>> Function()? loadLocations;

  const EditOrderpointValuesSheet({
    super.key,
    required this.initialMin,
    required this.initialMax,
    required this.initialToOrder,
    this.initialLocationId,
    this.initialLocationName = '',
    this.loadLocations,
  });

  /// Opens the sheet. Returns null when it is closed without saving.
  static Future<EditOrderpointValuesResult?> show(
    BuildContext context, {
    required double initialMin,
    required double initialMax,
    required double initialToOrder,
    int? initialLocationId,
    String initialLocationName = '',
    Future<List<Map<String, dynamic>>> Function()? loadLocations,
  }) {
    return showModalBottomSheet<EditOrderpointValuesResult>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => EditOrderpointValuesSheet(
        initialMin: initialMin,
        initialMax: initialMax,
        initialToOrder: initialToOrder,
        initialLocationId: initialLocationId,
        initialLocationName: initialLocationName,
        loadLocations: loadLocations,
      ),
    );
  }

  @override
  State<EditOrderpointValuesSheet> createState() =>
      _EditOrderpointValuesSheetState();
}

/// Holds the form fields, the locations and the validation message.
class _EditOrderpointValuesSheetState extends State<EditOrderpointValuesSheet> {
  late final TextEditingController _minCtrl;
  late final TextEditingController _maxCtrl;
  late final TextEditingController _toOrderCtrl;
  String? _error;

  int? _locationId;

  /// Location names by id; only the current location until the rest load.
  Map<int, String> _locations = {};
  bool _loadingLocations = false;

  @override
  void initState() {
    super.initState();
    _locationId = widget.initialLocationId;
    if (_locationId != null) {
      _locations = {_locationId!: widget.initialLocationName};
    }
    _loadLocations();
    _minCtrl = TextEditingController(
      text: formatDecimalInput(widget.initialMin),
    );
    _maxCtrl = TextEditingController(
      text: formatDecimalInput(widget.initialMax),
    );
    _toOrderCtrl = TextEditingController(
      text: formatDecimalInput(widget.initialToOrder),
    );
  }

  Future<void> _loadLocations() async {
    final load = widget.loadLocations;
    if (load == null) return;
    setState(() => _loadingLocations = true);
    try {
      final rows = await load();
      if (!mounted) return;
      setState(() {
        _locations = {
          ..._locations,
          for (final r in rows)
            r['id'] as int: r['complete_name']?.toString() ?? '',
        };
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load locations');
    } finally {
      if (mounted) setState(() => _loadingLocations = false);
    }
  }

  @override
  void dispose() {
    _minCtrl.dispose();
    _maxCtrl.dispose();
    _toOrderCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : Colors.grey[50],
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.lg),
        ),
      ),
      child: SafeArea(
        top: false,
        // Scrolls when the form does not fit, as in landscape or with the
        // keyboard up.
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 8),
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.grey[700] : Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              _buildHeader(isDark),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.loadLocations != null) ...[
                      MoboSearchDropdownField<int>(
                        label: 'Location',
                        hintText: 'Select location',
                        searchHint: 'Search locations...',
                        isDark: isDark,
                        compact: true,
                        isLoading: _loadingLocations,
                        selectedItem: _locationId,
                        items: _locations.keys.toList(),
                        displayText: (id) => _locations[id] ?? '',
                        onChanged: (id) =>
                            setState(() => _locationId = id ?? _locationId),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: _numberField(
                            isDark,
                            label: 'Min',
                            controller: _minCtrl,
                            defaultWhenEmpty: true,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _numberField(
                            isDark,
                            label: 'Max',
                            controller: _maxCtrl,
                            defaultWhenEmpty: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _numberField(
                      isDark,
                      label: 'Order Qty (Manual)',
                      controller: _toOrderCtrl,
                    ),
                    if (_error != null) FieldError(_error!),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _onSave,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          backgroundColor: theme.primaryColor,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        child: const Text(
                          'Save',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The title, with a close button in the top-right corner.
  Widget _buildHeader(bool isDark) {
    return Padding(
      // The button has 13px of blank space around its icon, so an inset of 3
      // lines the icon up with the 16px inset of the fields.
      padding: const EdgeInsets.only(left: 16, right: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Edit Replenishment Values',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.pop(context),
            icon: Icon(
              Icons.close,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  /// A labelled number field.
  ///
  /// [defaultWhenEmpty] fills in `0.0` when the user leaves the field blank.
  Widget _numberField(
    bool isDark, {
    required String label,
    required TextEditingController controller,
    bool defaultWhenEmpty = false,
  }) {
    return LabeledField(
      label: label,
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onTapOutside: (_) {
          if (defaultWhenEmpty && controller.text.trim().isEmpty) {
            controller.text = '0.0';
          }
          FocusManager.instance.primaryFocus?.unfocus();
        },
        cursorColor: AppTheme.primaryColor,
        style: AppTheme.fieldValueStyle(isDark),
        decoration: AppTheme.fieldDecoration(isDark, hintText: label),
      ),
    );
  }

  /// Validates the form and closes the sheet with the result.
  void _onSave() {
    setState(() => _error = null);

    final min = parseDecimalInput(_minCtrl.text);
    final max = parseDecimalInput(_maxCtrl.text);
    final toOrder = parseDecimalInput(_toOrderCtrl.text);

    if (min == null || max == null) {
      _error = 'Min and Max are required numbers';
      setState(() {});
      return;
    }
    if (min < 0 || max < 0) {
      _error = 'Values cannot be negative';
      setState(() {});
      return;
    }
    if (min > max) {
      _error = 'Min cannot be greater than Max';
      setState(() {});
      return;
    }
    if (toOrder == null && _toOrderCtrl.text.trim().isNotEmpty) {
      _error = 'Order qty must be a number';
      setState(() {});
      return;
    }
    if (toOrder != null && toOrder < 0) {
      _error = 'Order qty cannot be negative';
      setState(() {});
      return;
    }

    // Compared with the text the field opened with, so that a value shown with
    // fewer decimals than Odoo holds does not count as a change.
    double? changed(double? value, double initial) =>
        value == parseDecimalInput(formatDecimalInput(initial)) ? null : value;

    Navigator.pop(
      context,
      EditOrderpointValuesResult(
        minQty: changed(min, widget.initialMin),
        maxQty: changed(max, widget.initialMax),
        manualToOrderQty: changed(toOrder, widget.initialToOrder),
        locationId: _locationId != widget.initialLocationId
            ? _locationId
            : null,
      ),
    );
  }
}
