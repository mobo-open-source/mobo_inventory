import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/session_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../../../core/services/connectivity_service.dart';
import '../../../core/services/biometric_context_service.dart';
import '../../../core/services/inventory_access_service.dart';
import '../../../core/utils/module_missing_dialog.dart';
import '../../../shared/widgets/dialogs/access_denied_dialog.dart';
import '../../../shared/widgets/dialogs/common_dialog.dart';
import '../../../shared/widgets/snackbars/custom_snackbar.dart';
import '../../../core/routing/app_routes.dart';
import '../../login/pages/login_layout.dart'
    show DatabaseExpiry, DatabaseExpiredException;
import '../../login/pages/totp_page.dart';
import '../../../shared/widgets/odoo_avatar.dart';

/// An expandable tile that lists the other saved accounts and lets the user
/// switch to, remove or add one.
class SwitchAccountWidget extends StatelessWidget {
  const SwitchAccountWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color subtitleColor = isDark ? Colors.grey[400]! : Colors.grey[600]!;
    final Color iconColor = isDark ? Colors.grey[400]! : Colors.grey[600]!;

    return Consumer<SessionService>(
      builder: (context, sessionService, child) {
        final otherAccounts = sessionService.storedAccounts
            .where((account) => !_isCurrentAccount(account, sessionService))
            .toList();

        final accountCount = otherAccounts.length;

        return ExpansionTile(
          // Without a shape, an expanded ExpansionTile draws divider lines.
          shape: const Border(),
          collapsedShape: const Border(),
          iconColor: AppTheme.primaryColor,
          collapsedIconColor: iconColor,
          leading: Icon(HugeIcons.strokeRoundedUserSwitch, color: iconColor),
          title: Text(
            'Switch Accounts',
            style: TextStyle(
              color: isDark ? Colors.white : Colors.black87,
              fontWeight: FontWeight.w500,
            ),
          ),
          subtitle: Text(
            accountCount > 0
                ? '$accountCount other account${accountCount != 1 ? 's' : ''} available'
                : 'Add multiple accounts to switch quickly',
            style: TextStyle(color: subtitleColor),
          ),
          children: [
            if (accountCount == 0)
              _buildEmptyState(context, sessionService)
            else
              ...otherAccounts.map(
                (account) => _buildAccountTile(
                  context,
                  account,
                  sessionService,
                  isCurrent: false,
                ),
              ),
            _buildAddAccountButton(context),
          ],
        );
      },
    );
  }

  /// Whether [account] is the signed-in user on the same server and database.
  bool _isCurrentAccount(
    Map<String, dynamic> account,
    SessionService sessionService,
  ) {
    final currentSession = sessionService.currentSession;
    if (currentSession == null) return false;

    return account['userId']?.toString() == currentSession.userId.toString() &&
        account['serverUrl'] == currentSession.serverUrl &&
        account['database'] == currentSession.database;
  }

  Widget _buildEmptyState(BuildContext context, SessionService sessionService) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: Theme.of(context).primaryColor.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              HugeIcons.strokeRoundedUserAdd01,
              size: 30,
              color: Theme.of(context).primaryColor,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'No Other Accounts',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Add multiple accounts to switch between them quickly',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountTile(
    BuildContext context,
    Map<String, dynamic> account,
    SessionService sessionService, {
    required bool isCurrent,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: isCurrent
            ? (isDark
                  ? StatusColors.backgroundDark(StatusColors.blue)
                  : StatusColors.backgroundLight(StatusColors.blue))
            : (isDark ? Colors.grey[800] : Colors.grey[50]),
        border: Border.all(
          color: isCurrent
              ? StatusColors.blue
              : (isDark ? Colors.grey[700]! : Colors.grey[200]!),
          width: isCurrent ? 2 : 1,
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: _buildUserAvatar(account, isCurrent, isDark),
        title: Row(
          children: [
            Expanded(
              child: Text(
                account['userName'] ?? 'Unknown User',
                style: TextStyle(
                  color: isDark ? Colors.white : Colors.black87,
                  fontSize: 14,
                  fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            if (isCurrent)
              StatusColors.buildStatusBadge(
                'Current',
                StatusColors.blue,
                isDark: isDark,
              ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(
              account['database'] ?? 'Unknown Database',
              style: TextStyle(
                color: isDark ? Colors.grey[400] : Colors.grey[600],
                fontSize: 12,
              ),
            ),
            if (!isCurrent &&
                (account['needsReauth']?.toString() == 'true' ||
                    account['password']?.toString().isEmpty == true))
              Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 12,
                    color: StatusColors.orange,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Needs re-authentication',
                    style: TextStyle(
                      color: StatusColors.orange,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
          ],
        ),
        trailing: isCurrent
            ? null
            : PopupMenuButton<String>(
                position: PopupMenuPosition.under,
                icon: Icon(
                  Icons.more_vert,
                  color: isDark ? Colors.white : Colors.black,
                  size: 20,
                ),
                onSelected: (value) async {
                  if (value == 'remove') {
                    await _removeAccount(context, account, sessionService);
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem<String>(
                    value: 'remove',
                    child: Text(
                      'Remove',
                      style: TextStyle(
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                  ),
                ],
              ),
        onTap: isCurrent
            ? null
            : () async {
                await _switchAccount(context, account, sessionService);
              },
      ),
    );
  }

  Widget _buildAddAccountButton(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(16),
      width: double.infinity,
      height: 48,
      child: ElevatedButton.icon(
        onPressed: () {
          final sessionService = Provider.of<SessionService>(
            context,
            listen: false,
          );
          final current = sessionService.currentSession;

          context.pushNamed(
            AppRoutes.serverSetup,
            extra: {
              'url': current?.serverUrl ?? '',
              'database': current?.database ?? '',
              'isAddingAccount': true,
            },
          );
        },
        icon: const Icon(HugeIcons.strokeRoundedUserAdd01, size: 18),
        label: const Text(
          'Add Account',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: Theme.of(context).primaryColor,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    );
  }

  /// Switches to [account], or opens the login screen when it has to sign in
  /// again.
  ///
  /// A progress dialog is shown meanwhile. When the switch fails the user stays
  /// on the current account and is told why, or is sent to the two-factor or
  /// login page to complete the sign-in.
  Future<void> _switchAccount(
    BuildContext context,
    Map<String, dynamic> account,
    SessionService sessionService,
  ) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final needsReauth = account['needsReauth']?.toString() == 'true';
    final hasEmptyPassword = account['password']?.toString().isEmpty == true;

    if (needsReauth || hasEmptyPassword) {
      context.pushNamed(
        AppRoutes.login,
        extra: {
          'url': account['serverUrl'] ?? '',
          'database': account['database'] ?? '',
          'prefilledUsername': account['username'] ?? account['userName'],
        },
      );
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Theme.of(context).primaryColor),
              const SizedBox(height: 16),
              Text(
                'Switching Account...',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      // An ended session fails this switch only: the current account stays
      // signed in.
      await OdooSessionManager.withoutEndingSession(
        () => _performDirectAccountSwitch(context, account, sessionService),
      );
    } on SessionEndedException {
      if (context.mounted) {
        Navigator.pop(context);
        // The session was ended on the server, so the user has to sign in
        // again. The saved password must not be used silently.
        context.pushNamed(
          AppRoutes.login,
          extra: {
            'url': account['serverUrl'] ?? '',
            'database': account['database'] ?? '',
            'prefilledUsername': account['username'] ?? account['userName'],
          },
        );
        CustomSnackbar.showError(context, SessionEndedException.userMessage);
      }
    } on DatabaseExpiredException {
      if (context.mounted) {
        Navigator.pop(context);
        await DatabaseExpiry.showExpiredDialog(context);
      }
    } on InventoryModuleMissingException {
      if (context.mounted) {
        Navigator.pop(context);
        // 'OK' because the user stays signed in to the current account.
        await showModuleMissingDialog(context, actionLabel: 'OK');
      }
    } on InventoryAccessDeniedException catch (e) {
      if (context.mounted) {
        Navigator.pop(context);
        showAccessDeniedDialog(context, message: e.message);
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.pop(context);

        final errorMsg = e.toString().toLowerCase();
        if (errorMsg.contains('two-factor') ||
            errorMsg.contains('totp') ||
            errorMsg.contains('2fa') ||
            errorMsg.contains('token_expired') ||
            (errorMsg.contains('null') && errorMsg.contains('subtype'))) {
          final username =
              account['username']?.toString() ??
              account['userName']?.toString();

          final serverUrl = account['serverUrl']?.toString() ?? '';
          String protocol = 'https://';
          if (serverUrl.startsWith('http://')) {
            protocol = 'http://';
          }

          // The account map never holds the password, and the 2FA page needs it
          // before it can ask for a code.
          final password = await sessionService.retrievePassword(account) ?? '';
          if (!context.mounted) return;

          // TotpPage opens the app itself once the code is verified.
          await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (context) => TotpPage(
                serverUrl: serverUrl,
                database: account['database'],
                username: username ?? '',
                password: password,
                protocol: protocol,
                isAddingAccount: true,
              ),
            ),
          );
          return;
        }

        if (errorMsg.contains('authentication') ||
            errorMsg.contains('password') ||
            errorMsg.contains('credentials')) {
          context.pushNamed(
            AppRoutes.login,
            extra: {
              'url': account['serverUrl'] ?? '',
              'database': account['database'] ?? '',
              'prefilledUsername': account['username'] ?? account['userName'],
            },
          );
        } else {
          _showErrorDialog(
            context,
            'Switch Failed',
            _parseAccountSwitchError(e.toString()),
          );
        }
      }
    }
  }

  Widget _buildUserAvatar(
    Map<String, dynamic> account,
    bool isCurrent,
    bool isDark,
  ) {
    final serverUrl = account['serverUrl'] as String?;
    final userId = account['userId'];

    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: isDark ? Colors.grey[600]! : Colors.grey[300]!,
          width: 2,
        ),
      ),
      child: ClipOval(
        child: _buildAvatarImage(serverUrl, userId, isCurrent, isDark, account),
      ),
    );
  }

  /// The account's saved photo, else the one on its server, else its initials.
  Widget _buildAvatarImage(
    String? serverUrl,
    dynamic userId,
    bool isCurrent,
    bool isDark, [
    Map<String, dynamic>? account,
  ]) {
    final imageBase64 = account != null
        ? account['imageBase64'] as String?
        : null;

    if (imageBase64 != null &&
        imageBase64.isNotEmpty &&
        imageBase64 != 'false') {
      return OdooAvatar(
        imageBase64: imageBase64,
        size: 40.0,
        iconSize: 20.0,
        placeholderColor: isDark ? Colors.grey[700] : Colors.grey[100],
        iconColor: isDark ? Colors.grey[400] : Colors.grey[600],
      );
    }

    if (serverUrl == null || userId == null) {
      return _buildDefaultAvatar(isCurrent, isDark, account);
    }

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final avatarUrl =
        '$serverUrl/web/image?model=res.users&id=$userId&field=image_128&unique=$timestamp';

    return CachedNetworkImage(
      imageUrl: avatarUrl,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (context, url) {
        return Container(
          color: isDark ? Colors.grey[700] : Colors.grey[100],
          child: Icon(
            HugeIcons.strokeRoundedUser,
            size: 20,
            color: isDark ? Colors.grey[400] : Colors.grey[600],
          ),
        );
      },
      errorWidget: (context, url, error) {
        return _buildDefaultAvatar(isCurrent, isDark, account);
      },
    );
  }

  /// Signs in to [account] and opens the app with it.
  ///
  /// The new session is held in memory until its database, the Inventory module
  /// and the user's access have been checked. Any failure restores the previous
  /// account and rethrows.
  ///
  /// A saved session is reused. Only an account without one signs in with its
  /// stored password.
  Future<void> _performDirectAccountSwitch(
    BuildContext context,
    Map<String, dynamic> account,
    SessionService sessionService,
  ) async {
    final biometricContext = BiometricContextService();
    biometricContext.startAccountOperation('account_switch');

    final previousSession = sessionService.currentSession;

    OdooSessionManager.beginProvisionalSession();

    // The order decides which reason the user sees: an expired database, then a
    // missing Inventory module, then a portal user.
    Future<void> enforceAccessOrThrow() async {
      if (await DatabaseExpiry.isCurrentSessionExpired()) {
        await OdooSessionManager.discardProvisionalSession(previousSession);
        throw const DatabaseExpiredException();
      }
      final accessService = InventoryAccessService();
      final inventoryInstalled = await accessService
          .isInventoryModuleInstalled();
      if (!inventoryInstalled) {
        await OdooSessionManager.discardProvisionalSession(previousSession);
        throw const InventoryModuleMissingException();
      }
      final isPortal = await accessService.isPortalUser();
      if (isPortal) {
        await OdooSessionManager.discardProvisionalSession(previousSession);
        throw const InventoryAccessDeniedException(
          InventoryAccessService.portalUserMessage,
        );
      }
      await OdooSessionManager.commitProvisionalSession();
    }

    try {
      final username =
          account['username']?.toString() ?? account['userName']?.toString();

      // The account map never holds the password. Restoring a session with an
      // empty one would wipe the password in secure storage.
      final password = await sessionService.retrievePassword(account);

      final savedSessionId = account['sessionId']?.toString() ?? '';
      if (savedSessionId.isNotEmpty) {
        var success = false;
        try {
          success = await OdooSessionManager.loginAndSaveSession(
            serverUrl: account['serverUrl'],
            database: account['database'],
            userLogin: username ?? '',
            password: password ?? '',
            sessionId: savedSessionId,
          );
        } catch (e) {
          if (e is NoInternetException || e is ServerUnreachableException) {
            rethrow;
          }
          final errorMsg = e.toString().toLowerCase();
          if (errorMsg.contains('two-factor') ||
              errorMsg.contains('totp') ||
              errorMsg.contains('token_expired') ||
              (errorMsg.contains('null') && errorMsg.contains('subtype'))) {
            rethrow;
          }
        }
        // The session was ended on the server and must stay ended: the saved
        // password is not used to open another.
        if (!success) throw SessionEndedException();

        await enforceAccessOrThrow();
        if (context.mounted) {
          Navigator.pop(context);
          // AccountChangeListener resets the providers.
          context.goNamed(AppRoutes.app);
          biometricContext.endAccountOperation('account_switch');
        }
        return;
      }

      if (password == null || password.isEmpty) {
        throw Exception('No password found for account');
      }

      final success = await OdooSessionManager.loginAndSaveSession(
        serverUrl: account['serverUrl'],
        database: account['database'],
        userLogin: username ?? '',
        password: password,
      );

      if (success) {
        await enforceAccessOrThrow();
        if (context.mounted) {
          Navigator.pop(context);
          // AccountChangeListener resets the providers.
          context.goNamed(AppRoutes.app);
          biometricContext.endAccountOperation('account_switch');
        }
      } else {
        throw Exception('Authentication failed');
      }
    } catch (e) {
      // Does nothing when the session was already committed.
      await OdooSessionManager.discardProvisionalSession(previousSession);
      biometricContext.endAccountOperation('account_switch');
      rethrow;
    }
  }

  /// Turns the text of a failed switch into a message for the user.
  String _parseAccountSwitchError(String error) {
    final errorLower = error.toLowerCase();

    if (errorLower.contains('access denied') ||
        errorLower.contains('invalid login') ||
        errorLower.contains('authentication failed') ||
        errorLower.contains('wrong login/password') ||
        errorLower.contains('invalid username or password') ||
        errorLower.contains('login failed')) {
      return 'Authentication failed. This account may need re-authentication.';
    }

    if (errorLower.contains('database') && errorLower.contains('not found')) {
      return 'Database not found. Please check your server configuration.';
    }

    if (errorLower.contains('connection') ||
        errorLower.contains('network') ||
        errorLower.contains('timeout') ||
        errorLower.contains('unreachable')) {
      return 'Unable to connect to server. Please check your internet connection.';
    }

    if (errorLower.contains('500') ||
        errorLower.contains('internal server error')) {
      return 'Server error occurred. Please try again later.';
    }

    if (errorLower.contains('permission') || errorLower.contains('access')) {
      return 'Access denied. Please check your user permissions.';
    }

    return 'Failed to switch account. Please try again or re-add this account.';
  }

  void _showErrorDialog(BuildContext context, String title, String message) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: isDark ? AppTheme.darkSurface : Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: StatusColors.red.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.error_outline_rounded,
                size: 24,
                color: StatusColors.red,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 18,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  /// Removes a saved account from the device once the user confirms.
  Future<void> _removeAccount(
    BuildContext context,
    Map<String, dynamic> account,
    SessionService sessionService,
  ) async {
    final confirmed = await CommonDialog.confirm(
      context,
      title: 'Remove Account',
      message:
          'Are you sure you want to remove ${account['userName']} from your saved accounts?',
      confirmText: 'Remove',
      cancelText: 'Cancel',
    );

    if (confirmed == true) {
      final accountIndex = sessionService.storedAccounts.indexWhere(
        (stored) =>
            stored['userId'] == account['userId'] &&
            stored['serverUrl'] == account['serverUrl'] &&
            stored['database'] == account['database'],
      );

      if (accountIndex != -1) {
        await sessionService.removeStoredAccount(accountIndex);
        if (context.mounted) {
          CustomSnackbar.show(
            context: context,
            title: 'Success',
            message: 'Account ${account['userName']} removed',
            type: SnackbarType.success,
          );
        }
      }
    }
  }

  /// The user's initials, or a person icon when the name is unknown.
  Widget _buildDefaultAvatar(
    bool isCurrent,
    bool isDark, [
    Map<String, dynamic>? account,
  ]) {
    final userName = account?['userName'] as String?;
    if (userName != null && userName.isNotEmpty) {
      final initials = _getUserInitials(userName);
      return Container(
        color: isDark ? Colors.grey[700] : Colors.grey[100],
        child: Center(
          child: Text(
            initials,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.grey[300] : Colors.grey[700],
            ),
          ),
        ),
      );
    }

    return Container(
      color: isDark ? Colors.grey[700] : Colors.grey[100],
      child: Icon(
        HugeIcons.strokeRoundedUser,
        size: 20,
        color: isDark ? Colors.grey[400] : Colors.grey[600],
      ),
    );
  }

  String _getUserInitials(String userName) {
    final parts = userName.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    } else if (parts.isNotEmpty && parts[0].isNotEmpty) {
      return parts[0].substring(0, 1).toUpperCase();
    }
    return 'U';
  }
}
