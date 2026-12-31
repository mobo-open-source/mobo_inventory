import 'package:flutter/widgets.dart';

import '../core/services/session_service.dart';
import '../core/utils/clear_providers.dart';

/// Resets every account-scoped provider whenever the signed-in account changes,
/// so no screen can show, or add to, another account's data.
///
/// Every way the account can change (login, logout, switching, adding an
/// account, two-factor sign-in, forced sign-out) moves
/// [SessionService.currentSession], so this one listener covers them all.
///
/// An account is `serverUrl|database|userId`: picking another company within it
/// resets nothing. A refused switch never reaches [SessionService], so it
/// resets nothing either.
class AccountChangeListener extends StatefulWidget {
  const AccountChangeListener({super.key, required this.child});

  final Widget child;

  @override
  State<AccountChangeListener> createState() => _AccountChangeListenerState();
}

/// Compares the current account with the last one seen.
class _AccountChangeListenerState extends State<AccountChangeListener> {
  final SessionService _sessionService = SessionService.instance;

  /// The account the providers currently hold data for.
  ///
  /// The account restored at launch only sets this value: it is where the app
  /// starts, not a change.
  String? _accountKey;

  /// Whether [_accountKey] has been set from a loaded session service.
  bool _observed = false;

  @override
  void initState() {
    super.initState();
    _sessionService.addListener(_onSessionChanged);
    _onSessionChanged();
  }

  @override
  void dispose() {
    _sessionService.removeListener(_onSessionChanged);
    super.dispose();
  }

  /// Resets the providers when the account differs from [_accountKey].
  void _onSessionChanged() {
    if (!_sessionService.isInitialized) return;

    final session = _sessionService.currentSession;
    final key = session == null
        ? null
        : '${session.serverUrl}|${session.database}|${session.userId}';

    if (!_observed) {
      _observed = true;
      _accountKey = key;
      return;
    }
    if (key == _accountKey) return;

    _accountKey = key;
    // The session service is still notifying here, and the reset notifies other
    // providers. A microtask, because a post-frame callback would wait for a
    // frame that nothing may have scheduled.
    Future.microtask(() {
      if (mounted) resetAllAppProviders(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
