import 'package:flutter/material.dart';

import '../models/habit.dart';
import '../services/habit_repository.dart';
import '../services/preferences_service.dart';
import '../services/replan_service.dart';
import '../theme/app_theme.dart';
import 'classes/class_widgets.dart';

/// Replan several habits at once, and see this week against its target.
class ReplanScreen extends StatefulWidget {
  const ReplanScreen({super.key, this.habits});

  /// Tests pass habits here; the app reads the repository.
  final List<Habit>? habits;

  @override
  State<ReplanScreen> createState() => _ReplanScreenState();
}

class _ReplanScreenState extends State<ReplanScreen> {
  final _store = ReplanStore();
  final DateTime _today = DateTime.now();
  late final HabitRepository? _repo =
      widget.habits == null ? HabitRepository() : null;
  late final List<Habit> _all = widget.habits ?? _repo!.getActiveHabits();

  int _available = 20;
  final List<String> _priority = [];
  final Map<String, int> _minutes = {};
  List<ReplanItem>? _suggestion;
  List<Map<String, dynamic>> _saved = const [];

  List<Habit> get _pending => [
        for (final h in _all)
          if (!h.isAvoid &&
              h.isScheduledFor(_today) &&
              !(_repo?.getLogForDate(h.id, _today)?.isCompleted ?? false))
            h,
      ];

  @override
  void initState() {
    super.initState();
    _store.plan(_today).then((p) {
      if (mounted) setState(() => _saved = p);
    });
  }

  int _minutesFor(Habit h) => _minutes[h.id] ?? estimateMinutes(h);

  Future<void> _suggest() async {
    final pending = _pending;
    final history = await _store.history(
        pending.map((h) => h.id),
        [
          for (final h in pending) ...?_repo?.getLast30Days(h.id),
        ]);
    if (!mounted) return;
    setState(() {
      _suggestion = suggestPlan(
        availableMinutes: _available,
        priority: _priority,
        history: history,
        tasks: [
          for (final h in pending)
            ReplanTask(
              id: h.id,
              title: h.title,
              minutes: _minutesFor(h),
              target: h.effectiveTarget > 1 ? h.targetValue : null,
              unit: h.targetUnit,
            ),
        ],
      );
    });
  }

  Future<void> _save() async {
    await _store.save(_today, _suggestion!);
    final saved = await _store.plan(_today);
    if (mounted) {
      setState(() {
        _saved = saved;
        _suggestion = null;
      });
    }
  }

  Future<void> _change() async {
    await _store.clear(_today);
    if (mounted) setState(() => _saved = const []);
  }

  TextStyle _ink(BuildContext c) =>
      TextStyle(color: BrandColors.ink(c), fontWeight: FontWeight.w700);

  @override
  Widget build(BuildContext context) {
    return ClassScaffold(
      title: 'Replan today',
      onRefresh: () async => setState(() {}),
      children: [
        if (_saved.isNotEmpty)
          ..._savedPlan(context)
        else if (_pending.isEmpty)
          const ClassNote('Nothing left to plan today.')
        else if (_suggestion == null)
          ..._questions(context)
        else
          ..._result(context, _suggestion!),
        ..._week(context),
      ],
    );
  }

