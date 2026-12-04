import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mood8/models/frequency.dart';
import 'package:mood8/models/habit.dart';
import 'package:mood8/models/habit_log.dart';
import 'package:mood8/models/habit_type.dart';
import 'package:mood8/models/routine_category.dart';
import 'package:mood8/screens/replan_screen.dart';
import 'package:mood8/services/class_service.dart';
import 'package:mood8/services/replan_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _read = ReplanTask(
    id: 'r', title: 'Read', minutes: 20, target: 20, unit: 'pages');
const _run = ReplanTask(id: 'x', title: 'Run', minutes: 30);
const _water = ReplanTask(id: 'w', title: 'Water', minutes: 5);

Habit _habit({
  Frequency frequency = Frequency.daily,
  int? target = 10,
  String? unit = 'pages',
}) =>
    Habit(
      id: 'h',
      title: 'Read',
      icon: '📚',
      habitType: target == null ? HabitType.yesNo : HabitType.counter,
      identity: 'Reader',
      category: RoutineCategory.health,
      frequency: frequency,
      color: 0,
      createdAt: DateTime(2026, 1, 1),
      targetValue: target,
      targetUnit: unit,
    );

HabitLog _log(DateTime day, int value) => HabitLog(
    id: '$day', habitId: 'h', date: day, value: value, targetValue: 10,
    timestamp: day);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the most important habit gets the time first', () {
    final plan = suggestPlan(
        availableMinutes: 30,
        tasks: [_water, _read, _run],
        priority: ['x']);
    expect(plan.map((i) => '${i.task.id}:${i.choice.name}'),
        ['x:keep', 'w:move', 'r:move']);
  });

  test('keeps, shortens and moves within the time given', () {
    final plan =
        suggestPlan(availableMinutes: 28, tasks: [_read, _run, _water]);
    expect(plan.map((i) => i.choice), [
      ReplanChoice.keep,
      ReplanChoice.shorten,
      ReplanChoice.move,
    ]);
    expect(plan.fold(0, (s, i) => s + i.minutes), lessThanOrEqualTo(28));
    expect(plan[1].shortMinutes, 8);
  });

  test('a dismissed suggestion changes the next one', () async {
    final store = ReplanStore();
    final day = DateTime(2026, 12, 4);
    for (var i = 0; i < 2; i++) {
      final plan = suggestPlan(availableMinutes: 10, tasks: [_read]);
      expect(plan.single.choice, ReplanChoice.shorten);
      plan.single.choice = ReplanChoice.move;
      await store.save(day, plan);
    }
    final history = await store.history(['r'], const []);
    expect(
        suggestPlan(availableMinutes: 10, tasks: [_read], history: history)
            .single
            .choice,
        ReplanChoice.move);
    expect((await store.plan(day)).single['choice'], 'move');
  });

  test('unfinished work spreads over the sessions left, target stays', () {
    final wed = DateTime(2026, 12, 9); // week Mon 7 – Sun 13
    final w = weekProgress(
        _habit(), [_log(DateTime(2026, 12, 7), 10)], wed)!;
    expect((w.target, w.logged, w.sessionsLeft, w.perSession), (70, 10, 5, 12));
    final weekly = weekProgress(
        _habit(frequency: Frequency.xPerWeek, target: 3, unit: 'sessions'),
        const [],
        wed)!;
    expect(weekly.target, 3);
  });

  test('assignment spread counts both ends', () {
    final s = spreadOver(20, DateTime(2026, 12, 11, 18),
        now: DateTime(2026, 12, 8, 9));
    expect((s.days, s.perDay), (4, 5));
  });

  test('work logged offline is kept and sent once', () async {
    var online = false;
    final bodies = <Map<String, dynamic>>[];
    ClassService().client = MockClient((req) async {
      if (!online) throw http.ClientException('offline');
      bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response('{}', 200);
    });
    expect(await ClassService().logWork(1, 3, 4), isFalse);
    expect(await ClassService().pending(), {3: 4});
    await ClassService().flushQueue(); // still offline: nothing is lost
    expect(await ClassService().pending(), {3: 4});
    online = true;
    await ClassService().flushQueue();
    await ClassService().flushQueue();
    expect(await ClassService().pending(), isEmpty);
    expect(bodies.single['amount'], 4);
    expect(bodies.single['client_id'], isNotEmpty);
    expect(bodies.single['logged_at'], isNotEmpty);
  });

  testWidgets('replan screen suggests and saves a plan', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: ReplanScreen(habits: [_habit(target: 30, unit: 'minutes')])));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10 min'));
    await tester.tap(find.text('Suggest a plan'));
    await tester.pumpAndSettle();
    expect(find.text('Planned 10 of 10 min'), findsOneWidget);
    await tester.tap(find.text('Use this plan'));
    await tester.pumpAndSettle();
    expect(find.text('Your plan for today'), findsOneWidget);
  });
}
