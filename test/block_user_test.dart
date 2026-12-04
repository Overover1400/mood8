import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mood8/screens/settings/blocked_users_screen.dart';
import 'package:mood8/services/challenge_service.dart';

void main() {
  testWidgets('blocked list shows people and unblocks them', (tester) async {
    final calls = <String>[];
    var blocked = true;
    ChallengeService().client = MockClient((req) async {
      calls.add('${req.method} ${req.url.path}');
      if (req.method == 'DELETE') blocked = false;
      return http.Response(
          blocked ? '{"blocked":[{"id":7,"name":"Ben"}]}' : '{"blocked":[]}',
          200);
    });
    await tester.pumpWidget(const MaterialApp(home: BlockedUsersScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Ben'), findsOneWidget);
    await tester.tap(find.text('Unblock'));
    await tester.pumpAndSettle();
    expect(calls, contains('DELETE /api/users/7/block'));
    expect(find.text("You haven't blocked anyone."), findsOneWidget);
  });
}
