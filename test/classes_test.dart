import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mood8/screens/classes/class_report_screen.dart';
import 'package:mood8/services/class_service.dart';
import 'package:mood8/services/pending_invite_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _assignment() => {
      'id': 3,
      'title': 'Listening',
      'target': 20,
      'unit': 'questions',
      'short_target': 8,
      'due_at': '2026-12-11T18:00:00Z',
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('class invite links are captured', () async {
    final svc = PendingInviteService();
    expect(
        await svc.captureFromUri(
            Uri.parse('https://mood8.app/app/?class=ABCD234')),
        isTrue);
    SharedPreferences.setMockInitialValues({});
    expect(await svc.captureFromUri(Uri.parse('mood8://class?code=ABCD234')),
        isTrue);
  });

  test('server errors reach the user as written', () async {
    ClassService().client = MockClient((_) async =>
        http.Response(jsonEncode({'detail': 'No class has that code.'}), 404));
    await expectLater(
      ClassService().preview('zzz'),
      throwsA(isA<ClassError>()
          .having((e) => e.message, 'message', 'No class has that code.')),
    );
  });

  testWidgets('report shows logged, still due and picked up later',
      (tester) async {
    ClassService().client = MockClient((_) async => http.Response(
        jsonEncode({
          'assignment': _assignment(),
          'learners': [
            {
              'name': 'Ann',
              'logged': 8,
              'still_due': 12,
              'short_sessions': 1,
              'picked_up_later': 4,
              'status': 'started',
            }
          ],
          'totals': {
            'learners': 1,
            'done': 0,
            'not_started': 0,
            'used_short_session': 1,
          },
        }),
        200));
    await tester.pumpWidget(MaterialApp(
      home: ClassReportScreen(
          classId: 1, assignment: ClassAssignment.fromJson(_assignment())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Ann'), findsOneWidget);
    expect(find.text('Logged 8 · Still due 12 questions'), findsOneWidget);
    expect(find.text('Picked up later: 4'), findsOneWidget);
    expect(find.textContaining('chats are private'), findsOneWidget);
  });
}
