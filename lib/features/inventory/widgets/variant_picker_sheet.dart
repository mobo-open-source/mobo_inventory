import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../models/inventory_product.dart';

/// Bottom sheet to pick which variant of a product to open, locate or count.
///
/// The list scrolls under a pinned title; on a very short screen the whole
/// sheet scrolls. Pops the chosen variant, or null when dismissed.
class VariantPickerSheet extends StatelessWidget {
  final List<InventoryProduct> variants;

  const VariantPickerSheet({super.key, required this.variants});

  /// The widest the sheet gets on a large screen.
  static const double maxWidth = 640;

  /// Below this height the pinned header would leave the list no room.
  static const double _minHeightForPinnedHeader = 200;

  /// Opens the sheet and returns the chosen variant.
  static Future<InventoryProduct?> show(
    BuildContext context, {
    required List<InventoryProduct> variants,
  }) {
    return showModalBottomSheet<InventoryProduct>(
      context: context,
      // The sheet's own Material draws the background and corners.
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: maxWidth),
      builder: (_) => VariantPickerSheet(variants: variants),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final isLandscape = media.orientation == Orientation.landscape;
    final heightCap = media.size.height * (isLandscape ? 0.9 : 0.6);
    final bottomInset = media.padding.bottom;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: heightCap),
      // A Material, so the rows' ink splashes show on it.
      child: Material(
        color: isDark ? AppTheme.darkSurface : Colors.grey[50],
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.lg),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final header = _buildHeader(context, isDark);

            if (constraints.maxHeight < _minHeightForPinnedHeader) {
              return SingleChildScrollView(
                padding: EdgeInsets.only(bottom: bottomInset + 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    for (var i = 0; i < variants.length; i++) ...[
                      if (i > 0) _divider(isDark),
                      _buildItem(context, variants[i], isDark),
                    ],
                  ],
                ),
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                Flexible(
                  child: ListView.separated(
                    key: const ValueKey('variantPickerList'),
                    shrinkWrap: true,
                    padding: EdgeInsets.only(bottom: bottomInset + 8),
                    itemCount: variants.length,
                    separatorBuilder: (_, __) => _divider(isDark),
                    itemBuilder: (context, i) =>
                        _buildItem(context, variants[i], isDark),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isDark) {
    return Column(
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
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Select Variant',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(
                  Icons.close,
                  color: isDark ? Colors.white70 : Colors.black54,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _divider(bool isDark) =>
      Divider(height: 1, color: isDark ? Colors.white10 : Colors.black12);

  Widget _buildItem(BuildContext context, InventoryProduct v, bool isDark) {
    final onHand = 'On hand: ${v.qtyOnHand.toStringAsFixed(2)} ${v.uomName}';
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      title: Text(
        v.displayname.isNotEmpty ? v.displayname : v.name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: isDark ? Colors.white : Colors.black87,
        ),
      ),
      subtitle: Text(
        onHand,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600]),
      ),
      trailing: Icon(
        Icons.chevron_right,
        color: isDark ? Colors.grey[400] : Colors.grey[600],
      ),
      onTap: () => Navigator.of(context).pop(v),
    );
  }
}
