import 'package:flutter/material.dart';

/// Opens a dropdown panel anchored to a select field.
///
/// Mix it into the field's [State], wrap the field in a
/// [CompositedTransformTarget] with [layerLink], and call [disposePanel] from
/// [dispose]. The panel follows the field as the page scrolls, opens above it
/// when there is no room below, and has a height limit so that its list scrolls
/// instead of running off the screen.
mixin MoboOverlayPanelMixin<T extends StatefulWidget> on State<T> {
  /// Gap between the field and its panel, on whichever side it opens.
  static const double _gap = 6;

  /// Lowest height limit handed to a panel.
  ///
  /// Its title, search box and buttons need this much; a smaller limit would
  /// overflow them instead of scrolling the list.
  static const double _minPanelHeight = 180;

  static const double _maxPanelHeight = 320;

  final LayerLink layerLink = LayerLink();
  OverlayEntry? _entry;

  bool get isPanelOpen => _entry != null;

  /// Closes the panel once another route is pushed over this field.
  ///
  /// The panel is an [OverlayEntry] above every route, so a dialog or page
  /// pushed later would appear underneath it. Reading [ModalRoute.of] here
  /// subscribes this field to its route's status.
  ///
  /// The close must wait for the end of the frame. This runs while the
  /// Navigator is building the pushed route, and removing the entry then
  /// corrupts the Overlay: duplicate `OverlayEntry` keys and widgets built in
  /// the wrong scope.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent && isPanelOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => closePanel());
    }
  }

  /// Opens the panel anchored to this field, unless it is already open.
  ///
  /// [builder] receives the height the panel must fit inside and has to make
  /// its list scroll within that. [searchable] leaves the keyboard open.
  ///
  /// [onBarrierTap] runs instead of [closePanel] when the user taps outside the
  /// panel. A field with a live search box must pass a callback that unfocuses
  /// it before calling [closePanel]. If the box keeps its focus, tapping it
  /// again changes no focus, so the panel never reopens and typed text has no
  /// visible effect.
  void openPanel({
    required Widget Function(BuildContext context, double maxHeight) builder,
    bool searchable = false,
    VoidCallback? onBarrierTap,
  }) {
    if (_entry != null) return;
    final dismiss = onBarrierTap ?? closePanel;

    // An open keyboard takes room from a panel that does not use it.
    if (!searchable) FocusScope.of(context).unfocus();

    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;

    final fieldSize = box.size;
    final fieldTopLeft = box.localToGlobal(Offset.zero);
    final media = MediaQuery.of(context);

    final spaceBelow =
        media.size.height -
        media.padding.bottom -
        (fieldTopLeft.dy + fieldSize.height);
    final spaceAbove = fieldTopLeft.dy - media.padding.top;

    final openUpward =
        spaceBelow < _minPanelHeight + _gap && spaceAbove > spaceBelow;
    final available = openUpward ? spaceAbove : spaceBelow;
    final maxHeight = (available - _gap - 8).clamp(
      _minPanelHeight,
      _maxPanelHeight,
    );

    _entry = OverlayEntry(
      builder: (overlayContext) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: dismiss,
            ),
          ),
          Positioned(
            width: fieldSize.width,
            child: CompositedTransformFollower(
              link: layerLink,
              showWhenUnlinked: false,
              targetAnchor: openUpward
                  ? Alignment.topLeft
                  : Alignment.bottomLeft,
              followerAnchor: openUpward
                  ? Alignment.bottomLeft
                  : Alignment.topLeft,
              offset: Offset(0, openUpward ? -_gap : _gap),
              child: builder(overlayContext, maxHeight),
            ),
          ),
        ],
      ),
    );

    Overlay.of(context).insert(_entry!);
    if (mounted) setState(() {});
  }

  /// Closes the panel and rebuilds the field.
  void closePanel() {
    if (_entry == null) return;
    _entry!.remove();
    _entry = null;
    if (mounted) setState(() {});
  }

  /// Rebuilds the open panel after the current frame.
  ///
  /// The panel is not a descendant of this widget, so marking it dirty while
  /// this widget is building throws.
  void refreshPanel() {
    if (_entry == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _entry?.markNeedsBuild();
    });
  }

  /// Removes the panel without rebuilding the field.
  ///
  /// Call it from [dispose], where the `setState` in [closePanel] would throw.
  void disposePanel() {
    _entry?.remove();
    _entry = null;
  }
}
