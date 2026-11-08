// A dead session must sign the user out and ask them to sign in again.
//
// Regression test for what Saeideh saw: the Challenges tab printed the
// backend's raw 401 detail — "Invalid or expired token", then "Missing
// authorization header" — beside a Retry button that could never succeed.
//
// ApiClient had handled 401 correctly for a long time; ChallengeService
// simply never went through it. Tokens last 30 days with no refresh, and
// 95 of 104 real accounts were already past that, so this is the path most
// returning users land on.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mood8/services/auth_service.dart';
import 'package:mood8/services/challenge_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ChallengeService svc;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'mood8.authToken': 'stale-token'});
    await AuthService().initialize();
    svc = ChallengeService();
  });

  void respondWith(int status, Map<String, dynamic> body) {
    svc.client = MockClient(
        (_) async => http.Response.bytes(utf8.encode(jsonEncode(body)), status));
  }

  group('401 is the session dying, not a challenge problem', () {
    // Runs first on purpose: AuthService is a singleton, so once another
    // test has triggered logout() the precondition below can never hold
    // again and this would pass without proving anything.
    test('the stale token is cleared so it stops being sent', () async {
      expect(AuthService().token, isNotNull,
          reason: 'setUp seeded a token; if this fails the singleton '
              'leaked logout state from an earlier test');
      respondWith(401, {'detail': 'Invalid or expired token'});
      try {
        await svc.list();
      } on ChallengeError catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(AuthService().token, isNull,
          reason: 'a token the server rejects must not be kept and resent');
    });

    // The two details the backend actually returns.
    for (final detail in [
      'Invalid or expired token',
      'Missing authorization header',
    ]) {
      test('"$detail" becomes an actionable message', () async {
        respondWith(401, {'detail': detail});
        try {
          await svc.list();
          fail('expected ChallengeError');
        } on ChallengeError catch (e) {
          expect(e.statusCode, 401);
          expect(e.sessionExpired, isTrue,
              reason: 'the UI needs this to offer Sign in instead of Retry');
          expect(e.message, isNot(contains(detail)),
              reason: 'raw backend wording must not reach the user');
          expect(e.message.toLowerCase(), contains('sign in'));
        }
      });
    }

  });

  group('other failures are left alone', () {
    test('500 keeps the server message and is not a session problem',
        () async {
      respondWith(500, {'detail': 'Something broke'});
      try {
        await svc.list();
        fail('expected ChallengeError');
      } on ChallengeError catch (e) {
        expect(e.statusCode, 500);
        expect(e.sessionExpired, isFalse,
            reason: 'a server blip must not sign the user out');
        expect(e.message, contains('Something broke'));
      }
    });

    test('404 is not a session problem', () async {
      respondWith(404, {'detail': 'No such challenge.'});
      try {
        await svc.list();
        fail('expected ChallengeError');
      } on ChallengeError catch (e) {
        expect(e.sessionExpired, isFalse);
      }
    });
  });
}
