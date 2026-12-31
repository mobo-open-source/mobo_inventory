import 'package:flutter/material.dart';
import '../../../shared/widgets/cards/group_section_card.dart';
import '../models/warehouse_model.dart';
import 'warehouse_list_tile.dart';

/// One group of the grouped warehouse list.
///
/// The warehouses are already loaded, so the tile only remembers whether it is
/// open.
class WarehouseGroupTile extends StatefulWidget {
  final String groupKey;
  final int count;
  final List<Warehouse> items;
  final bool isDark;
  final ThemeData theme;

  const WarehouseGroupTile({
    super.key,
    required this.groupKey,
    required this.count,
    required this.items,
    required this.isDark,
    required this.theme,
  });

  @override
  State<WarehouseGroupTile> createState() => _WarehouseGroupTileState();
}

/// Remembers whether the group is open.
class _WarehouseGroupTileState extends State<WarehouseGroupTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return GroupSectionCard(
      title: widget.groupKey,
      subtitle:
          '${widget.count} ${widget.count == 1 ? 'warehouse' : 'warehouses'}',
      isExpanded: _expanded,
      onToggle: () => setState(() => _expanded = !_expanded),
      body: Column(
        children: widget.items
            .map(
              (w) => WarehouseListTile(
                key: ValueKey(w.id),
                warehouse: w,
                isDark: widget.isDark,
              ),
            )
            .toList(),
      ),
    );
  }
}
