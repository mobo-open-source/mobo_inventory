import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/routing/app_routes.dart';
import '../../../core/services/inventory_access_service.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../../../core/services/session_service.dart';
import '../../../core/utils/module_missing_dialog.dart';
import '../../../shared/widgets/dialogs/access_denied_dialog.dart';
import '../services/totp_http_login_service.dart';
import '../utils/server_url_failure.dart';
import '../widgets/totp_webview_fallback.dart';
import 'login_layout.dart' show DatabaseExpiry;

/// Two-factor authentication (TOTP) page: collects the six-digit code and
/// completes the Odoo login with it.
///
/// [OdooTotpHttpClient] drives the login. The requests that need only the
/// password are sent as soon as this page opens, so one round trip is left once
/// the code is typed. [TotpWebViewFallback] takes over for servers whose login
/// pages that client does not recognise.
class TotpPage extends StatefulWidget {
  final String serverUrl;
  final String database;
  final String username;
  final String password;
  final String protocol;

  /// Whether this verification adds a second account, or switches to a stored
  /// one, rather than being a fresh sign-in.
  ///
  /// A refused account then returns the user to the one that was already signed
  /// in.
  final bool isAddingAccount;

  const TotpPage({
    super.key,
    required this.serverUrl,
    required this.database,
    required this.username,
    required this.password,
    required this.protocol,
    this.isAddingAccount = false,
  });

  @override
  State<TotpPage> createState() => _TotpPageState();
}

/// Runs the two-factor login and holds its progress.
class _TotpPageState extends State<TotpPage> {
  final _totpController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isButtonEnabled = false;

  /// Drives the login over plain HTTP. Null once the flow has handed off to
  /// [_webViewFallback].
  OdooTotpHttpClient? _httpClient;

  /// Only created for servers the HTTP client could not drive.
  TotpWebViewFallbackController? _webViewFallback;

  /// Completes when a code can be submitted. [_submitTotp] awaits it, so a user
  /// who types faster than the handshake just waits a little longer.
  late Future<void> _preparation;

  /// Blocking overlay, fallback only — the HTTP handshake never shows one.
  bool _loading = false;

  /// True while a code is in flight, or while the session it produced is
  /// being verified and saved.
  bool _verifying = false;

  /// Set when the flow cannot continue as it stands (refused password,
  /// unreachable server). The next Authenticate tap starts it over.
  bool _blocked = false;

  /// A session the server issued without asking for a code, because two-factor
  /// is no longer enabled for this account.
  ///
  /// Kept so that a code submitted at the same moment finishes with this
  /// session instead of being sent to a server that no longer expects one.
  String? _sessionWithoutCode;

  String? _error;

  @override
  void initState() {
    super.initState();
    _preparation = _prepare();
  }

  @override
  void dispose() {
    _httpClient?.close();
    _totpController.dispose();
    super.dispose();
  }

  /// Sends the password half of the login, so only the code is left to submit.
  ///
  /// Never throws: every outcome is reported through the UI state.
  Future<void> _prepare() async {
    if (_webViewFallback != null) {
      // The HTTP client cannot drive this server, so replay the WebView.
      await _startWebViewFallback();
      return;
    }

    _httpClient?.close();
    final client = OdooTotpHttpClient(
      serverUrl: widget.serverUrl,
      database: widget.database,
    );
    _httpClient = client;

    TotpHandshake handshake;
    try {
      handshake = await client.begin(
        login: widget.username,
        password: widget.password,
      );
    } on TotpHandshakeUnsupported {
      await _startWebViewFallback();
      return;
    } on SocketException {
      await _startWebViewFallback();
      return;
    } on TlsException catch (e) {
      _fail(serverUrlErrorMessage(e, scheme: widget.serverUrl));
      return;
    } on TimeoutException {
      _fail('The server took too long to respond. Please try again.');
      return;
    } catch (_) {
      await _startWebViewFallback();
      return;
    }

    if (!mounted) return;

    switch (handshake.outcome) {
      case TotpHandshakeOutcome.codeRequired:
        break;

      case TotpHandshakeOutcome.authenticated:
        // Two-factor is no longer on for this account. [_signInWithoutCode]
        // still verifies the session before it is kept.
        await _signInWithoutCode(handshake.sessionId!);

      case TotpHandshakeOutcome.credentialsRejected:
        _fail(
          handshake.message ??
              'Sign-in was refused. Please check your credentials and try '
                  'again.',
        );
    }
  }

