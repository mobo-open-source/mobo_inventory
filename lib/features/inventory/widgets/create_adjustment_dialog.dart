import 'package:flutter/material.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/decimal_input.dart';
import '../../../shared/widgets/forms/mobo_search_dropdown_field.dart';
import '../utils/inventory_access.dart';

/// What the user chose in [CreateAdjustmentDialog].
class CreateAdjustmentResult {
  final int locationId;
  final double countedQuantity;

  /// Whether to apply the count right away.
  ///
  /// False for a user who may record counts but not apply them; a stock manager
  /// applies it later.
  final bool apply;

  const CreateAdjustmentResult({
    required this.locationId,
    required this.countedQuantity,
    this.apply = true,
  });
}

/// Asks for an internal location and a counted quantity, then creates the count
/// and applies it.
///
/// A user who may not apply adjustments gets "Save Count" instead, which leaves
/// the count for a stock manager.
///
/// The title and footer stay pinned while the fields scroll. When even that
/// does not fit (a landscape phone with the keyboard up), the whole dialog
/// scrolls. Pops a [CreateAdjustmentResult], or null when cancelled.
class CreateAdjustmentDialog extends StatefulWidget {
  /// `stock.location` rows with `id` and `complete_name` / `name`.
  final List<Map<String, dynamic>> locations;
  final int? initialLocationId;

  /// Saves the count while the dialog stays open and its button shows progress.
  ///
  /// The dialog pops its result once this completes.
  final Future<void> Function(CreateAdjustmentResult result)? onSubmit;

  const CreateAdjustmentDialog({
    super.key,
    required this.locations,
    this.initialLocationId,
    this.onSubmit,
  });

  /// Opens the dialog. Tapping outside does not close it.
  static Future<CreateAdjustmentResult?> show(
    BuildContext context, {
    required List<Map<String, dynamic>> locations,
    int? initialLocationId,
    Future<void> Function(CreateAdjustmentResult result)? onSubmit,
  }) {
    return showDialog<CreateAdjustmentResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CreateAdjustmentDialog(
        locations: locations,
        initialLocationId: initialLocationId,
        onSubmit: onSubmit,
      ),
    );
  }

  @override
  State<CreateAdjustmentDialog> createState() => _CreateAdjustmentDialogState();
}

/// Holds the chosen location, the typed quantity and the saving state.
class _CreateAdjustmentDialogState extends State<CreateAdjustmentDialog> {
  static const double _maxWidth = 480;
  static const double _buttonHeight = 48;

  /// Below this height the pinned title and footer would leave the fields no
  /// room, so everything scrolls together.
  static const double _minHeightForPinnedChrome = 260;

  final TextEditingController _qtyController = TextEditingController();
  int? _locationId;
  String? _qtyError;

  /// True while [CreateAdjustmentDialog.onSubmit] runs.
  bool _saving = false;

  /// Whether the user may apply counts; refreshed on every build.
  bool _canApply = true;

  @override
  void initState() {
    super.initState();
    _locationId =
        widget.initialLocationId ??
        (widget.locations.isNotEmpty
            ? widget.locations.first['id'] as int?
            : null);
  }

  @override
  void dispose() {
    _qtyController.dispose();
    super.dispose();
  }

  String _locationLabel(int id) {
    final l = widget.locations.firstWhere(
      (e) => e['id'] == id,
      orElse: () => const {},
    );
    final complete = l['complete_name'];
    if (complete is String && complete.isNotEmpty) return complete;
    final name = l['name'];
    if (name is String && name.isNotEmpty) return name;
    return 'Location';
  }

  /// The typed quantity; a comma works as the decimal separator too.
  double? get _parsedQty => parseDecimalInput(_qtyController.text);

  /// Checks the quantity, runs [CreateAdjustmentDialog.onSubmit] and closes.
  Future<void> _submit() async {
    if (_saving) return;
    final qty = _parsedQty;
    final locationId = _locationId;
    if (qty == null || qty < 0) {
      setState(() => _qtyError = 'Enter a counted quantity of 0 or more');
      return;
    }
    if (locationId == null) return;
    final result = CreateAdjustmentResult(
      locationId: locationId,
      countedQuantity: qty,
      apply: _canApply,
    );
    final onSubmit = widget.onSubmit;
    if (onSubmit != null) {
      setState(() => _saving = true);
      try {
        await onSubmit(result);
      } finally {
        if (mounted) setState(() => _saving = false);
      }
    }
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _canApply = InventoryAccess.watch(context).canApplyInventoryAdjustment;
    final media = MediaQuery.of(context);
    final isLandscape = media.orientation == Orientation.landscape;

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
      clipBehavior: Clip.antiAlias,
      // Tighter than the default, for narrow phones and landscape. The Dialog
      // itself adds the keyboard inset.
      insetPadding: EdgeInsets.symmetric(
        horizontal: isLandscape ? 24 : 20,
        vertical: isLandscape ? 12 : 24,
      ),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: _maxWidth),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final title = _buildTitleBar(isDark);
          final fields = _buildFields(isDark);
          final footer = _buildFooter();

