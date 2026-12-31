import 'package:flutter/material.dart';
import '../../core/services/offline_error_handler.dart';

/// Starts the app-wide connectivity messages for as long as [child] is shown.
///
/// Hands its own context to [OfflineErrorHandler], which shows a message when
/// the internet connection or the Odoo server is lost or comes back. Those
/// messages need a [Navigator] above this widget.
class ConnectivityListenerWidget extends StatefulWidget {
  final Widget child;

  const ConnectivityListenerWidget({super.key, required this.child});

  @override
  State<ConnectivityListenerWidget> createState() =>
      _ConnectivityListenerWidgetState();
}

/// Keeps the context held by [OfflineErrorHandler] up to date.
class _ConnectivityListenerWidgetState
    extends State<ConnectivityListenerWidget> {
  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        OfflineErrorHandler.instance.initialize(context);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    OfflineErrorHandler.instance.updateContext(context);
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
