import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/theme/app_theme.dart';

/// Full-width banner at the top of the main shell that reports connectivity.
///
/// - Going offline slides down an orange bar.
/// - Coming back online turns the bar green for 3 seconds, then slides it away.
///
/// It has zero height while online, so it takes up no space.
class GlobalNetworkBanner extends StatefulWidget {
  const GlobalNetworkBanner({super.key});

  @override
  State<GlobalNetworkBanner> createState() => _GlobalNetworkBannerState();
}

/// Follows [ConnectivityService] and times the green "back online" bar.
class _GlobalNetworkBannerState extends State<GlobalNetworkBanner> {
  bool _isOnline = true;
  bool _showBackOnline = false;
  Timer? _hideTimer;
  StreamSubscription<bool>? _sub;

  @override
  void initState() {
    super.initState();
    // The stream only reports changes, so the current state is asked for once.
    ConnectivityService.instance.hasInternetAccess().then((v) {
      if (mounted && _isOnline != v) setState(() => _isOnline = v);
    });

    _sub = ConnectivityService.instance.onInternetChanged.listen((isOnline) {
      if (!mounted) return;
      setState(() {
        if (isOnline && !_isOnline) {
          _showBackOnline = true;
          _hideTimer?.cancel();
          _hideTimer = Timer(const Duration(seconds: 3), () {
            if (mounted) setState(() => _showBackOnline = false);
          });
        } else if (!isOnline) {
          _hideTimer?.cancel();
          _showBackOnline = false;
        }
        _isOnline = isOnline;
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool showOffline = !_isOnline;
    final bool visible = showOffline || _showBackOnline;

    final Color bannerColor = showOffline
        ? StatusColors.orange
        : StatusColors.green;

    final String label = showOffline
        ? 'No internet connection'
        : 'Back online — seamless experience restored';

    final IconData icon = showOffline
        ? Icons.wifi_off_rounded
        : Icons.wifi_rounded;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
      height: visible ? 32 : 0,
      color: bannerColor,
      child: visible
          ? SafeArea(
              bottom: false,
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: Colors.white, size: 14),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
            )
          : null,
    );
  }
}