          if (constraints.maxHeight < _minHeightForPinnedChrome) {
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [title, fields, footer],
              ),
            );
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title,
              Flexible(child: SingleChildScrollView(child: fields)),
              footer,
            ],
          );
        },
      ),
    );
  }

  Widget _buildTitleBar(bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Create Inventory Adjustment',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Close',
            icon: Icon(
              Icons.close,
              color: isDark ? Colors.white70 : Colors.black54,
            ),
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildFields(bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MoboSearchDropdownField<int>(
            label: 'Location',
            hintText: 'Select location',
            isDark: isDark,
            showSearch: widget.locations.length > 8,
            selectedItem: _locationId,
            items: [for (final l in widget.locations) l['id'] as int],
            displayText: _locationLabel,
            onChanged: (v) => setState(() => _locationId = v ?? _locationId),
          ),
          const SizedBox(height: 16),
          _buildQuantityField(isDark),
          if (!_canApply) ...[
            const SizedBox(height: 12),
            Text(
              'The count is saved for a stock manager to apply.',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The quantity field with its label and error line.
  Widget _buildQuantityField(bool isDark) {
    final hasError = _qtyError != null;
    OutlineInputBorder border(Color? color, double width) => OutlineInputBorder(
      borderSide: color == null
          ? AppTheme.restingBorderSide(isDark)
          : BorderSide(color: color, width: width),
      borderRadius: BorderRadius.circular(AppRadius.segment),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Counted Quantity',
          style: TextStyle(
            color: isDark ? Colors.white60 : Colors.black54,
            fontSize: 16,
            fontWeight: FontWeight.normal,
          ),
        ),
        const SizedBox(height: 10),
        TextFormField(
          key: const ValueKey('countedQuantityField'),
          controller: _qtyController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _submit(),
          onChanged: (_) {
            if (_qtyError != null) setState(() => _qtyError = null);
          },
          onTapOutside: (_) {
            // An emptied quantity becomes 0.0 rather than staying blank.
            if (_qtyController.text.trim().isEmpty) {
              _qtyController.text = '0.0';
            }
            FocusManager.instance.primaryFocus?.unfocus();
          },
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : Colors.black,
          ),
          decoration: InputDecoration(
            hintText: 'Quantity',
            hintStyle: TextStyle(
              fontWeight: FontWeight.w400,
              fontStyle: FontStyle.italic,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
            filled: true,
            fillColor: isDark ? Colors.grey[850] : AppTheme.inputFill,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 14,
            ),
            enabledBorder: border(hasError ? StatusColors.red : null, 1),
            focusedBorder: border(
              hasError ? StatusColors.red : AppTheme.primaryColor,
              2,
            ),
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: hasError
              ? Padding(
                  key: const ValueKey('qtyError'),
                  padding: const EdgeInsets.only(top: 4, left: 4),
                  child: Text(
                    _qtyError!,
                    style: const TextStyle(
                      color: StatusColors.red,
                      fontSize: 12,
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  /// The single full-width action.
  ///
  /// There is no Cancel: the × in the title bar closes the dialog. The label
  /// scales down to fit instead of wrapping.
  Widget _buildFooter() {
    Widget label(String text) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
    );

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
    );
    const padding = EdgeInsets.symmetric(horizontal: 8, vertical: 12);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: _buttonHeight,
              child: ElevatedButton(
                key: const ValueKey('adjustmentApplyButton'),
                onPressed: _locationId == null || _saving ? null : _submit,
                style: ElevatedButton.styleFrom(
                  elevation: 0,
                  backgroundColor: AppTheme.primaryColor,
                  foregroundColor: Colors.white,
                  // Grey is for no location picked, not for a save in progress.
                  disabledBackgroundColor: _saving
                      ? AppTheme.primaryColor
                      : AppTheme.disabledButtonFillFor(
                          Theme.of(context).brightness == Brightness.dark,
                        ),
                  disabledForegroundColor: _saving
                      ? Colors.white
                      : AppTheme.disabledButtonText,
                  shape: shape,
                  padding: padding,
                ),
                child: _saving
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          LoadingAnimationWidget.staggeredDotsWave(
                            color: Colors.white,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: label(
                              _canApply ? 'Applying...' : 'Saving...',
                            ),
                          ),
                        ],
                      )
                    : label(_canApply ? 'Create & Apply' : 'Save Count'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
