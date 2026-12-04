import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../services/class_service.dart';
import 'class_widgets.dart';

/// Lets the teacher pick a CSV file, or paste the list, and sends it.
Future<void> importClassList(BuildContext context, int classId) async {
  final source = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Import class list'),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text('CSV with columns: name, email.\nNo one gets a message. '
              'You will see who has not joined yet.'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'file'),
          child: const Text('Choose a CSV file'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, 'paste'),
          child: const Text('Paste the list'),
        ),
      ],
    ),
  );
  if (source == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);

  String? csv;
  if (source == 'file') {
    try {
      final file = await openFile(acceptedTypeGroups: const [
        XTypeGroup(
          label: 'CSV',
          extensions: ['csv', 'txt'],
          mimeTypes: ['text/csv', 'text/comma-separated-values', 'text/plain'],
          uniformTypeIdentifiers: [
            'public.comma-separated-values-text',
            'public.plain-text',
          ],
        ),
      ]);
      if (file == null) return;
      csv = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    } catch (e) {
      debugPrint('importClassList: $e');
      messenger.showSnackBar(const SnackBar(
          content: Text('Couldn\'t open the file. Paste the list instead.')));
      return;
    }
  } else {
    csv = await showDialog<String>(
      context: context,
      builder: (ctx) {
        var text = '';
        return AlertDialog(
          title: const Text('Paste the list'),
          content: TextField(
            autofocus: true,
            minLines: 5,
            maxLines: 10,
            decoration: const InputDecoration(
                hintText: 'name,email', border: OutlineInputBorder()),
            onChanged: (v) => text = v,
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, text),
                child: const Text('Import')),
          ],
        );
      },
    );
  }
  if (csv == null || csv.trim().isEmpty || !context.mounted) return;
  await runClassAction(context, () async {
    final r = await ClassService().importRoster(classId, csv!);
    messenger.showSnackBar(SnackBar(
        content: Text('Added ${r.added}. Already listed ${r.alreadyListed}. '
            'Skipped ${r.skipped}.')));
  });
}
