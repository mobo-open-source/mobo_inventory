import 'package:flutter/material.dart';

/// Whether the screen is too short to keep a list screen's header (search bar,
/// filter chips, group summary) pinned above its list.
///
/// In practice this is a phone in landscape; tablets in landscape are taller.
bool isCompactHeight(BuildContext context) =>
    MediaQuery.sizeOf(context).height < 500;

/// Lays out a list screen's [header] above its [body].
///
/// On a normal-height screen the header stays pinned above the list. On a short
/// one (see [isCompactHeight]) it scrolls away with the list, so the list gets
/// the whole height.
///
/// For that to work, the vertical scrollable inside [body] must not have its
/// own `controller`: it has to pick up the [PrimaryScrollController] that
/// [NestedScrollView] provides. On a normal-height screen the body is cut off
/// from any ancestor [PrimaryScrollController], so the same scrollable falls
/// back to a private one.
///
/// Anything that should sit at the top of the list on a short screen, such as a
/// "N groups · Expand All" row, belongs in [body] as the scrollable's first
/// item, so it scrolls too.
class CollapsibleHeaderLayout extends StatefulWidget {
  const CollapsibleHeaderLayout({
    super.key,
    required this.header,
    required this.body,
  });

  final Widget header;
  final Widget body;

  @override
  State<CollapsibleHeaderLayout> createState() =>
      _CollapsibleHeaderLayoutState();
}

/// Keeps the header's state when rotating swaps one layout for the other.
class _CollapsibleHeaderLayoutState extends State<CollapsibleHeaderLayout> {
  /// Moves the header across when the layout changes instead of rebuilding it,
  /// so a focused search field keeps its focus and keyboard.
  ///
  /// The body has no key: its scroll position can't move between the two
  /// layouts, so it is rebuilt and starts at the top.
  final GlobalKey _headerKey = GlobalKey(debugLabel: 'CollapsibleHeader');

  @override
  Widget build(BuildContext context) {
    final header = KeyedSubtree(key: _headerKey, child: widget.header);

    if (!isCompactHeight(context)) {
      return Column(
        children: [
          header,
          Expanded(child: PrimaryScrollController.none(child: widget.body)),
        ],
      );
    }

    return NestedScrollView(
      headerSliverBuilder: (context, _) => [SliverToBoxAdapter(child: header)],
      body: widget.body,
    );
  }
}
