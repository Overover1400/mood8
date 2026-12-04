import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/frequency.dart';
import '../models/habit.dart';
import '../models/habit_log.dart';

/// "I only have 20 minutes today": a rule-based suggestion of what to keep,
/// shorten or move. It runs on the device, needs no coach and changes no
/// habit. The user decides, and only logged work ever counts.
enum ReplanChoice { keep, shorten, move }

class ReplanTask {
  const ReplanTask({
    required this.id,
    required this.title,
    required this.minutes,
    this.target,
    this.unit,
  });

  final String id;
  final String title;

  /// How long the full habit takes.
  final int minutes;

  /// Daily amount for counted habits, e.g. 10 (pages).
  final int? target;
  final String? unit;
}

/// What this user did with earlier suggestions for one habit, plus how much
/// of it they usually manage when they don't finish.
class ReplanHistory {
  const ReplanHistory({
    this.shortenTaken = 0,
    this.shortenDismissed = 0,
    this.partialFraction,
  });

  final int shortenTaken;
  final int shortenDismissed;
  final double? partialFraction;

  bool get prefersMove =>
      shortenDismissed >= 2 && shortenDismissed > shortenTaken;
}

class ReplanItem {
  ReplanItem({
    required this.task,
    required this.suggested,
    required this.shortMinutes,
  }) : choice = suggested;

  final ReplanTask task;
  final ReplanChoice suggested;

  /// Length of the shorter version, whether or not it was suggested.
  final int shortMinutes;
  ReplanChoice choice;

  int get minutes => switch (choice) {
        ReplanChoice.keep => task.minutes,
        ReplanChoice.shorten => shortMinutes,
        ReplanChoice.move => 0,
      };

  bool get canShorten => shortMinutes < task.minutes;

  /// The smaller amount for a counted habit, or null.
  int? get shortAmount {
    final t = task.target;
    if (t == null || t < 2 || !canShorten) return null;
    return (t * shortMinutes / task.minutes).round().clamp(1, t - 1);
  }
}

/// Smallest version worth suggesting: a quarter of it, at least 5 minutes.
int minimumMinutes(int full) {
  if (full <= 5) return full;
  final quarter = (full / 4).ceil();
  return quarter < 5 ? 5 : quarter;
}

/// Habits in [priority] (most important first) get the time first, then the
/// rest in their usual order.
List<ReplanItem> suggestPlan({
  required int availableMinutes,
  required List<ReplanTask> tasks,
  List<String> priority = const [],
  Map<String, ReplanHistory> history = const {},
}) {
  final byId = {for (final t in tasks) t.id: t};
  final ordered = [
    for (final id in priority)
      if (byId[id] != null) byId[id]!,
    for (final t in tasks)
      if (!priority.contains(t.id)) t,
  ];
  var left = availableMinutes < 0 ? 0 : availableMinutes;
  return [
    for (final t in ordered)
      () {
        final h = history[t.id] ?? const ReplanHistory();
        final floor = minimumMinutes(t.minutes);
        final canShorten = floor < t.minutes;
        // Aim for what they usually manage; otherwise half.
        final usual = (t.minutes * (h.partialFraction ?? 0.5)).round();
        var short = canShorten
            ? usual.clamp(floor, t.minutes - 1)
            : t.minutes;
        final ReplanChoice choice;
        if (t.minutes <= left) {
          choice = ReplanChoice.keep;
          left -= t.minutes;
        } else if (canShorten && floor <= left && !h.prefersMove) {
          choice = ReplanChoice.shorten;
          if (short > left) short = left;
          left -= short;
        } else {
          choice = ReplanChoice.move;
        }
        return ReplanItem(task: t, suggested: choice, shortMinutes: short);
      }(),
  ];
}

/// A starting guess for how long a habit takes; the user can change it.
int estimateMinutes(Habit h) {
  final unit = (h.targetUnit ?? '').toLowerCase();
  final target = h.targetValue ?? 0;
  if (target > 0 && unit.startsWith('min')) return target.clamp(1, 240);
  if (target > 0 && (unit.startsWith('hour') || unit == 'h')) {
    return (target * 60).clamp(1, 240);
  }
  return 10;
}

/// This week against the original target.
class WeekProgress {
  const WeekProgress({
    required this.target,
    required this.logged,
    required this.sessionsLeft,
    required this.unit,
  });

  final int target;
  final int logged;
  final int sessionsLeft;
  final String unit;

  int get remaining => logged >= target ? 0 : target - logged;

