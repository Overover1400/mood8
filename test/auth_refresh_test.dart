// The startup refresh decision, which is what rescues a returning user.
//
// If this misjudges staleness the whole feature is inert: too strict and a
// month-old session is never renewed (the bug we are fixing), too loose and
// every launch spends a single-use token for nothing.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mood8/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A JWT shaped like the backend's, with the given expiry. Only the
/// payload matters — nothing client-side verifies the signature.
String jwtExpiring(Duration fromNow) {
  String seg(Map<String, dynamic> m) => base64Url
      .encode(utf8.encode(jsonEncode(m)))
      .replaceAll('=', '');
  final exp = DateTime.now().toUtc().add(fromNow).millisecondsSinceEpoch ~/
      1000;
  return '${seg({'alg': 'HS256'})}.${seg({'sub': '1', 'exp': exp})}.sig';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Boots a fresh AuthService state from prefs and reports whether it
  /// spent the refresh token.
  Future<bool> didRefresh({
    required String accessToken,
    String? refreshToken,
    int responseStatus = 200,
  }) async {
    SharedPreferences.setMockInitialValues({
      'mood8.authToken': accessToken,
      if (refreshToken != null) 'mood8.refreshToken': refreshToken,
      'mood8.authUser': jsonEncode(
          {'id': 1, 'email': 'a@b.c', 'name': 'A', 'is_premium': false}),
    });
    var called = false;
    final svc = AuthService();
    svc.client = MockClient((req) async {
      if (req.url.path.endsWith('/auth/refresh')) {
        called = true;
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'success': true,
              'token': jwtExpiring(const Duration(days: 30)),
              'refresh_token': 'rotated-token',
              'user': {
                'id': 1,
                'email': 'a@b.c',
                'name': 'A',
                'is_premium': false
              },
            })),
            responseStatus);
      }
      return http.Response('{}', 404);
    });
    svc.resetForTest();
    await svc.initialize();
    return called;
  }

  group('deciding whether to refresh at launch', () {
    test('an expired access token is refreshed', () async {
      expect(
          await didRefresh(
              accessToken: jwtExpiring(const Duration(days: -5)),
              refreshToken: 'stored'),
          isTrue,
          reason: 'this is the returning-user case the feature exists for');
    });

    test('a token expiring inside the window is refreshed early', () async {
      expect(
          await didRefresh(
              accessToken: jwtExpiring(const Duration(days: 3)),
              refreshToken: 'stored'),
          isTrue,
          reason: 'renew before the cliff so an active user never hits it');
    });

    test('a healthy token is left alone', () async {
      expect(
          await didRefresh(
              accessToken: jwtExpiring(const Duration(days: 25)),
              refreshToken: 'stored'),
          isFalse,
          reason: 'refresh tokens are single-use; do not burn one per launch');
    });

    test('an unparseable token is treated as stale', () async {
      expect(
          await didRefresh(accessToken: 'not-a-jwt', refreshToken: 'stored'),
          isTrue,
          reason: 'cannot prove it is good, so assume it is not');
    });

    test('no refresh token means no call', () async {
      expect(
          await didRefresh(accessToken: jwtExpiring(const Duration(days: -5))),
          isFalse,
          reason: 'nothing to spend; the 401 path signs them out instead');
    });
  });

  test('a 5xx during refresh does NOT sign the user out', () async {
    // Found by the daily agent. Every non-2xx used to mean logout, so a
    // transient backend failure permanently signed a user out — the exact
    // wall refresh tokens exist to remove. The health monitor has logged
    // real 502s and timeout windows, so this was reachable, not theoretical.
    SharedPreferences.setMockInitialValues({
      'mood8.authToken': jwtExpiring(const Duration(days: -5)),
      'mood8.refreshToken': 'still-good',
      'mood8.authUser': jsonEncode(
          {'id': 1, 'email': 'a@b.c', 'name': 'A', 'is_premium': false}),
    });
    final svc = AuthService();
    svc.client = MockClient((_) async => http.Response('{}', 503));
    svc.resetForTest();
    await svc.initialize();
    expect(svc.token, isNotNull,
        reason: 'a server that failed to answer is not a refused credential; '
            'dropping the session here recreates the 30-day wall');
  });

  test('a rejected refresh signs the user out', () async {
    await didRefresh(
        accessToken: jwtExpiring(const Duration(days: -5)),
        refreshToken: 'stale',
        responseStatus: 401);
    expect(AuthService().token, isNull,
        reason: 'a refresh token the server refuses is the end of the '
            'session — keeping it would retry forever');
  });
}
