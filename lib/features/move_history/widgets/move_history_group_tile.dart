import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/widgets/cards/group_section_card.dart';
import '../models/move_history_item.dart';
import 'move_history_list_tile.dart';
import '../../../core/routing/app_routes.dart';

/// One collapsible group of the grouped move history.
class MoveHistoryGroupTile extends StatelessWidget {
  final String groupKey;

  /// The group's move lines on the server, not just those loaded.
  final int count;

  /// The group's loaded move lines; null while they load.
  final List<MoveHistoryItem>? items;
  final bool isDark;
  final ThemeData theme;
  final bool isExpanded;
  final VoidCallback onToggle;

  /// Loads the move lines again; set when the last load failed.
  final VoidCallback? onRetry;

  /// Shown under the move lines, e.g. "Load more".
  final Widget? footer;

  const MoveHistoryGroupTile({
    super.key,
    required this.groupKey,
    required this.count,
    required this.items,
    required this.isDark,
    required this.theme,
    required this.isExpanded,
    required this.onToggle,
    this.onRetry,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return GroupSectionCard(
      title: groupKey,
      subtitle: '$count ${count == 1 ? 'move' : 'moves'}',
      isExpanded: isExpanded,
      onToggle: onToggle,
      isLoading: items == null,
      onRetry: onRetry,
      body: Column(
        children: [
          for (final item in items ?? const <MoveHistoryItem>[])
            GestureDetector(
              onTap: () {
                context.pushNamed(AppRoutes.moveHistoryDetail, extra: item);
              },
              child: MoveHistoryListTile(item: item, isDark: isDark),
            ),
          if (footer != null) footer!,
        ],
      ),
    );
  }
}
