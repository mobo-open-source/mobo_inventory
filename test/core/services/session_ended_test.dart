// `http` comes with odoo_rpc; lib/ imports it the same way.
// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobo_inv_app/core/models/appsession.dart';
import 'package:mobo_inv_app/core/services/connectivity_service.dart';
import 'package:mobo_inv_app/core/services/inventory_access_service.dart';
import 'package:mobo_inv_app/core/services/odoo_session_manager.dart';
import 'package:mobo_inv_app/core/services/session_expiry_handler.dart';
import 'package:mobo_inv_app/core/services/session_service.dart';
import 'package:mobo_inv_app/core/services/session_store.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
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

/// What the fake Odoo server answers.
enum _Reply { ok, expired, html, badGateway, unreachable }

/// A fake Odoo server: answers JSON-RPC by path and records every request.
class _FakeOdoo {
  _Reply callKw = _Reply.ok;
  _Reply sessionInfo = _Reply.ok;

  /// Replies for `call_kw` taken before [callKw], one per request.
  final List<_Reply> callKwQueue = [];

  /// Set-Cookie sent with the next successful `call_kw` answer.
  String? rotateTo;

  /// Delay before `get_session_info` answers, so concurrent calls overlap.
  Duration sessionInfoDelay = Duration.zero;

  /// When set, `/web/session/destroy` never answers.
  bool hangDestroy = false;

  final List<String> paths = [];
  final List<String> destroyed = [];

  int count(String path) => paths.where((p) => p == path).length;

  late final MockClient client = MockClient((request) async {
    final path = request.url.path;
    paths.add(path);
    final cookie = request.headers['Cookie'] ?? '';
    final sid = RegExp(r'session_id=([^;]+)').firstMatch(cookie)?.group(1);

    if (path == '/web/session/destroy') {
      destroyed.add('${request.url.origin}|$sid');
      if (hangDestroy) return Completer<http.Response>().future;
      return _json({'result': null});
    }
    if (path == '/web/session/authenticate') {
      return _json({
        'result': {'uid': 2, 'username': 'admin'},
      });
    }
    if (path == '/web/session/get_session_info') {
      await Future<void>.delayed(sessionInfoDelay);
      return _answer(sessionInfo, {'uid': 2, 'name': 'Admin'});
    }
    final reply = callKwQueue.isNotEmpty ? callKwQueue.removeAt(0) : callKw;
    final rotated = reply == _Reply.ok ? rotateTo : null;
    if (rotated != null) rotateTo = null;
    return _answer(reply, [
      {'id': 1},
    ], setCookie: rotated == null ? null : 'session_id=$rotated; Path=/');
  });

  http.Response _answer(_Reply reply, Object? result, {String? setCookie}) {
    switch (reply) {
      case _Reply.ok:
        return _json({'result': result}, setCookie: setCookie);
      case _Reply.expired:
        return _json({
          'error': {
            'code': 100,
            'message': 'Odoo Session Expired',
            'data': {'name': 'odoo.http.SessionExpiredException'},
          },
        });
      case _Reply.html:
        // Odoo hands a request without a live session a new, anonymous one.
        return http.Response(
          '<!DOCTYPE html><html><body>404 Not Found</body></html>',
          404,
          headers: {
            'content-type': 'text/html',
            'set-cookie': 'session_id=anonymous; Path=/',
          },
        );
      case _Reply.badGateway:
        return http.Response('<html>502 Bad Gateway</html>', 502);
      case _Reply.unreachable:
        throw http.ClientException('Connection refused');
    }
  }

  static http.Response _json(Map<String, dynamic> body, {String? setCookie}) =>
      http.Response(
        jsonEncode({'jsonrpc': '2.0', 'id': 1, ...body}),
        200,
        headers: {'content-type': 'application/json', 'set-cookie': ?setCookie},
      );
}

const _url = 'https://odoo.test';
const _otherUrl = 'https://other.test';