  /// Signs in with a session the server issued without asking for a code, which
  /// only happens when two-factor is no longer enabled for this account.
  Future<void> _signInWithoutCode(String sessionId) async {
    _sessionWithoutCode = sessionId;
    // A submission already in flight picks this session up itself.
    if (_verifying || !mounted) return;
    setState(() => _verifying = true);
    try {
      await _completeLogin(sessionId);
    } catch (_) {
      _showError('Authentication failed. Please try again.');
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  /// Mounts the WebView fallback and waits for it to reach the TOTP form.
  Future<void> _startWebViewFallback() async {
    if (!mounted) return;

    final fallback = TotpWebViewFallbackController();
    _httpClient?.close();
    setState(() {
      _httpClient = null;
      _webViewFallback = fallback;
      // Only this path shows the overlay: it loads two full pages before a code
      // can be sent.
      _loading = true;
    });

    try {
      await fallback.ready.timeout(const Duration(seconds: 60));
    } catch (_) {
      _fail(
        'Could not complete the sign-in page on this server. Please check your '
        'details and connection, and try again.',
      );
      return;
    }

    if (!mounted) return;
    setState(() => _loading = false);
  }

  /// Sends the typed code and finishes the login.
  ///
  /// Starts the handshake over first when it failed, and once more when the
  /// server says it has expired.
  Future<void> _submitTotp() async {
    if (_verifying) return;

    final totp = _totpController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(totp)) {
      setState(() => _error = 'Please enter a valid 6-digit code');
      return;
    }

    setState(() {
      _verifying = true;
      _error = null;
    });

    try {
      if (_blocked) {
        // The last attempt failed outright, so start the whole flow over.
        setState(() => _blocked = false);
        _preparation = _prepare();
      }

      // Normally already done: it ran while the code was being read.
      await _preparation;
      if (!await _readyToSendCode()) return;

      var submission = await _sendCode(totp);

      if (submission.outcome == TotpSubmitOutcome.handshakeExpired) {
        // The partial session aged out while this screen was open. Replay the
        // password step and resend the code, which is still valid.
        _preparation = _prepare();
        await _preparation;
        if (!await _readyToSendCode()) return;
        submission = await _sendCode(totp);
      }

      if (!mounted) return;

      switch (submission.outcome) {
        case TotpSubmitOutcome.authenticated:
          await _completeLogin(submission.sessionId!);

        case TotpSubmitOutcome.codeRejected:
          _showError(submission.message!);

        case TotpSubmitOutcome.handshakeExpired:
          _showError(
            'Your sign-in attempt expired. Please enter a fresh code.',
          );
      }
    } on TimeoutException {
      _showError('The server took too long to respond. Please try again.');
    } on SocketException {
      _showError(
        'Could not reach the server. Please check your connection and try '
        'again.',
      );
    } catch (_) {
      _showError('Authentication failed. Please try again.');
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  /// Whether the code can still be sent once the handshake has settled.
  ///
  /// A handshake that came back already signed in finishes the login here
  /// instead: that server no longer expects a code.
  Future<bool> _readyToSendCode() async {
    if (!mounted || _blocked) return false;

    final sessionWithoutCode = _sessionWithoutCode;
    if (sessionWithoutCode != null) {
      await _completeLogin(sessionWithoutCode);
      return false;
    }
    return true;
  }

  /// Submits [code] through whichever transport drives this login, switching to
  /// the WebView when the HTTP client cannot handle this server's form.
  Future<TotpSubmission> _sendCode(String code) async {
    final client = _httpClient;
    if (client != null) {
      try {
        return await client.submitCode(code);
      } on TotpHandshakeUnsupported {
        await _startWebViewFallback();
        if (!mounted || _blocked) {
          return const TotpSubmission.handshakeExpired();
        }
      }
    }

    final fallback = _webViewFallback;
    if (fallback == null) {
      throw StateError('no transport is driving this login');
    }
    await fallback.ready;
    return fallback.submit(code);
  }

  /// Verifies the session the server issued, keeps it, and lands the user in
  /// the app.
  Future<void> _completeLogin(String sessionId) async {
    // Only Odoo can tell whether this session is signed in, and as whom. A
    // cookie or a redirect looks the same when the code was skipped.
    final sessionInfo = await OdooTotpHttpClient.fetchSessionInfo(
      serverUrl: widget.serverUrl,
      sessionId: sessionId,
    );

    final uid = sessionInfo?['uid'];
    final sessionLogin = (sessionInfo?['username'] ?? sessionInfo?['login'])
        ?.toString();
    final isVerified =
        uid is int &&
        uid > 0 &&
        (sessionLogin == null ||
            sessionLogin.toLowerCase() == widget.username.trim().toLowerCase());

    if (!isVerified) {
      if (!mounted) return;
      if (_sessionWithoutCode == sessionId) {
        // No code was asked for, so there is nothing for the user to retype.
        _sessionWithoutCode = null;
        _fail('Sign-in could not be completed. Please try again.');
      } else {
        _showError('Invalid code or login failed. Please try again.');
      }
      return;
    }

    final saved = await _saveSessionData(
      sessionId: sessionId,
      sessionInfo: sessionInfo!,
    );
    if (!mounted || !saved) return;

    // AccountChangeListener clears the previous account's data as soon as this
    // session is committed.

    // `go`, not `pop`: it replaces the whole login stack, including this page.
    context.goNamed(AppRoutes.app);
  }

  /// Saves the session of the TOTP login once it passes the expiry, module and
  /// access checks every sign-in path enforces.
  ///
  /// Returns true only when the session is kept. On false the caller must not
  /// navigate: a dialog or an error already tells the user why.
  Future<bool> _saveSessionData({
    required String sessionId,
    required Map<String, dynamic> sessionInfo,
  }) async {
    // Checked before the session is kept at all. [sessionInfo] is the server's
    // own answer, so no extra request is needed.
    if (DatabaseExpiry.isExpiredSessionInfo(sessionInfo)) {
      if (!mounted) return false;
      setState(() => _error = null);
      DatabaseExpiry.showExpiredDialog(
        context,
        actionLabel: widget.isAddingAccount ? 'OK' : 'Back to Login',
        onClose: _leaveRejectedFlow,
      );
      return false;
    }

    // Restored when a check below rejects this account.
    final previousSession = await OdooSessionManager.getCurrentSession();

    // Empty when the server picks its own database; the session names it.
    final database = widget.database.isNotEmpty
        ? widget.database
        : '${sessionInfo['db'] ?? ''}';
    if (database.isEmpty) {
      _fail('Sign-in could not be completed. Please try again.');
      return false;
    }

    // Held in memory only until the checks below pass, so a refused account
    // leaves nothing on the device.
    OdooSessionManager.beginProvisionalSession();

    final bool success;
    try {
      success = await OdooSessionManager.loginAndSaveSession(
        serverUrl: widget.serverUrl,
        database: database,
        userLogin: widget.username.trim(),
        password: widget.password,
        sessionId: sessionId,
        serverVersion: sessionInfo['server_version']?.toString(),
      );
    } catch (_) {
      await OdooSessionManager.discardProvisionalSession(previousSession);
      rethrow;
    }

    if (!success) {
      await OdooSessionManager.discardProvisionalSession(previousSession);
      if (mounted) {
        setState(() {
          _error = 'Invalid code or login failed. Please try again.';
        });
      }
      return false;
    }

    // Module before portal: a missing module must not be blamed on the user's
    // access rights.
    final accessService = InventoryAccessService();

    final inventoryInstalled = await accessService.isInventoryModuleInstalled();
    if (!inventoryInstalled) {
      await OdooSessionManager.discardProvisionalSession(previousSession);
      if (!mounted) return false;
      showModuleMissingDialog(
        context,
        actionLabel: widget.isAddingAccount ? 'OK' : 'Back to Login',
        onClose: _leaveRejectedFlow,
      );
      return false;
    }

    final isPortal = await accessService.isPortalUser();
    if (isPortal) {
      await OdooSessionManager.discardProvisionalSession(previousSession);
      if (!mounted) return false;
      setState(() => _error = null);
      showAccessDeniedDialog(
        context,
        message: InventoryAccessService.portalUserMessage,
        onClose: _leaveRejectedFlow,
      );
      return false;
    }

    // Going back while the checks ran cancels the sign-in.
    if (!mounted) {
      await OdooSessionManager.discardProvisionalSession(previousSession);
      return false;
    }

    // Register the account only now: an earlier entry would stay in the account
    // switcher after a failed check.
    await OdooSessionManager.commitProvisionalSession();

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('logoutAction');
    await prefs.setString('username', widget.username);
    await prefs.setString('url', widget.serverUrl);
    await prefs.setString('database', database);
    await prefs.setBool('logoutAction', false);
    await prefs.setBool('isLoggedIn', true);
    await prefs.setInt('loginTimestamp', DateTime.now().millisecondsSinceEpoch);

    try {
      final currentSession = await OdooSessionManager.getCurrentSession();
      if (currentSession != null) {
        await SessionService.instance.storeAccount(
          currentSession,
          widget.password,
          markAsCurrent: true,
        );
        if (widget.isAddingAccount) {
          await SessionService.instance.switchToAccount(currentSession);
        }
      }
    } catch (_) {}

    return true;
  }

  /// Leaves the page after a rejected account's dialog is closed.
  ///
  /// An add-account or switch flow returns to the account that was already
  /// signed in, which [_saveSessionData] restored. A fresh sign-in has none, so
  /// it goes back to the login flow.
  void _leaveRejectedFlow() {
    if (!mounted) return;
    context.goNamed(
      widget.isAddingAccount ? AppRoutes.app : AppRoutes.serverSetup,
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _error = message);
  }

  /// Reports a failure that typing the code again cannot fix.
  ///
  /// Lifts any overlay so the screen shows [message]; the next Authenticate tap
  /// starts the whole flow over.
  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _blocked = true;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          Positioned.fill(
            child: Center(
              child: Container(
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[900] : Colors.grey[50],
                  image: DecorationImage(
                    image: const AssetImage('assets/images/loginbg.png'),
                    fit: BoxFit.cover,
                    colorFilter: ColorFilter.mode(
                      isDark
                          ? Colors.black.withValues(alpha: 1)
                          : Colors.white.withValues(alpha: 1),
                      BlendMode.dstATop,
                    ),
                  ),
                ),
              ),
            ),
          ),

          if (_webViewFallback != null)
            TotpWebViewFallback(
              // A new controller builds a new WebView, rather than leaving the
              // old State attached to the old controller.
              key: ObjectKey(_webViewFallback),
              controller: _webViewFallback!,
              serverUrl: widget.serverUrl,
              database: widget.database,
              username: widget.username,
              password: widget.password,
              onAuthenticated: _signInWithoutCode,
            ),

          // The Scaffold does not resize for the keyboard, so the background
          // stays put; the form is lifted above the keyboard here instead.
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 24,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (constraints.maxHeight - 48).clamp(
                            0.0,
                            double.infinity,
                          ),
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 400),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildHeader(),
                                const SizedBox(height: 20),
                                _buildForm(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),

          Positioned(
            top: 0,
            left: 0,
            child: SafeArea(
              bottom: false,
              child: IgnorePointer(
                ignoring: _loading,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => Navigator.of(context).pop(),
                    borderRadius: BorderRadius.circular(32),
                    child: Container(
                      height: 64,
                      width: 64,
                      alignment: Alignment.center,
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedArrowLeft01,
                        color: _loading ? Colors.white54 : Colors.white,
                        size: 24.0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          if (_loading)
            Container(
              color: isDark ? Colors.black54 : Colors.white70,
              child: Center(
                child: LoadingAnimationWidget.fourRotatingDots(
                  color: Theme.of(context).colorScheme.primary,
                  size: 60,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    // Tighter for a phone in landscape, so the code field and button fit.
    final compact = MediaQuery.sizeOf(context).height < 500;

    return Column(
      children: [
        HugeIcon(
          icon: HugeIcons.strokeRoundedTwoFactorAccess,
          color: Colors.white,
          size: compact ? 32 : 48,
        ),
        SizedBox(height: compact ? 12 : 24),
        Text(
          'Two-factor Authentication',
          style: GoogleFonts.montserrat(
            fontWeight: FontWeight.w600,
            color: Colors.white,
            fontSize: compact ? 20 : 25,
          ),
          textAlign: TextAlign.center,
        ),
        SizedBox(height: compact ? 8 : 16),
        Text(
          'To login, enter below the six-digit authentication code provided by your Authenticator app.',
          style: GoogleFonts.manrope(
            fontSize: 14,
            color: Colors.white70,
            height: 1.4,
          ),
          textAlign: TextAlign.center,
        ),
        if (widget.serverUrl.isNotEmpty) ...[
          SizedBox(height: compact ? 8 : 16),
          Text(
            'Server: ${widget.serverUrl}',
            style: GoogleFonts.manrope(
              fontSize: 12,
              color: Colors.white60,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }

  Widget _buildForm() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _totpController,
            keyboardType: TextInputType.number,
            enabled: !_loading && !_verifying,
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'TOTP is required';
              }
              return null;
            },
            onChanged: (value) {
              setState(() {
                _isButtonEnabled = value.trim().isNotEmpty;
                _formKey.currentState?.validate();
                if (_error != null) _error = null;
              });
            },
            cursorColor: Colors.black,
            style: GoogleFonts.manrope(
              fontSize: 14,
              fontWeight: FontWeight.w400,
              color: Colors.black,
            ),
            decoration: InputDecoration(
              hintText: 'Enter TOTP Code',
              hintStyle: GoogleFonts.manrope(
                fontSize: 14,
                fontWeight: FontWeight.w400,
                color: Colors.black.withValues(alpha: 0.4),
              ),
              prefixIcon: SizedBox(
                width: 48,
                height: 48,
                child: Center(
                  child: Transform.scale(
                    scale: 20 / 24.0,
                    child: const HugeIcon(
                      icon: HugeIcons.strokeRoundedSmsCode,
                      color: Colors.black54,
                      size: 24,
                    ),
                  ),
                ),
              ),
              prefixIconColor: WidgetStateColor.resolveWith(
                (states) => states.contains(WidgetState.disabled)
                    ? Colors.black26
                    : Colors.black54,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 16,
              ),
              errorStyle: const TextStyle(color: Colors.white),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.red[900]!, width: 1.0),
              ),
              focusedErrorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Colors.white, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 10),

          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            height: _error != null ? 48 : 0,
            child: _error != null
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 8.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const HugeIcon(
                          icon: HugeIcons.strokeRoundedAlertCircle,
                          color: Colors.white,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: GoogleFonts.manrope(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : null,
          ),

          const SizedBox(height: 20),

          SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: (_verifying || !_isButtonEnabled) ? null : _submitTotp,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                disabledForegroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _verifying
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Authenticating',
                          style: GoogleFonts.manrope(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 12),
                        LoadingAnimationWidget.staggeredDotsWave(
                          color: Colors.white,
                          size: 28,
                        ),
                      ],
                    )
                  : Text(
                      'Authenticate',
                      style: GoogleFonts.manrope(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