  List<Widget> _questions(BuildContext context) => [
        Text('How much time do you have?', style: _ink(context)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in const [10, 20, 30, 45, 60, 90])
            ChoiceChip(
              label: Text('$m min'),
              selected: _available == m,
              onSelected: (_) => setState(() => _available = m),
            ),
        ]),
        const SizedBox(height: 20),
        Text('What matters most? Tap the star in order.', style: _ink(context)),
        for (final h in _pending) _taskRow(context, h),
        const SizedBox(height: 16),
        FilledButton(onPressed: _suggest, child: const Text('Suggest a plan')),
      ];

  Widget _taskRow(BuildContext context, Habit h) {
    final rank = _priority.indexOf(h.id);
    final minutes = _minutesFor(h);
    return ClassCard(
      child: Row(children: [
        IconButton(
          tooltip: 'Matters most',
          icon: Icon(
              rank >= 0 ? Icons.star_rounded : Icons.star_border_rounded,
              color: rank >= 0 ? AppColors.pinkLight : null),
          onPressed: () => setState(() =>
              rank >= 0 ? _priority.removeAt(rank) : _priority.add(h.id)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(h.title, style: _ink(context)),
              ClassNote(rank >= 0
                  ? 'Priority ${rank + 1} · about $minutes min'
                  : 'About $minutes min'),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Takes less time',
          icon: const Icon(Icons.remove_circle_outline_rounded),
          onPressed: minutes > 5
              ? () => setState(() => _minutes[h.id] = minutes - 5)
              : null,
        ),
        IconButton(
          tooltip: 'Takes more time',
          icon: const Icon(Icons.add_circle_outline_rounded),
          onPressed: minutes < 240
              ? () => setState(() => _minutes[h.id] = minutes + 5)
              : null,
        ),
      ]),
    );
  }

  String _shortText(ReplanItem i) => i.shortAmount == null
      ? 'Do ${i.shortMinutes} min'
      : 'Do ${i.shortAmount} ${i.task.unit ?? ''} (${i.shortMinutes} min)';

  List<Widget> _result(BuildContext context, List<ReplanItem> items) {
    final total = items.fold(0, (s, i) => s + i.minutes);
    return [
      Text('Planned $total of $_available min', style: _ink(context)),
      const ClassNote('This is a suggestion. Change anything you like.'),
      for (final i in items)
        ClassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(i.task.title, style: _ink(context)),
              ClassNote(switch (i.choice) {
                ReplanChoice.keep => 'Full session, ${i.task.minutes} min',
                ReplanChoice.shorten => _shortText(i),
                ReplanChoice.move => 'Not today. It stays in your week.',
              }),
              const SizedBox(height: 8),
              SegmentedButton<ReplanChoice>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(
                      value: ReplanChoice.keep, label: Text('Keep')),
                  ButtonSegment(
                      value: ReplanChoice.shorten,
                      label: const Text('Shorten'),
                      enabled: i.canShorten),
                  const ButtonSegment(
                      value: ReplanChoice.move, label: Text('Move')),
                ],
                selected: {i.choice},
                onSelectionChanged: (s) =>
                    setState(() => i.choice = s.first),
              ),
            ],
          ),
        ),
      const SizedBox(height: 16),
      FilledButton(onPressed: _save, child: const Text('Use this plan')),
      TextButton(
          onPressed: () => setState(() => _suggestion = null),
          child: const Text('Back')),
    ];
  }

  List<Widget> _savedPlan(BuildContext context) => [
        Text('Your plan for today', style: _ink(context)),
        for (final i in _saved)
          ClassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(i['title'] as String? ?? '', style: _ink(context)),
                ClassNote(switch (i['choice']) {
                  'keep' => 'Keep · ${i['minutes']} min',
                  'shorten' => i['amount'] == null
                      ? 'Shorter · ${i['minutes']} min'
                      : 'Shorter · ${i['amount']} ${i['unit'] ?? ''}',
                  _ => 'Moved to later this week',
                }),
              ],
            ),
          ),
        const ClassNote('Only what you log counts.'),
        TextButton(onPressed: _change, child: const Text('Change plan')),
      ];

  List<Widget> _week(BuildContext context) {
    final sunday =
        PreferencesService.instance.weekStart == WeekStart.sunday;
    final rows = <Widget>[];
    for (final h in _all) {
      final w = weekProgress(
          h, _repo?.getLast30Days(h.id) ?? const [], _today,
          weekStartsSunday: sunday);
      if (w == null) continue;
      final spread = w.remaining == 0
          ? 'Weekly target reached'
          : w.sessionsLeft == 0
              ? '${w.remaining} ${w.unit} left, no sessions left this week'
              : w.unit == 'days'
                  ? '${w.sessionsLeft} chances left this week'
                  : 'About ${w.perSession} ${w.unit} in each of '
                      '${w.sessionsLeft} sessions left';
      rows.add(ClassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(h.title, style: _ink(context)),
            ClassNote('${w.logged} of ${w.target} ${w.unit} this week'),
            ClassNote(spread),
          ],
        ),
      ));
    }
    return rows.isEmpty ? [] : [const ClassHeading('This week'), ...rows];
  }
}