AppSessionData _session({String id = 'sid-1', DateTime? expiresAt}) =>
    AppSessionData(
      odooSession: OdooSession(
        id: id,
        userId: 2,
        partnerId: 3,
        companyId: 1,
        allowedCompanies: const [],
        userLogin: 'admin',
        userName: 'Admin',
        userLang: 'en_US',
        userTz: 'UTC',
        isSystem: true,
        dbName: 'db',
        serverVersion: '19.0',
      ),
      password: 'saved-password',
      serverUrl: _url,
      database: 'db',
      expiresAt: expiresAt ?? DateTime.now().add(const Duration(hours: 1)),
      selectedCompanyId: 1,
      allowedCompanyIds: const [1],
    );

Map<String, dynamic> _readCall() => {
  'model': 'stock.picking',
  'method': 'search_read',
  'args': [],
  'kwargs': {},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeOdoo odoo;
  late int signOuts;

  /// Runs [body] with every HTTP request going to [odoo].
  Future<T> withServer<T>(Future<T> Function() body) =>
      http.runWithClient(body, () => odoo.client);

  /// Lets fire-and-forget requests reach the fake server.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// Signs in [session] the way a launch does, with a second saved account.
  Future<void> signIn(AppSessionData session) async {
    await session.saveToPrefs();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('stored_accounts', [
      jsonEncode({
        'userId': '2',
        'serverUrl': _url,
        'database': 'db',
        'username': 'admin',
        'userName': 'Admin',
        'sessionId': session.sessionId,
        'isCurrent': true,
      }),
      jsonEncode({
        'userId': '7',
        'serverUrl': _otherUrl,
        'database': 'odb',
        'username': 'other',
        'userName': 'Other',
        'sessionId': 'other-sid',
        'isCurrent': false,
      }),
    ]);
    OdooSessionManager.setSessionForTesting(session);
    await SessionService.instance.initialize();
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ConnectivityService.setInstanceForTesting(_Online());
    OdooSessionManager.resetForTesting();
    SessionService.instance.resetForTesting();
    InventoryAccessService.consumePendingSignOutMessage();

    odoo = _FakeOdoo();
    signOuts = 0;
    SessionExpiryHandler.init();
    final signOut = OdooSessionManager.onSessionEnded!;
    OdooSessionManager.onSessionEnded = () async {
      signOuts++;
      await signOut();
    };
  });

  tearDown(() {
    OdooSessionManager.resetForTesting();
    SessionService.instance.resetForTesting();
  });

  Future<bool> isLoggedIn() async =>
      (await SharedPreferences.getInstance()).getBool('isLoggedIn') ?? false;

  group('a session the server ended', () {
    test(
      'signs out without a password login, keeping the other account',
      () async {
        await withServer(() async {
          await signIn(_session());
          odoo
            ..callKw = _Reply.expired
            ..sessionInfo = _Reply.expired;

          await expectLater(
            OdooSessionManager.callKwWithCompany(_readCall()),
            throwsA(isA<SessionEndedException>()),
          );
          await settle();
        });

        expect(signOuts, 1);
        expect(odoo.count('/web/session/authenticate'), 0);
        expect(await isLoggedIn(), isFalse);
        expect(SessionService.instance.currentSession, isNull);
        expect(
          InventoryAccessService.consumePendingSignOutMessage(),
          'Your session has expired. Please sign in again.',
        );
        final saved = SessionService.instance.storedAccounts
            .map((a) => a['userId'])
            .toList();
        expect(saved, containsAll(['2', '7']));
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('lastServerUrl'), _url);
        expect(prefs.getString('lastDatabase'), 'db');
      },
    );

    test('the forced sign-out ends nothing on the server', () async {
      await withServer(() async {
        await signIn(_session());
        odoo
          ..callKw = _Reply.expired
          ..sessionInfo = _Reply.expired;

        await expectLater(
          OdooSessionManager.callKwWithCompany(_readCall()),
          throwsA(isA<SessionEndedException>()),
        );
        await settle();
      });

      expect(signOuts, 1);
      expect(odoo.count('/web/session/destroy'), 0);
    });

    test('a 404 page (db_name moved) signs out', () async {
      await withServer(() async {
        await signIn(_session());
        odoo
          ..callKw = _Reply.html
          ..sessionInfo = _Reply.html;

        await expectLater(
          OdooSessionManager.safeCallKwWithoutCompany(_readCall()),
          throwsA(isA<SessionEndedException>()),
        );
      });

      expect(signOuts, 1);
      expect(odoo.count('/web/session/authenticate'), 0);
      expect(await isLoggedIn(), isFalse);
    });

    test('concurrent failures ask the server once and sign out once', () async {
      await withServer(() async {
        await signIn(_session());
        odoo
          ..callKw = _Reply.expired
          ..sessionInfo = _Reply.expired
          ..sessionInfoDelay = const Duration(milliseconds: 50);

        await Future.wait([
          for (var i = 0; i < 5; i++)
            expectLater(
              OdooSessionManager.callKwWithCompany(_readCall()),
              throwsA(isA<SessionEndedException>()),
            ),
        ]);
      });

      expect(signOuts, 1);
      expect(odoo.count('/web/session/get_session_info'), 1);
      expect(odoo.count('/web/session/authenticate'), 0);
    });

    test(
      'an expired local session is checked, not renewed with the password',
      () async {
        await withServer(() async {
          await signIn(
            _session(
              expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
            ),
          );
          odoo.sessionInfo = _Reply.expired;

          await expectLater(
            OdooSessionManager.callKwWithCompany(_readCall()),
            throwsA(isA<SessionEndedException>()),
          );
        });

        expect(signOuts, 1);
        expect(odoo.count('/web/session/authenticate'), 0);
        expect(odoo.count('/web/dataset/call_kw'), 0);
      },
    );

    test('verifySession on resume signs out', () async {
      await withServer(() async {
        await signIn(_session());
        odoo.sessionInfo = _Reply.expired;

        await OdooSessionManager.verifySession();
      });

      expect(signOuts, 1);
      expect(await isLoggedIn(), isFalse);
    });

    test(
      'inside withoutEndingSession the call fails but nobody is signed out',
      () async {
        await withServer(() async {
          await signIn(_session());
          odoo
            ..callKw = _Reply.expired
            ..sessionInfo = _Reply.expired;

          await expectLater(
            OdooSessionManager.withoutEndingSession(
              () => OdooSessionManager.callKwWithCompany(_readCall()),
            ),
            throwsA(isA<SessionEndedException>()),
          );
        });

        expect(signOuts, 0);
        expect(await isLoggedIn(), isTrue);
      },
    );
  });

  group('a session that still holds', () {
    test('is retried once without signing out', () async {
      final result = await withServer(() async {
        await signIn(_session());
        odoo.callKwQueue.add(_Reply.expired);

        return OdooSessionManager.callKwWithCompany(_readCall());
      });

      expect(result, [
        {'id': 1},
      ]);
      expect(signOuts, 0);
      expect(odoo.count('/web/session/get_session_info'), 1);
      expect(odoo.count('/web/dataset/call_kw'), 2);
      expect(odoo.count('/web/session/authenticate'), 0);
      expect(await isLoggedIn(), isTrue);
    });

    test('a second failure is an ordinary error', () async {
      await withServer(() async {
        await signIn(_session());
        odoo.callKw = _Reply.expired;

        await expectLater(
          OdooSessionManager.callKwWithCompany(_readCall()),
          throwsA(
            isA<OdooSessionExpiredException>().having(
              (e) => e is SessionEndedException,
              'is SessionEndedException',
              isFalse,
            ),
          ),
        );
      });

      expect(signOuts, 0);
      expect(await isLoggedIn(), isTrue);
    });
  });

  group('an unreachable server', () {
    test('does not sign out when the check cannot be made', () async {
      await withServer(() async {
        await signIn(_session());
        odoo
          ..callKw = _Reply.expired
          ..sessionInfo = _Reply.unreachable;

        await expectLater(
          OdooSessionManager.callKwWithCompany(_readCall()),
          throwsA(isA<http.ClientException>()),
        );
      });

      expect(signOuts, 0);
      expect(await isLoggedIn(), isTrue);
    });

    test('does not sign out on a 502 from a proxy', () async {
      await withServer(() async {
        await signIn(_session());
        odoo
          ..callKw = _Reply.badGateway
          ..sessionInfo = _Reply.badGateway;

        await expectLater(
          OdooSessionManager.callKwWithCompany(_readCall()),
          throwsA(isA<ServerUnreachableException>()),
        );
      });

      expect(signOuts, 0);
      expect(await isLoggedIn(), isTrue);
    });

    test('does not sign out on resume', () async {
      await withServer(() async {
        await signIn(_session());
        odoo.sessionInfo = _Reply.unreachable;

        await OdooSessionManager.verifySession();
      });

      expect(signOuts, 0);
      expect(await isLoggedIn(), isTrue);
    });
  });

  group('rotated session ids', () {
    test('are stored, and the saved account follows', () async {
      await withServer(() async {
        await signIn(_session());
        odoo.rotateTo = 'sid-rotated';

        await OdooSessionManager.callKwWithCompany(_readCall());
        await settle();
      });

      expect(await SessionStore.current(), 'sid-rotated');
      expect(OdooSessionManager.liveSessionId(), 'sid-rotated');
      final current = SessionService.instance.storedAccounts.firstWhere(
        (a) => a['userId'] == '2',
      );
      expect(current['sessionId'], 'sid-rotated');
    });

    test('a dead session\'s cookie is not stored', () async {
      await withServer(() async {
        await signIn(_session());
        odoo.callKw = _Reply.ok;
        odoo.callKwQueue.add(_Reply.html);
        odoo.sessionInfo = _Reply.ok;

        // The session holds, so the page is an error of its own. The call may
        // have been carried out, so it must not be sent again.
        await expectLater(
          OdooSessionManager.callKwWithCompany(_readCall()),
          throwsA(isA<FormatException>()),
        );
      });

      expect(odoo.count('/web/dataset/call_kw'), 1);
      expect(await SessionStore.current(), 'sid-1');
    });
  });

  group('logout', () {
    test(
      'ends the live rotated session and the forgotten saved accounts',
      () async {
        await withServer(() async {
          await signIn(_session());
          odoo.rotateTo = 'sid-rotated';
          await OdooSessionManager.callKwWithCompany(_readCall());
          await settle();

          await SessionService.instance.logout();
          await settle();
        });

        expect(
          odoo.destroyed,
          unorderedEquals(['$_url|sid-rotated', '$_otherUrl|other-sid']),
        );
        expect(await isLoggedIn(), isFalse);
        expect(SessionService.instance.storedAccounts, isEmpty);
      },
    );

    test('is not held up by a server that does not answer', () async {
      odoo.hangDestroy = true;

      await withServer(() async {
        await signIn(_session());
        await SessionService.instance.logout().timeout(
          const Duration(seconds: 2),
        );
        await settle();
      });

      expect(odoo.destroyed, hasLength(2));
      expect(await isLoggedIn(), isFalse);
    });

    test('removing a saved account ends its session', () async {
      await withServer(() async {
        await signIn(_session());
        final index = SessionService.instance.storedAccounts.indexWhere(
          (a) => a['userId'] == '7',
        );

        await SessionService.instance.removeStoredAccount(index);
        await settle();
      });

      expect(odoo.destroyed, ['$_otherUrl|other-sid']);
      expect(await isLoggedIn(), isTrue);
    });
  });
}
