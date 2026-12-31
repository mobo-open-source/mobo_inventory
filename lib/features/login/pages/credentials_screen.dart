import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';

import 'package:provider/provider.dart';
import '../providers/login_provider.dart';
import '../services/odoo_server_database.dart';
import 'login_layout.dart';
import '../../../core/models/appsession.dart';
import '../../../core/services/session_service.dart';
import '../../../core/services/odoo_session_manager.dart';
import '../../../core/services/inventory_access_service.dart';
import '../../../core/services/biometric_context_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import '../../../core/routing/app_routes.dart';
import '../../../core/services/haptics_service.dart';
import '../../../core/exceptions/odoo_error_mapper.dart';
import '../../../core/utils/module_missing_dialog.dart';
import '../../../shared/widgets/dialogs/access_denied_dialog.dart';
import 'totp_page.dart';

/// Screen for the email and password, for a sign-in or for adding an account.
class CredentialsScreen extends StatefulWidget {
  final String url;
  final String database;
  final bool isAddingAccount;
  final String? prefilledUsername;
  final LoginProvider? provider;

  /// Whether the server hides its database list and picks its own database.
  /// [database] is then empty and the name is learnt while signing in.
  final bool serverPicksDatabase;

  const CredentialsScreen({
    super.key,
    required this.url,
    required this.database,
    this.isAddingAccount = false,
    this.prefilledUsername,
    this.provider,
    this.serverPicksDatabase = false,
  });

  @override
  State<CredentialsScreen> createState() => _CredentialsScreenState();
}

/// Submits the credentials and reports why an account was refused.
class _CredentialsScreenState extends State<CredentialsScreen> {
  late LoginProvider _provider;

  bool _shouldValidate = false;

  bool emailHasError = false;
  bool passwordHasError = false;

  String? inlineError;

  final FocusNode _emailFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _provider = widget.provider ?? LoginProvider();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _provider.urlController.text = widget.url;
      _provider.serverPicksDatabase = widget.serverPicksDatabase;
      _provider.setDatabase(widget.database);

      if (widget.prefilledUsername != null &&
          widget.prefilledUsername!.isNotEmpty) {
        _provider.emailController.text = widget.prefilledUsername!;
      }

