import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../services/class_service.dart';
import '../../theme/app_theme.dart';
import '../auth/register_screen.dart';
import 'class_detail_screen.dart';
import 'class_widgets.dart';

/// The classes a user teaches and the ones they learn in.
///
/// [joinCode] comes from a class invite link: the join confirmation opens
/// straight away. Nobody is added without accepting it.
class ClassesScreen extends StatefulWidget {
  const ClassesScreen({super.key, this.joinCode});

  final String? joinCode;

  @override
  State<ClassesScreen> createState() => _ClassesScreenState();
}

class _ClassesScreenState extends State<ClassesScreen> {
  List<ClassSummary> _teaching = const [];
  List<ClassSummary> _learning = const [];
  bool _loading = true;
  String? _error;

  bool get _isGuest => AuthService().currentUser?.isGuest ?? true;

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      final code = widget.joinCode;
      if (code != null && !_isGuest && mounted) _join(code);
    });
  }

  Future<void> _load() async {
    if (_isGuest) {
      setState(() => _loading = false);
      return;
    }
    try {
      final r = await ClassService().mine();
      if (!mounted) return;
      setState(() {
        _teaching = r.teaching;
        _learning = r.learning;
        _error = null;
        _loading = false;
      });
    } on ClassError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _open(int classId) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ClassDetailScreen(classId: classId),
    ));
    _load();
  }

  Future<void> _create() async {
    final name = await askText(context,
        title: 'New class', label: 'Class name', action: 'Create');
    if (name == null || !mounted) return;
    await runClassAction(context, () async {
      final c = await ClassService().create(name);
      if (mounted) await _open(c.id);
    });
  }

  Future<void> _join([String? prefilled]) async {
    final code = prefilled ??
        await askText(context,
            title: 'Join a class', label: 'Class code', action: 'Next');
    if (code == null || !mounted) return;
    await runClassAction(context, () async {
      final p = await ClassService().preview(code);
      if (!mounted) return;
      if (p.alreadyMember) return _open(p.id);
      final ok = await confirm(
        context,
        title: 'Join ${p.name}?',
        message: '${p.teacherName} will see your name and what you log for '
            'this class\'s tasks, including shorter sessions you take.\n\n'
            'Your habits, mood and coach chats stay private. You can leave '
            'at any time, which deletes your class records.',
        action: 'Join class',
      );
      if (!ok) return;
      final c = await ClassService().join(code, consent: true);
      if (mounted) await _open(c.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ClassScaffold(
      title: 'Classes',
      onRefresh: _load,
      children: _loading
          ? const [ClassSpinner()]
          : _isGuest
              ? _guest(context)
              : _content(context),
    );
  }

  List<Widget> _guest(BuildContext context) => [
        const ClassNote('Create a free account to join or run a class.'),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const RegisterScreen())),
          child: const Text('Create account'),
        ),
      ];

  List<Widget> _content(BuildContext context) => [
        Row(children: [
          Expanded(
            child: FilledButton(
                onPressed: () => _join(), child: const Text('Join a class')),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton(
                onPressed: _create, child: const Text('Create a class')),
          ),
        ]),
        if (_error != null) ...[
          const SizedBox(height: 16),
          ClassNote(_error!),
        ],
        if (_learning.isNotEmpty) const ClassHeading('Learning'),
        for (final c in _learning) _tile(context, c, c.teacherName),
        if (_teaching.isNotEmpty) const ClassHeading('Teaching'),
        for (final c in _teaching)
          _tile(context, c,
              '${c.memberCount} learner${c.memberCount == 1 ? '' : 's'}'),
        if (_error == null && _teaching.isEmpty && _learning.isEmpty) ...[
          const SizedBox(height: 24),
          const ClassNote(
              'A teacher sets practice with a due date. Learners log what '
              'they finish, and can take a shorter session on a busy day.'),
        ],
      ];

  Widget _tile(BuildContext context, ClassSummary c, String subtitle) =>
      ClassCard(
        onTap: () => _open(c.id),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.name,
                    style: TextStyle(
                        color: BrandColors.ink(context),
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(subtitle,
                    style: TextStyle(color: BrandColors.inkDim(context))),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded,
              color: BrandColors.inkDim(context)),
        ]),
      );
}
