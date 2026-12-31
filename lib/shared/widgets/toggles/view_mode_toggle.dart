import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

/// Button that names the current view of a list screen and opens a menu to
/// change it.
///
/// [onChanged] gets true for Kanban and false for List, and runs only when the
/// view changes. [keyPrefix] gives the parts keys that tests can find:
/// `${keyPrefix}ViewSelector` for the button, `${keyPrefix}ViewToggleList` and
/// `${keyPrefix}ViewToggleKanban` for the menu entries.
class ViewModeToggle extends StatelessWidget {
  final bool isKanban;
  final bool isDark;
  final ValueChanged<bool> onChanged;
  final String keyPrefix;

  const ViewModeToggle({
    super.key,
    required this.isKanban,
    required this.isDark,
    required this.onChanged,
    required this.keyPrefix,
  });

  static const _list = (
    kanban: false,
    icon: HugeIcons.strokeRoundedLeftToRightListBullet,
    label: 'List',
  );
  static const _kanban = (
    kanban: true,
    icon: Icons.view_kanban,
    label: 'Kanban',
  );

  @override
  Widget build(BuildContext context) {
    final current = isKanban ? _kanban : _list;
    // With very large system text there is no room for the name, so only the
    // icon shows.
    final showLabel = MediaQuery.textScalerOf(context).scale(14) <= 14 * 1.3;
    final textColor = isDark ? Colors.white70 : Colors.black87;
    final itemColor = isDark ? Colors.white : Colors.black;
    final borderColor = isDark ? Colors.grey[700]! : Colors.grey[300]!;

    PopupMenuItem<bool> item(
      ({bool kanban, IconData icon, String label}) view,
    ) {
      final selected = view.kanban == isKanban;
      return PopupMenuItem<bool>(
        key: ValueKey(
          '${keyPrefix}ViewToggle${view.kanban ? 'Kanban' : 'List'}',
        ),
        value: view.kanban,
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          decoration: BoxDecoration(
            color: selected
                ? (isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.grey.withValues(alpha: 0.15))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(view.icon, size: 20, color: itemColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  view.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: itemColor),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return PopupMenuButton<bool>(
      key: ValueKey('${keyPrefix}ViewSelector'),
      tooltip: 'Change view',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 4),
      color: isDark ? Colors.grey[900] : Colors.white,
      elevation: 4,
      constraints: const BoxConstraints(minWidth: 160, maxWidth: 160),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: borderColor),
      ),
      onSelected: (kanban) {
        if (kanban != isKanban) onChanged(kanban);
      },
      itemBuilder: (_) => [item(_list), item(_kanban)],
      child: Container(
        constraints: const BoxConstraints(minHeight: 35),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? Colors.grey[800] : Colors.grey[100],
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(current.icon, size: 17, color: textColor),
            if (showLabel) ...[
              const SizedBox(width: 6),
              Text(
                current.label,
                maxLines: 1,
                style: TextStyle(fontSize: 14, color: textColor),
              ),
            ],
            const SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_down, size: 20, color: itemColor),
          ],
        ),
      ),
    );
  }
}
