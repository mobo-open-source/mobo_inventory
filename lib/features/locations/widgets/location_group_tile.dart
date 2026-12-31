import 'package:flutter/material.dart';
import '../../../shared/widgets/cards/group_section_card.dart';
import '../models/location_model.dart';
import '../widgets/location_list_tile.dart';

/// One group of the grouped location list, opened and closed in place.
///
/// Its locations are already loaded, so opening it fetches nothing.
class LocationGroupTile extends StatefulWidget {
  final String groupKey;
  final int count;
  final List<StockLocation> items;
  final bool isDark;
  final ThemeData theme;

  const LocationGroupTile({
    super.key,
    required this.groupKey,
    required this.count,
    required this.items,
    required this.isDark,
    required this.theme,
  });

  @override
  State<LocationGroupTile> createState() => _LocationGroupTileState();
}

/// Remembers whether the group is open.
class _LocationGroupTileState extends State<LocationGroupTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return GroupSectionCard(
      title: widget.groupKey,
      subtitle:
          '${widget.count} ${widget.count == 1 ? 'location' : 'locations'}',
      isExpanded: _expanded,
      onToggle: () => setState(() => _expanded = !_expanded),
      body: Column(
        children: widget.items
            .map(
              (loc) => LocationListTile(
                key: ValueKey(loc.id),
                location: loc,
                isDark: widget.isDark,
              ),
            )
            .toList(),
      ),
    );
  }
}