  /// How the rest spreads over the sessions still available.
  int get perSession => remaining == 0 || sessionsLeft == 0
      ? 0
      : (remaining / sessionsLeft).ceil();
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Null for habits without a weekly meaning (bad habits).
WeekProgress? weekProgress(
  Habit h,
  Iterable<HabitLog> logs,
  DateTime now, {
  bool weekStartsSunday = false,
}) {
  if (h.isAvoid) return null;
  final today = _day(now);
  final startDay = weekStartsSunday ? DateTime.sunday : DateTime.monday;
  final back = (today.weekday - startDay + 7) % 7;
  final days = [
    for (var i = 0; i < 7; i++)
      DateTime(today.year, today.month, today.day - back + i),
  ];
  final byDay = <DateTime, HabitLog>{
    for (final l in logs)
      if (l.habitId == h.id) _day(l.date): l,
  };
  final created = _day(h.createdAt);
  final scheduled = [
    for (final d in days)
      if (h.isScheduledFor(d) && !d.isBefore(created)) d,
  ];
  final open = [
    for (final d in scheduled)
      if (!d.isBefore(today) && !(byDay[d]?.isCompleted ?? false)) d,
  ];
  final counted = h.effectiveTarget > 1;
  final int target;
  final int logged;
  if (h.frequency == Frequency.xPerWeek && counted) {
    target = h.effectiveTarget; // already a weekly number
    logged = days.fold(0, (s, d) => s + (byDay[d]?.value ?? 0));
  } else if (counted) {
    target = h.effectiveTarget * scheduled.length;
    logged = days.fold(0, (s, d) => s + (byDay[d]?.value ?? 0));
  } else {
    target = scheduled.length;
    logged = days.where((d) => byDay[d]?.isCompleted ?? false).length;
  }
  if (target == 0) return null;
  return WeekProgress(
    target: target,
    logged: logged,
    sessionsLeft: open.length,
    unit: counted ? (h.targetUnit ?? '') : 'days',
  );
}

/// Average share of the target on days that were started but not finished.
double? partialFractionOf(String habitId, Iterable<HabitLog> logs) {
  final parts = [
    for (final l in logs)
      if (l.habitId == habitId && l.value > 0 && l.value < l.targetValue)
        l.value / l.targetValue,
  ];
  if (parts.length < 3) return null;
  return parts.reduce((a, b) => a + b) / parts.length;
}

/// Today's saved plan and the record of accepted and dismissed suggestions.
class ReplanStore {
  static const _historyKey = 'mood8.replan.history';

  static String _planKey(DateTime d) =>
      'mood8.replan.plan.${d.year}-${d.month}-${d.day}';

  Future<Map<String, dynamic>> _read(String key) async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null) return {};
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, ReplanHistory>> history(
      Iterable<String> ids, Iterable<HabitLog> logs) async {
    final saved = await _read(_historyKey);
    return {
      for (final id in ids)
        id: ReplanHistory(
          shortenTaken: (saved[id]?['taken'] as num?)?.toInt() ?? 0,
          shortenDismissed: (saved[id]?['dismissed'] as num?)?.toInt() ?? 0,
          partialFraction: partialFractionOf(id, logs),
        ),
    };
  }

  /// Saves the plan the user chose and remembers what they did with each
  /// "shorten" suggestion.
  Future<void> save(DateTime day, List<ReplanItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final history = await _read(_historyKey);
    for (final i in items) {
      final taken = i.choice == ReplanChoice.shorten;
      final dismissed = i.suggested == ReplanChoice.shorten && !taken;
      if (!taken && !dismissed) continue;
      final row = Map<String, dynamic>.from(
          history[i.task.id] as Map? ?? const <String, dynamic>{});
      final key = taken ? 'taken' : 'dismissed';
      row[key] = ((row[key] as num?)?.toInt() ?? 0) + 1;
      history[i.task.id] = row;
    }
    await prefs.setString(_historyKey, jsonEncode(history));
    await prefs.setString(
      _planKey(day),
      jsonEncode({
        'items': [
          for (final i in items)
            {
              'id': i.task.id,
              'title': i.task.title,
              'choice': i.choice.name,
              'minutes': i.minutes,
              'amount': i.choice == ReplanChoice.shorten ? i.shortAmount : null,
              'unit': i.task.unit,
            },
        ],
      }),
    );
  }

  Future<List<Map<String, dynamic>>> plan(DateTime day) async {
    final items = (await _read(_planKey(day)))['items'];
    return [
      for (final i in (items as List? ?? const [])) i as Map<String, dynamic>,
    ];
  }

  Future<void> clear(DateTime day) async =>
      (await SharedPreferences.getInstance()).remove(_planKey(day));
}