      if (mounted) {
        if (_provider.emailController.text.isEmpty) {
          FocusScope.of(context).requestFocus(_emailFocus);
        } else {
          FocusScope.of(context).requestFocus(_passwordFocus);
        }
      }
    });
  }

  /// Leaves the Add Account flow and returns to the screen it was opened from.
  ///
  /// Server setup and this screen are both popped, since a refused account
  /// cannot be completed from here. `canPop()` keeps a shallower stack from
  /// being popped past its root.
  void _returnToConfiguration() {
    if (!mounted) return;
    final router = GoRouter.of(context);
    for (var i = 0; i < 2 && router.canPop(); i++) {
      router.pop();
    }
  }

  /// Validates the form, then adds the account or signs in, and shows the
  /// outcome.
  Future<void> _handleSubmit(LoginProvider provider) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _shouldValidate = true;
    });
    final formValid = provider.formKey.currentState?.validate() ?? false;
    setState(() {
      emailHasError = provider.emailController.text.isEmpty;
      final pwd = provider.passwordController.text;
      passwordHasError = pwd.isEmpty || pwd.isEmpty;
      inlineError = null;
    });

    if (!formValid) {
      await HapticsService.warning();
      return;
    }

    if (widget.isAddingAccount) {
      bool success = false;
      try {
        success = await _addNewAccount(provider);
      } catch (e) {
        final msg = e.toString().toLowerCase();
        if (msg.contains('two-factor') ||
            msg.contains('two factor') ||
            msg.contains('2fa') ||
            msg.contains('totp') ||
            msg.contains('token_expired') ||
            (msg.contains('null') && msg.contains('subtype'))) {
          if (!mounted) return;
          final result = await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (context) => TotpPage(
                serverUrl: provider.getFullUrl(),
                database: widget.database,
                username: provider.emailController.text.trim(),
                password: provider.passwordController.text,
                protocol: provider.selectedProtocol,
                isAddingAccount: true,
              ),
            ),
          );
          if (result == true) {
            success = true;
          }
        }
      }

      if (!mounted) return;
      if (success) {
        HapticsService.success();

        setState(() {
          inlineError = null;
        });
        if (mounted) {
          context.goNamed(AppRoutes.app);
        }
      } else if (provider.databaseExpired) {
        setState(() {
          inlineError = null;
          provider.errorMessage = null;
        });
        DatabaseExpiry.showExpiredDialog(
          context,
          onClose: _returnToConfiguration,
        );
      } else if (provider.moduleMissing) {
        setState(() {
          inlineError = null;
          provider.errorMessage = null;
        });
        showModuleMissingDialog(
          context,
          actionLabel: 'OK',
          onClose: _returnToConfiguration,
        );
      } else if (provider.accessDenied) {
        final message =
            provider.errorMessage ?? InventoryAccessService.portalUserMessage;
        setState(() {
          inlineError = null;
          provider.errorMessage = null;
        });
        showAccessDeniedDialog(
          context,
          message: message,
          onClose: _returnToConfiguration,
        );
      } else {
        HapticsService.error();
        if (!mounted) return;
        setState(() {
          inlineError = provider.errorMessage ?? 'Failed to add account';
        });
      }
    } else {
      final biometricContext = BiometricContextService();
      biometricContext.startAccountOperation('login');

      bool ok = false;
      try {
        ok = await provider.login(context);
      } catch (e) {
        final msg = e.toString().toLowerCase();
        if (msg.contains('two-factor') ||
            msg.contains('two factor') ||
            msg.contains('2fa') ||
            msg.contains('totp') ||
            msg.contains('token_expired') ||
            (msg.contains('null') && msg.contains('subtype'))) {
          if (!mounted) return;
          final result = await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (context) => TotpPage(
                serverUrl: provider.getFullUrl(),
                database: widget.database,
                username: provider.emailController.text.trim(),
                password: provider.passwordController.text,
                protocol: provider.selectedProtocol,
              ),
            ),
          );
          if (result == true) {
            ok = true;
          }
        }
      } finally {
        // The lock stays away for a few more seconds, while the app opens.
        biometricContext.endAccountOperation('login');
      }

      if (!mounted) return;
      if (ok) {
        HapticsService.success();
        setState(() {
          inlineError = null;
        });

        await Future.delayed(const Duration(milliseconds: 100));
        if (!mounted) return;

        TextInput.finishAutofillContext(shouldSave: true);
        context.goNamed(AppRoutes.app);
      } else if (provider.databaseExpired) {
        setState(() => inlineError = null);
        DatabaseExpiry.showExpiredDialog(context);
      } else if (provider.moduleMissing) {
        setState(() => inlineError = null);
        showModuleMissingDialog(context);
      } else if (provider.accessDenied) {
        final message =
            provider.errorMessage ?? InventoryAccessService.portalUserMessage;
        setState(() => inlineError = null);
        showAccessDeniedDialog(context, message: message);
      }
    }
  }

  @override
  void dispose() {
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _provider.dispose();
    super.dispose();
  }

  /// Signs in the typed account next to the current one and makes it active.
  ///
  /// Returns false with [LoginProvider.errorMessage] or a refusal flag set.
  /// Two-factor errors are rethrown, so the caller can open [TotpPage]. The
  /// current account is restored whenever the new one is not completed.
  Future<bool> _addNewAccount(LoginProvider provider) async {
    // Keeps the app lock away until the account is added or refused.
    final biometricContext = BiometricContextService()
      ..startAccountOperation('add_account');
    try {
      provider.setLoading(true);
      provider.moduleMissing = false;
      provider.accessDenied = false;
      provider.databaseExpired = false;

      final sessionService = SessionService.instance;
      final current = sessionService.currentSession;
      String serverUrl = widget.url.isNotEmpty
          ? widget.url
          : (current?.serverUrl ?? '');
      // Learnt while signing in when the server picks its own database.
      String database = widget.serverPicksDatabase
          ? ''
          : widget.database.isNotEmpty
          ? widget.database
          : (current?.database ?? '');

      serverUrl = _ensureScheme(serverUrl);

      if (serverUrl.isEmpty ||
          (database.isEmpty && !widget.serverPicksDatabase)) {
        provider.errorMessage =
            'Server URL or Database is missing. Please go back and try again.';
        provider.setLoading(false);
        return false;
      }

      // A server that hides its database list names the database it picks only
      // to a signed-in user, so the login form's session is the sign-in.
      String? formSessionId;
      if (widget.serverPicksDatabase) {
        final signedIn = await provider.signInOnServerDatabase(
          serverUrl: serverUrl,
          login: provider.emailController.text.trim(),
          password: provider.passwordController.text,
        );
        database = signedIn.database;
        formSessionId = signedIn.sessionId;
      }

      // Nothing is written to the device until every check below passes. The
      // checks run through the session manager, which would otherwise save the
      // account.
      OdooSessionManager.beginProvisionalSession();

      final AppSessionData? newSession;
      try {
        if (formSessionId == null) {
          newSession = await OdooSessionManager.authenticate(
            serverUrl: serverUrl,
            database: database,
            username: provider.emailController.text.trim(),
            password: provider.passwordController.text,
          );
        } else {
          final adopted = await OdooSessionManager.loginAndSaveSession(
            serverUrl: serverUrl,
            database: database,
            userLogin: provider.emailController.text.trim(),
            password: provider.passwordController.text,
            sessionId: formSessionId,
          );
          newSession = adopted
              ? await OdooSessionManager.getCurrentSession()
              : null;
        }
      } catch (_) {
        await OdooSessionManager.discardProvisionalSession(current);
        rethrow;
      }

      if (newSession == null) {
        await OdooSessionManager.discardProvisionalSession(current);
        provider.errorMessage =
            'Authentication failed. Please check your credentials.';
        provider.setLoading(false);
        return false;
      }

      // Checked first: nothing on an expired database is usable.
      if (await DatabaseExpiry.isCurrentSessionExpired()) {
        await OdooSessionManager.discardProvisionalSession(current);
        provider.databaseExpired = true;
        provider.setLoading(false);
        return false;
      }

      // Module before portal: a missing module must not be blamed on the user's
      // access rights.
      final accessService = InventoryAccessService();
      final inventoryInstalled = await accessService
          .isInventoryModuleInstalled();
      if (!inventoryInstalled) {
        await OdooSessionManager.discardProvisionalSession(current);
        provider.moduleMissing = true;
        provider.setLoading(false);
        return false;
      }

      final isPortal = await accessService.isPortalUser();
      if (isPortal) {
        await OdooSessionManager.discardProvisionalSession(current);
        provider.accessDenied = true;
        provider.errorMessage = InventoryAccessService.portalUserMessage;
        provider.setLoading(false);
        return false;
      }

      // Going back while the checks ran cancels the sign-in.
      if (!mounted) {
        await OdooSessionManager.discardProvisionalSession(current);
        return false;
      }

      await OdooSessionManager.commitProvisionalSession();

      // Pin the account's own company: `authenticate` leaves the company fields
      // empty, and requests would then use the previous account's companies.
      await OdooSessionManager.getClientEnsured();
      await OdooSessionManager.getAllowedCompaniesList();

      // Read again: the server may have replaced the session id meanwhile.
      final active = await OdooSessionManager.getCurrentSession() ?? newSession;
      final fixedSession = active.copyWith(
        selectedCompanyId: active.companyId,
        allowedCompanyIds: active.allowedCompanyIds,
      );
      await OdooSessionManager.updateSession(fixedSession);
      sessionService.updateSession(fixedSession);

      await sessionService.storeAccount(
        fixedSession,
        provider.passwordController.text,
        markAsCurrent: true,
      );

      // AccountChangeListener clears the previous account's data as soon as
      // this one becomes current.

      try {
        final prefs = await SharedPreferences.getInstance();

        List<String> urls = prefs.getStringList('previous_server_urls') ?? [];
        if (!urls.contains(serverUrl)) {
          urls.insert(0, serverUrl);
          if (urls.length > 10) {
            urls = urls.take(10).toList();
          }
          await prefs.setStringList('previous_server_urls', urls);
        }

        await prefs.setString('server_db_$serverUrl', database);
      } catch (_) {}

      await sessionService.switchToAccount(fixedSession);

      if (mounted) {
        context.goNamed(AppRoutes.app);
      }

      provider.setLoading(false);
      return true;
    } catch (e) {
      // Covers every way out that is not a completed add, the two-factor
      // hand-off included. A no-op once the account is committed.
      await OdooSessionManager.discardProvisionalSession(
        SessionService.instance.currentSession,
      );
      provider.setLoading(false);
      // Refused while learning the database, before anything was changed.
      if (e is ServerDatabaseSignInException) {
        provider.errorMessage = e.message;
        return false;
      }
      final msg = e.toString().toLowerCase();
      if (msg.contains('two-factor') ||
          msg.contains('two factor') ||
          msg.contains('2fa') ||
          msg.contains('totp') ||
          msg.contains('token_expired') ||
          (msg.contains('null') && msg.contains('subtype'))) {
        rethrow;
      }
      provider.errorMessage =
          'Failed to add account: ${OdooErrorMapper.toUserMessage(e)}';
      return false;
    } finally {
      biometricContext.endAccountOperation('add_account');
    }
  }

  /// Returns [url] with `https://` in front when it has no scheme.
  String _ensureScheme(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    final hasScheme =
        trimmed.startsWith('http://') || trimmed.startsWith('https://');
    return hasScheme ? trimmed : 'https://$trimmed';
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _provider,
      child: Consumer<LoginProvider>(
        builder: (context, provider, child) {
          if (provider.errorMessage != inlineError) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() {
                inlineError = provider.errorMessage;
              });
            });
          }

          return LoginLayout(
            title: widget.isAddingAccount ? 'Add Account' : 'Sign In',
            subtitle: widget.isAddingAccount
                ? 'Enter your credentials'
                : 'Enter your credentials to continue',
            backButton: Positioned(
              top: 24,
              left: 0,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => Navigator.of(context).pop(),
                  borderRadius: BorderRadius.circular(32),
                  child: Container(
                    height: 64,
                    width: 64,
                    alignment: Alignment.center,
                    child: const HugeIcon(
                      icon: HugeIcons.strokeRoundedArrowLeft01,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ),
              ),
            ),
            child: Form(
              key: provider.formKey,
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LoginTextField(
                      autofillHints: const [
                        AutofillHints.username,
                        AutofillHints.email,
                      ],
                      controller: provider.emailController,
                      hint: widget.isAddingAccount
                          ? 'Email / Username'
                          : 'Email',
                      prefixIcon: HugeIcons.strokeRoundedMail01,
                      keyboardType: TextInputType.emailAddress,
                      enabled: !provider.disableFields,
                      focusNode: _emailFocus,
                      textInputAction: TextInputAction.next,
                      hasError: emailHasError,
                      autovalidateMode: _shouldValidate
                          ? AutovalidateMode.onUserInteraction
                          : AutovalidateMode.disabled,
                      validator: (value) {
                        if (provider.isLoadingDatabases || !_shouldValidate) {
                          return null;
                        }
                        if (value == null || value.isEmpty) {
                          return 'Email is required';
                        }
                        return null;
                      },
                      onChanged: (val) {
                        setState(() {
                          emailHasError = val.isEmpty;
                          if (inlineError != null) {
                            inlineError = null;
                          }
                        });
                      },
                      onFieldSubmitted: (_) {
                        FocusScope.of(context).requestFocus(_passwordFocus);
                      },
                    ),
                    const SizedBox(height: 16),

                    LoginTextField(
                      autofillHints: const [AutofillHints.password],
                      controller: provider.passwordController,
                      hint: 'Password',
                      prefixIcon: HugeIcons.strokeRoundedLockPassword,
                      obscureText: provider.obscurePassword,
                      enabled: !provider.disableFields,
                      focusNode: _passwordFocus,
                      textInputAction: TextInputAction.done,
                      hasError: passwordHasError,
                      autovalidateMode: _shouldValidate
                          ? AutovalidateMode.onUserInteraction
                          : AutovalidateMode.disabled,
                      validator: (value) {
                        if (provider.isLoadingDatabases || !_shouldValidate) {
                          return null;
                        }
                        if (value == null || value.isEmpty) {
                          return 'Password is required';
                        }
                        if (value.isEmpty) {
                          return 'Password must be at least 1 characters';
                        }
                        return null;
                      },
                      suffixIcon: IconButton(
                        icon: Transform.scale(
                          scale: 20 / 24.0,
                          child: HugeIcon(
                            icon: provider.obscurePassword
                                ? HugeIcons.strokeRoundedViewOff
                                : HugeIcons.strokeRoundedView,
                            color: Colors.black54,
                          ),
                        ),
                        onPressed: provider.togglePasswordVisibility,
                      ),
                      onChanged: (val) {
                        setState(() {
                          passwordHasError = val.isEmpty || val.isEmpty;
                          if (inlineError != null) {
                            inlineError = null;
                          }
                        });
                      },
                      onFieldSubmitted: (_) async {
                        if (!(provider.isLoading ||
                            provider.isLoadingDatabases)) {
                          await _handleSubmit(provider);
                        }
                      },
                    ),
                    const SizedBox(height: 8),

                    if (!widget.isAddingAccount)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: provider.isLoading
                              ? null
                              : () {
                                  context.pushNamed(
                                    AppRoutes.resetPassword,
                                    extra: {
                                      'url': provider.getFullUrl(),
                                      'database': provider.database,
                                    },
                                  );
                                },
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            'Forgot Password?',
                            style: GoogleFonts.manrope(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: provider.isLoading
                                  ? Colors.white54
                                  : Colors.white70,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),

                    LoginErrorDisplay(error: inlineError),

                    LoginButton(
                      text: widget.isAddingAccount ? 'Add Account' : 'Sign In',
                      isLoading: provider.isLoading,
                      loadingWidget: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            widget.isAddingAccount
                                ? 'Adding Account'
                                : 'Signing In',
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
                      ),
                      onPressed:
                          provider.isLoading || provider.isLoadingDatabases
                          ? null
                          : () async {
                              await _handleSubmit(provider);
                            },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
