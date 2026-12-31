import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_inv_app/core/models/appsession.dart';
import 'package:mobo_inv_app/core/services/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('moves the id of an older version out of the preferences', () async {
    SharedPreferences.setMockInitialValues({'sessionId': 'old-sid'});

    expect(await SessionStore.current(), 'old-sid');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('sessionId'), isFalse);
    expect(await SessionStore.current(), 'old-sid');
  });

  test('replaces the id only while the old one is active', () async {
    await SessionStore.saveCurrent('a');
    await SessionStore.replaceCurrent('a', 'b');
    expect(await SessionStore.current(), 'b');

    await SessionStore.replaceCurrent('a', 'c');
    expect(await SessionStore.current(), 'b');

    await SessionStore.clearCurrent();
    expect(await SessionStore.current(), '');
  });

  test('writes land in the order they were made', () async {
    await Future.wait([
      SessionStore.saveCurrent('1'),
      SessionStore.replaceCurrent('1', '2'),
      SessionStore.replaceCurrent('2', '3'),
    ]);
    expect(await SessionStore.current(), '3');
  });

  test('saved accounts keep their own ids', () async {
    await SessionStore.saveForAccount('server|db|1', 'one');
    await SessionStore.saveForAccount('server|db|2', 'two');
    await SessionStore.clearForAccount('server|db|1');

    expect(await SessionStore.ofAccount('server|db|1'), '');
    expect(await SessionStore.ofAccount('server|db|2'), 'two');
  });

  test('two servers with the same login do not share a password', () {
    String key(String server) => AppSessionData.passwordKey(
      serverUrl: server,
      database: 'db',
      userLogin: 'admin',
    );
    expect(key('https://a.test'), isNot(key('https://b.test')));
    expect(key('https://A.test/'), key('https://a.test'));
  });
}
