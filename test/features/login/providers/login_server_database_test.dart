// `http` comes with odoo_rpc; lib/ imports it the same way.
// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobo_inv_app/core/models/appsession.dart';
import 'package:mobo_inv_app/core/services/connectivity_service.dart';
import 'package:mobo_inv_app/core/services/odoo_session_manager.dart';
import 'package:mobo_inv_app/core/services/session_service.dart';
import 'package:mobo_inv_app/features/login/providers/login_provider.dart';
import 'package:mobo_inv_app/features/login/services/odoo_server_database.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Always online: these tests are about what the Odoo server answers.
class _Online extends Fake implements ConnectivityService {
  @override
  Future<void> ensureInternetOrThrow() async {}

  @override
  Future<void> ensureServerReachable(String serverUrl) async {}

  @override
  void setCurrentServerUrl(String? serverUrl) {}

  @override
  Stream<bool> get onServerChanged => const Stream.empty();
}

class _FormKey extends Mock implements GlobalKey<FormState> {}

class _FormState extends Mock implements FormState {
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      super.toString();
}

class _Context extends Mock implements BuildContext {}

/// A server with `list_db = False` that picks its own database: its login
/// form signs in, `get_session_info` names the database.
class _FakeOdoo {
  /// Odoo's reason for refusing the form sign-in, or null to accept it.
  String? refusal;

  final List<String> requests = [];

  /// The session cookie of every request made after the form sign-in.
  final List<String?> signedInCookies = [];

  int count(String request) => requests.where((r) => r == request).length;

  late final MockClient client = MockClient((request) async {
    final path = request.url.path;
    requests.add('${request.method} $path');
    final cookie = request.headers['Cookie'] ?? '';
    final sid = RegExp(r'session_id=([^;]+)').firstMatch(cookie)?.group(1);

    if (path == '/web/login' && request.method == 'GET') {
      return http.Response(
        '<form><input type="hidden" name="csrf_token" value="tok"/></form>',
        200,
        headers: {'set-cookie': 'session_id=page-sid; Path=/; HttpOnly'},
      );
    }
    if (path == '/web/login') {
      if (refusal != null) {
        return http.Response(
          '<form><p class="alert alert-danger">$refusal</p></form>',
          200,
        );
      }
      return http.Response(
        '',
        303,
        headers: {
          'location': '/odoo',
          'set-cookie': 'session_id=form-sid; Path=/; HttpOnly',
        },
      );
    }

    signedInCookies.add(sid);
    if (path == '/web/session/authenticate' || path == '/web/session/destroy') {
      return _json(null);
    }
    if (path == '/web/session/get_session_info') {
      return _json({
        'uid': 2,
        'partner_id': 3,
        'username': 'admin@test',
        'name': 'Admin',
        'user_context': {'lang': 'en_US', 'tz': 'UTC'},
        'is_system': false,
        'server_version': '18.0',
        'company_id': 1,
        'db': 'picked_db',
      });
    }
    final params = (jsonDecode(request.body) as Map)['params'] as Map;
    final model = params['model'];
    final method = params['method'];
    if (model == 'ir.module.module' && method == 'search_count') {
      return _json(1);
    }
    if (model == 'res.users' && method == 'read') {
      return _json([
        {
          'id': 2,
          'company_id': [1, 'Company'],
          'company_ids': [1],
          'share': false,
        },
      ]);
    }
    return _json([]);
  });

  static http.Response _json(Object? result) => http.Response(
    jsonEncode({'jsonrpc': '2.0', 'id': 1, 'result': result}),
    200,
    headers: {'content-type': 'application/json'},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeOdoo odoo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ConnectivityService.setInstanceForTesting(_Online());
    OdooSessionManager.resetForTesting();
    SessionService.instance.resetForTesting();
    odoo = _FakeOdoo();
  });

  tearDown(() {
    OdooSessionManager.resetForTesting();
    SessionService.instance.resetForTesting();
  });

  Future<LoginProvider> provider() async {
    final formKey = _FormKey();
    final formState = _FormState();
    when(() => formKey.currentState).thenReturn(formState);
    when(() => formState.validate()).thenReturn(true);
    final provider = LoginProvider();
    // Lets the saved-credentials load finish before the fields are filled.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return provider
      ..formKey = formKey
      ..urlController.text = 'odoo.test'
      ..emailController.text = 'admin@test'
      ..passwordController.text = 'secret'
      ..serverPicksDatabase = true
      ..databaseSettled = true
      ..urlCheck = true
      ..database = null;
  }

  Future<bool> login(LoginProvider provider) {
    final context = _Context();
    when(() => context.mounted).thenReturn(true);
    return http.runWithClient(() => provider.login(context), () => odoo.client);
  }

  group('a server that picks its own database', () {
    test('signs in once, through the login form', () async {
      final signedIn = await login(await provider());

      expect(signedIn, isTrue);
      expect(odoo.count('POST /web/login'), 1);
      expect(odoo.count('POST /web/session/authenticate'), 0);
      expect(odoo.count('POST /web/session/destroy'), 0);
    });

    test('keeps the login form session and the database it reports', () async {
      final loginProvider = await provider();

      await login(loginProvider);

      final session = await OdooSessionManager.getCurrentSession();
      expect(session?.sessionId, 'form-sid');
      expect(session?.database, 'picked_db');
      expect((await AppSessionData.fromPrefs())?.sessionId, 'form-sid');
      expect(loginProvider.database, 'picked_db');
      expect(
        await OdooServerDatabase.rememberedDatabase('odoo.test'),
        'picked_db',
      );
      expect(odoo.signedInCookies, everyElement('form-sid'));
    });

    test('shows Odoo\'s refusal and signs in no other way', () async {
      odoo.refusal = 'Wrong login/password';
      final loginProvider = await provider();

      final signedIn = await login(loginProvider);

      expect(signedIn, isFalse);
      expect(
        loginProvider.errorMessage,
        'Incorrect email or password. Please check your login credentials.',
      );
      expect(odoo.count('POST /web/session/authenticate'), 0);
      expect(await OdooSessionManager.getCurrentSession(), isNull);
    });
  });
}
