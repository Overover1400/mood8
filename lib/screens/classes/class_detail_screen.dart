import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/class_service.dart';
import '../../services/export_downloader.dart';
import '../../theme/app_theme.dart';
import 'assignment_form_screen.dart';
import 'class_report_screen.dart';
import 'class_widgets.dart';
import 'roster_import.dart';

/// One class: the teacher manages assignments, a learner logs work.
class ClassDetailScreen extends StatefulWidget {
  const ClassDetailScreen({super.key, required this.classId});

  final int classId;

  @override
  State<ClassDetailScreen> createState() => _ClassDetailScreenState();
}

class _ClassDetailScreenState extends State<ClassDetailScreen> {
  ClassDetail? _detail;
  String? _error;
  bool _busy = false;
  Map<int, int> _pending = const {};

  int get _id => widget.classId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await ClassService().detail(_id);
      final pending = await ClassService().pending();
      if (!mounted) return;
      setState(() {
        _pending = pending;
        _detail = d;
        _error = null;
      });
    } on ClassError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// One server change at a time, then reload.
  Future<void> _change(Future<void> Function() call) async {
    if (_busy) return;
    _busy = true;
    await runClassAction(context, call);
    _busy = false;
    if (mounted) await _load();
  }

  Future<void> _closeClass({required bool teacher}) async {
    final ok = await confirm(
      context,
      title: teacher ? 'Delete this class?' : 'Leave this class?',
      message: teacher
          ? 'All assignments and learner records in it are deleted.'
          : 'Your records for this class are deleted.',
      action: teacher ? 'Delete' : 'Leave',
    );
    if (!ok || !mounted) return;
    final navigator = Navigator.of(context);
    await runClassAction(context, () async {
      teacher
          ? await ClassService().deleteClass(_id)
          : await ClassService().leave(_id);
      navigator.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    return ClassScaffold(
      title: d?.summary.name ?? 'Class',
      onRefresh: _load,
      actions: [
        if (d != null)
          IconButton(
            tooltip: d.summary.isTeacher ? 'Delete class' : 'Leave class',
            icon: Icon(
                d.summary.isTeacher
                    ? Icons.delete_outline_rounded
                    : Icons.logout_rounded,
                color: BrandColors.inkSoft(context)),
            onPressed: () => _closeClass(teacher: d.summary.isTeacher),
          ),
      ],
      children: d == null
          ? [if (_error == null) const ClassSpinner() else ClassNote(_error!)]
          : d.summary.isTeacher
              ? _teacher(context, d)
              : _learner(context, d),
    );
  }

  TextStyle _title(BuildContext c) => TextStyle(
      color: BrandColors.ink(c), fontSize: 16, fontWeight: FontWeight.w700);

  // ── Teacher ───────────────────────────────────────────────────────

  List<Widget> _teacher(BuildContext context, ClassDetail d) {
    final code = d.summary.joinCode ?? '';
    return [
      ClassCard(
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ClassNote('Class code'),
                SelectableText(code,
                    style: TextStyle(
                        color: BrandColors.ink(context),
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 3)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy code',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
          ),
          IconButton(
            tooltip: 'Share invite link',
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: () => Share.share(
                'Join my class "${d.summary.name}" on Mood8:\n'
                '${d.summary.joinUrl}\nClass code: $code'),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        icon: const Icon(Icons.add_rounded),
        label: const Text('New assignment'),
        onPressed: () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => AssignmentFormScreen(classId: _id)));
          _load();
        },
      ),
      if (d.assignments.isNotEmpty) const ClassHeading('Assignments'),
      for (final a in d.assignments)
        ClassCard(
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) =>
                  ClassReportScreen(classId: _id, assignment: a))),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.title, style: _title(context)),
                  const SizedBox(height: 4),
                  ClassNote(
                      '${a.target} ${a.unit} · due ${formatDue(a.dueAt)}'),
                  const ClassNote('Tap to see the report'),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Delete assignment',
              icon: Icon(Icons.delete_outline_rounded,
                  color: BrandColors.inkDim(context)),
              onPressed: () async {
                final ok = await confirm(context,
                    title: 'Delete "${a.title}"?',
                    message: 'Its learner records are deleted too.',
                    action: 'Delete');
                if (ok) {
                  _change(() => ClassService().deleteAssignment(_id, a.id));
                }
              },
            ),
          ]),
        ),
      const ClassHeading('Class list and records'),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.upload_file_rounded),
          label: const Text('Import CSV list'),
          onPressed: () async {
            await importClassList(context, _id);
            if (mounted) _load();
          },
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.download_rounded),
          label: const Text('Export records'),
          onPressed: () => _export(_id, 'mood8-class-$_id.csv'),
        ),
      ]),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('Weekly email',
            style: TextStyle(color: BrandColors.ink(context))),
        subtitle: const ClassNote(
            'Every Monday: who finished and who may need help.'),
        value: d.summary.digestEnabled,
        onChanged: (v) => _change(() => ClassService().setDigest(_id, v)),
      ),
      if (d.notJoined.isNotEmpty) ...[
        ClassHeading('Not joined yet (${d.notJoined.length})'),
        for (final n in d.notJoined)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(n.name,
                style: TextStyle(color: BrandColors.inkSoft(context))),
            trailing: IconButton(
              tooltip: 'Remove from list',
              icon: Icon(Icons.close_rounded,
                  color: BrandColors.inkDim(context)),
              onPressed: () => _change(
                  () => ClassService().removeInvitee(_id, n.id)),
            ),
          ),
      ],
      ClassHeading('Learners (${d.members.length})'),
      if (d.members.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: ClassNote('Share the code so learners can join.'),
        ),
      for (final m in d.members)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(m.name,
              style: TextStyle(color: BrandColors.ink(context))),
          trailing: IconButton(
            tooltip: 'Remove learner',
            icon: Icon(Icons.person_remove_outlined,
                color: BrandColors.inkDim(context)),
            onPressed: () async {
              final ok = await confirm(context,
                  title: 'Remove ${m.name}?',
                  message: 'Their records for this class are deleted.',
                  action: 'Remove');
              if (ok) {
                _change(() => ClassService().removeMember(_id, m.userId));
              }
            },
          ),
        ),
    ];
  }

  // ── Learner ───────────────────────────────────────────────────────

  Future<void> _export(int? classId, String filename) =>
      runClassAction(context, () async {
        await ExportDownloader().downloadBytes(
          bytes: await ClassService().recordsCsv(classId),
          filename: filename,
          mimeType: 'text/csv',
        );
      });

  List<Widget> _learner(BuildContext context, ClassDetail d) => [
        if (d.offline)
          const ClassNote('You are offline. You can still log work.'),
        ClassNote('Teacher: ${d.summary.teacherName}. Your teacher sees what '
            'you log here. Coach chats stay private.'),
        if (d.assignments.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: ClassNote('No assignments yet.'),
          ),
        for (final a in d.assignments)
          if (a.mine != null) _learnerCard(context, a, a.mine!),
        const SizedBox(height: 16),
        TextButton.icon(
          icon: const Icon(Icons.download_rounded),
          label: const Text('Export my practice records'),
          onPressed: () => _export(null, 'mood8-my-practice.csv'),
        ),
      ];

  Widget _learnerCard(
      BuildContext context, ClassAssignment a, ClassProgress p) {
    final waiting = _pending[a.id] ?? 0;
    final left = p.stillDue > waiting ? p.stillDue - waiting : 0;
    final spread = spreadOver(left, a.dueAt);
    final short = a.shortTarget == null
        ? null
        : (a.shortTarget! < left ? a.shortTarget! : left);
    return ClassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(a.title, style: _title(context)),
          if (a.instructions.isNotEmpty) ...[
            const SizedBox(height: 4),
            ClassNote(a.instructions),
          ],
          const SizedBox(height: 10),
          LinearProgressIndicator(
              value: a.target == 0 ? 0 : (p.logged / a.target).clamp(0, 1)),
          const SizedBox(height: 8),
          ClassNote('${p.logged} of ${a.target} ${a.unit} · '
              '${p.statusLabel} · due ${formatDue(a.dueAt)}'),
          if (waiting > 0)
            ClassNote('$waiting ${a.unit} saved on this device, '
                'waiting for a connection.'),
          if (left > 0 && a.dueAt.isAfter(DateTime.now()) && spread.days > 1)
            ClassNote('Spread out: about ${spread.perDay} ${a.unit} a day '
                'for ${spread.days} days.'),
          if (p.shortSessionToday && short != null && left > 0) ...[
            const SizedBox(height: 8),
            Text(
              'Shorter session today: $short ${a.unit}.'
              '${a.shortNote.isEmpty ? '' : ' ${a.shortNote}'}\n'
              'The rest stays due ${formatDue(a.dueAt)}.',
              style: TextStyle(color: BrandColors.ink(context), height: 1.4),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (left > 0)
                FilledButton(
                  onPressed: () => _log(a, left),
                  child: const Text('Log work'),
                ),
              if (short != null && left > 0 && !p.shortSessionToday)
                OutlinedButton(
                  onPressed: () => _takeShort(a, short),
                  child: const Text('Short on time?'),
                ),
              if (p.lastLoggedAt != null &&
                  DateTime.now().difference(p.lastLoggedAt!) <
                      const Duration(hours: 1))
                TextButton(
                  onPressed: () => _change(
                      () => ClassService().undoLastLog(_id, a.id)),
                  child: const Text('Undo last entry'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _log(ClassAssignment a, int left) async {
    final text = await askText(context,
        title: 'Log work',
        label: 'How many ${a.unit}? (up to $left)',
        action: 'Log',
        number: true);
    if (text == null || !mounted) return;
    final n = int.tryParse(text);
    if (n == null || n < 1 || n > left) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Enter a whole number from 1 to $left.')));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    await _change(() async {
      if (!await ClassService().logWork(_id, a.id, n)) {
        messenger.showSnackBar(const SnackBar(
            content: Text('Saved. It will be sent when you are online.')));
      }
    });
  }

  Future<void> _takeShort(ClassAssignment a, int short) async {
    final ok = await confirm(
      context,
      title: 'A shorter session today',
      message: 'Do $short ${a.unit} today.'
          '${a.shortNote.isEmpty ? '' : ' ${a.shortNote}'}\n\n'
          'This logs nothing by itself. The rest stays due '
          '${formatDue(a.dueAt)}, and your teacher sees that you chose a '
          'shorter session.',
      action: 'Take it',
    );
    if (ok) await _change(() => ClassService().takeShortSession(_id, a.id));
  }
}
