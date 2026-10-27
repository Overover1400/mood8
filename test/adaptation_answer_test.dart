// A dead adaptation card must be distinguishable from a flaky network.
//
// Regression test for the bug Saeideh hit: adaptation 26 had already been
// decided, so POST /api/adapt/26/answer returned 404 forever. answer()
// collapsed every non-2xx into null, the card showed "Couldn't save that —
// try again", and every retry failed identically with no way out.
//
// The distinction is the whole fix: `gone` means stop asking, a plain null
// means the request did not get through.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mood8/services/adaptation_service.dart';
import 'package:mood8/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AdaptationService svc;

  setUp(() async {
    // answer() no-ops when signed out, and the token is private and read
    // from prefs, so seed it the way the app does.
    SharedPreferences.setMockInitialValues({'mood8.authToken': 'test-token'});
    await AuthService().initialize();
    svc = AdaptationService();
  });

  Future<AdaptationOutcome> answerWith(int status, [String body = '{}']) {
    // Response.bytes with utf8, not Response(String): the latter defaults
    // to latin-1 and chokes on the em dash the server actually sends in
    // its rationale text — which is what the real client receives.
    svc.client = MockClient(
        (_) async => http.Response.bytes(utf8.encode(body), status));
    return svc.answer(1, reason: 'no_time', window: 'morning');
  }

  group('a card the server will never accept again', () {
    for (final status in [400, 404, 409, 410]) {
      test('$status reports gone, not a retryable failure', () async {
        final r = await answerWith(status);
        expect(r.gone, isTrue,
            reason: '$status means the card is finished; the UI must drop '
                'it and refetch rather than invite another tap');
        expect(r.proposal, isNull);
      });
    }
  });

  group('failures that are worth retrying', () {
    for (final status in [500, 502, 503]) {
      test('$status is not reported as gone', () async {
        final r = await answerWith(status);
        expect(r.gone, isFalse,
            reason: 'a server blip must not silently discard a live card');
        expect(r.proposal, isNull);
      });
    }

    // Deliberately excluded from the gone set: an expired token is an auth
    // problem to surface, not a reason to throw the card away.
    for (final status in [401, 403]) {
      test('$status is not reported as gone', () async {
        final r = await answerWith(status);
        expect(r.gone, isFalse);
      });
    }
  });

  test('a good answer returns the proposal the server built', () async {
    final r = await answerWith(
        200,
        jsonEncode({
          'proposal': {
            'id': 1,
            'habit_id': 'h1',
            'habit_title': 'Reflect on team interactions',
            'kind': 'time',
            'from_value': '09:00',
            'to_value': '07:00',
            'rationale': 'Move it to 07:00 — that is when you do well.',
          }
        }));
    expect(r.gone, isFalse);
    expect(r.proposal, isNotNull);
    expect(r.proposal!.id, 1);
  });

  test('a malformed 200 is a failure, not a gone card', () async {
    final r = await answerWith(200, jsonEncode({'proposal': null}));
    expect(r.gone, isFalse);
    expect(r.proposal, isNull);
  });
}
