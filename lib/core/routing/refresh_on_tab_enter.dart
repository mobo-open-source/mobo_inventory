import 'package:flutter/widgets.dart';
import '../services/connectivity_service.dart';

/// Announces which bottom navigation tab the user has just opened.
///
/// The tabs sit in an indexed stack that keeps every visited screen alive, so a
/// screen loads only the first time its tab is opened. Listening here lets it
/// load again, and show records added in Odoo meanwhile.
///
/// `MainShell` announces a switch to another tab, and the bottom bar a tap on
/// the tab already open.
class TabEnterNotifier extends ChangeNotifier {
  TabEnterNotifier._();
  static final TabEnterNotifier instance = TabEnterNotifier._();

  int _selectionCount = 0;
  int _branch = -1;

  /// Grows by one with every announcement, so a listener can tell a new one
  /// from a notification that was not for it.
  int get selectionCount => _selectionCount;

  /// The shell branch (see `AccessRightsService`'s branch constants) that was
  /// opened by the latest announcement.
  int get branch => _branch;

  /// Announces that the tab of [branch] was opened.
  void entered(int branch) {
    _branch = branch;
    _selectionCount++;
    notifyListeners();
  }
}

/// Reloads a tab screen's data each time its tab is opened: on a switch from
/// another tab, or a tap on it while open.
///
/// The first visit is left to the screen's own load in `initState`. Nothing is
/// reloaded while the server is unreachable, because a failed reload could
/// replace the data on screen with an error.
mixin RefreshOnTabEnter<T extends StatefulWidget> on State<T> {
  /// This screen's branch in the bottom navigation (an `AccessRightsService`
  /// branch constant).
  int get tabBranch;

  /// Reloads the screen's data, keeping its search and filters.
  Future<void> onTabEntered();

  final TabEnterNotifier _tabEnter = TabEnterNotifier.instance;
  int _seenTabSelection = 0;
  bool _tabFirstFrameDone = false;
  bool _tabRefreshRunning = false;

  @override
  void initState() {
    super.initState();
    _seenTabSelection = _tabEnter.selectionCount;
    _tabEnter.addListener(_handleTabEnter);
    // The announcement that opened this tab for the first time arrives after
    // this frame. It must not load the data a second time.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tabFirstFrameDone = true;
    });
  }

  /// Reloads when the latest announcement is new and for this tab.
  void _handleTabEnter() {
    if (_tabEnter.selectionCount == _seenTabSelection) return;
    _seenTabSelection = _tabEnter.selectionCount;
    if (!mounted ||
        !_tabFirstFrameDone ||
        _tabEnter.branch != tabBranch ||
        _tabRefreshRunning ||
        !ConnectivityService.instance.lastKnownServerReachable) {
      return;
    }
    _runTabRefresh();
  }

  /// Runs [onTabEntered], one run at a time.
  Future<void> _runTabRefresh() async {
    _tabRefreshRunning = true;
    try {
      await onTabEntered();
    } catch (_) {
      // Best effort: the screen keeps showing what it has.
    } finally {
      _tabRefreshRunning = false;
    }
  }

  @override
  void dispose() {
    _tabEnter.removeListener(_handleTabEnter);
    super.dispose();
  }
}
