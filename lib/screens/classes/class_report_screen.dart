import 'package:flutter/material.dart';

import '../../services/class_service.dart';
import '../../theme/app_theme.dart';
import 'class_widgets.dart';

/// The teacher's view of one assignment: what each learner logged, what was
/// picked up later and what is still due. Nothing else about them.
class ClassReportScreen extends StatefulWidget {
  const ClassReportScreen({
    super.key,
    required this.classId,
    required this.assignment,
  });

  final int classId;
  final ClassAssignment assignment;

  @override
  State<ClassReportScreen> createState() => _ClassReportScreenState();
}

class _ClassReportScreenState extends State<ClassReportScreen> {
  ClassReport? _report;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await ClassService()
          .report(widget.classId, widget.assignment.id);
      if (!mounted) return;
      setState(() {
        _report = r;
        _error = null;
      });
    } on ClassError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _followUp(ClassReportRow row, bool done) async {
    await runClassAction(
        context,
        () => ClassService().setFollowedUp(
            widget.classId, widget.assignment.id, row.userId, done));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.assignment;
    final r = _report;
    return ClassScaffold(
      title: 'Report',
      onRefresh: _load,
      children: [
        Text(a.title,
            style: TextStyle(
                color: BrandColors.ink(context),
                fontSize: 20,
                fontWeight: FontWeight.w800)),
        ClassNote('${a.target} ${a.unit} · due ${formatDue(a.dueAt)}'),
        if (r == null)
          if (_error == null) const ClassSpinner() else ClassNote(_error!)
        else ...[
          ClassCard(
            child: ClassNote('${r.done} of ${r.learners} done · '
                '${r.notStarted} with nothing logged · '
                '${r.usedShortSession} used a shorter session · '
                '${r.needsFollowUp} may need help'),
          ),
          for (final row in r.rows) _row(context, a, row),
          if (r.notJoined.isNotEmpty) ...[
            const SizedBox(height: 12),
            ClassNote('Not joined yet: ${r.notJoined.join(', ')}'),
          ],
          const SizedBox(height: 16),
          const ClassNote('Only class work is shown. Habits, mood and coach '
              'chats are private. Amounts are what learners logged '
              'themselves.'),
        ],
      ],
    );
  }

  Widget _row(BuildContext context, ClassAssignment a, ClassReportRow row) {
    final p = row.progress;
    final extra = [
      if (p.shortSessions > 0) 'Shorter sessions: ${p.shortSessions}',
      if (p.pickedUpLater > 0) 'Picked up later: ${p.pickedUpLater}',
      if (p.loggedAfterDeadline > 0)
        'After deadline: ${p.loggedAfterDeadline}',
      if (p.lastLoggedAt != null) 'Last entry: ${formatDue(p.lastLoggedAt!)}',
    ];
    return ClassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(row.name,
                  style: TextStyle(
                      color: BrandColors.ink(context),
                      fontWeight: FontWeight.w700)),
            ),
            ClassNote(p.statusLabel),
          ]),
          const SizedBox(height: 6),
          Text('Logged ${p.logged} · Still due ${p.stillDue} ${a.unit}',
              style: TextStyle(color: BrandColors.inkSoft(context))),
          for (final line in extra) ClassNote(line),
          for (final flag in row.flags)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Icon(Icons.flag_rounded,
                    size: 14, color: AppColors.pinkLight),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(flag,
                      style: TextStyle(color: BrandColors.ink(context))),
                ),
              ]),
            ),
          if (row.followedUpAt != null)
            TextButton.icon(
              icon: const Icon(Icons.check_rounded),
              label: Text(
                  'Followed up ${formatDue(row.followedUpAt!)} (undo)'),
              onPressed: () => _followUp(row, false),
            )
          else if (row.flags.isNotEmpty)
            TextButton(
              onPressed: () => _followUp(row, true),
              child: const Text('Mark as followed up'),
            ),
        ],
      ),
    );
  }
}
