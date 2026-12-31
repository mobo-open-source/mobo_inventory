import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import '../../core/theme/app_theme.dart';

/// Centred error message for a screen that could not load its data.
///
/// [serverUnreachable] chooses between the "Server Unreachable" and the general
/// "Connection Error" text. [customMessage] replaces the message but not the
/// title. The Retry button shows only when [onRetry] is set.
class ConnectionStatusWidget extends StatelessWidget {
  final bool serverUnreachable;
  final VoidCallback? onRetry;
  final String? customMessage;

  const ConnectionStatusWidget({
    super.key,
    this.serverUnreachable = false,
    this.onRetry,
    this.customMessage,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: StatusColors.red.withValues(alpha: isDark ? 0.2 : 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                serverUnreachable
                    ? HugeIcons.strokeRoundedWifiDisconnected02
                    : HugeIcons.strokeRoundedAlert02,
                size: 40,
                color: isDark ? StatusColors.errorIcon : StatusColors.red,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              serverUnreachable ? 'Server Unreachable' : 'Connection Error',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              customMessage ??
                  (serverUnreachable
                      ? 'Unable to connect to the server.\nPlease check your internet connection.'
                      : 'Something went wrong.\nPlease try again.'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
                height: 1.5,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 32),
              ElevatedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: 20),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).primaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
