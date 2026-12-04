import 'package:flutter/material.dart';

import '../../services/class_service.dart';
import 'class_widgets.dart';

/// Teacher form for a new assignment. Target and due date are fixed once
/// saved, so the report always measures against what was set.
class AssignmentFormScreen extends StatefulWidget {
  const AssignmentFormScreen({super.key, required this.classId});

  final int classId;

  @override
  State<AssignmentFormScreen> createState() => _AssignmentFormScreenState();
}

class _AssignmentFormScreenState extends State<AssignmentFormScreen> {
  final _title = TextEditingController();
  final _instructions = TextEditingController();
  final _target = TextEditingController();
  final _unit = TextEditingController(text: 'questions');
  final _short = TextEditingController();
  final _shortNote = TextEditingController();
  late DateTime _due = _defaultDue();
  bool _saving = false;

  static DateTime _defaultDue() {
    final d = DateTime.now().add(const Duration(days: 7));
    return DateTime(d.year, d.month, d.day, 20);
  }

  @override
  void dispose() {
    for (final c in [_title, _instructions, _target, _unit, _short, _shortNote]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(_due));
    if (time == null || !mounted) return;
    setState(() => _due =
        DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  String? _problem(int? target, int? short) {
    if (_title.text.trim().isEmpty) return 'Add a title.';
    if (target == null || target < 1) return 'Add a target number.';
    if (_unit.text.trim().isEmpty) return 'Say what the number counts.';
    if (_short.text.trim().isNotEmpty &&
        (short == null || short < 1 || short >= target)) {
      return 'The shorter session must be smaller than the target.';
    }
    if (!_due.isAfter(DateTime.now())) return 'Pick a due time in the future.';
    return null;
  }

  Future<void> _save() async {
    final target = int.tryParse(_target.text.trim());
    final short = int.tryParse(_short.text.trim());
    final problem = _problem(target, short);
    if (problem != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    await runClassAction(context, () async {
      await ClassService().createAssignment(
        widget.classId,
        title: _title.text.trim(),
        instructions: _instructions.text.trim(),
        target: target!,
        unit: _unit.text.trim(),
        shortTarget: short,
        shortNote: _shortNote.text.trim(),
        dueAt: _due,
      );
      navigator.pop();
    });
    if (mounted) setState(() => _saving = false);
  }

  Widget _field(TextEditingController c, String label,
          {bool number = false, int lines = 1, int? max}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          maxLines: lines,
          maxLength: max,
          keyboardType: number ? TextInputType.number : null,
          decoration: InputDecoration(
              labelText: label,
              counterText: '',
              border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ClassScaffold(
      title: 'New assignment',
      onRefresh: () async {},
      children: [
        _field(_title, 'Title', max: 120),
        _field(_instructions, 'Instructions (optional)', lines: 3, max: 2000),
        Row(children: [
          Expanded(child: _field(_target, 'Target', number: true)),
          const SizedBox(width: 12),
          Expanded(child: _field(_unit, 'Unit', max: 24)),
        ]),
        _field(_short, 'Shorter session size (empty = half)', number: true),
        _field(_shortNote, 'What to do when short on time (optional)',
            max: 300),
        OutlinedButton.icon(
          icon: const Icon(Icons.event_rounded),
          label: Text('Due ${formatDue(_due)}'),
          onPressed: _pickDue,
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save assignment'),
        ),
      ],
    );
  }
}
