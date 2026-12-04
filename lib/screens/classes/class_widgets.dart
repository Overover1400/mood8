import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/class_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/responsive_container.dart';

String formatDue(DateTime d) => DateFormat('EEE d MMM, HH:mm').format(d);

class ClassScaffold extends StatelessWidget {
  const ClassScaffold({
    super.key,
    required this.title,
    required this.children,
    required this.onRefresh,
    this.actions,
  });

  final String title;
  final List<Widget> children;
  final Future<void> Function() onRefresh;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrandColors.bgDeep(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              color: BrandColors.inkSoft(context), size: 18),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(title, style: Theme.of(context).textTheme.headlineSmall),
        actions: actions,
      ),
      body: SafeArea(
        child: ResponsiveContainer(
          maxWidth: 640,
          child: RefreshIndicator(
            onRefresh: onRefresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class ClassCard extends StatelessWidget {
  const ClassCard({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Material(
          color: BrandColors.bgCard(context),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ),
      );
}

class ClassHeading extends StatelessWidget {
  const ClassHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Text(text,
            style: TextStyle(
                color: BrandColors.inkSoft(context),
                fontSize: 14,
                fontWeight: FontWeight.w800)),
      );
}

class ClassNote extends StatelessWidget {
  const ClassNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(color: BrandColors.inkDim(context), height: 1.4));
}

class ClassSpinner extends StatelessWidget {
  const ClassSpinner({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(top: 80),
        child: Center(child: CircularProgressIndicator()),
      );
}

/// Runs a server call and shows its error message, if any.
Future<void> runClassAction(
    BuildContext context, Future<void> Function() action) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
  } on ClassError catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

Future<bool> confirm(BuildContext context,
    {required String title,
    required String message,
    required String action}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ),
  );
  return ok ?? false;
}

/// One-field dialog. Returns the trimmed text, or null when cancelled/empty.
Future<String?> askText(BuildContext context,
    {required String title,
    required String label,
    required String action,
    bool number = false,
    String? help}) async {
  var value = '';
  final out = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (help != null) Text(help),
          TextField(
            autofocus: true,
            keyboardType: number ? TextInputType.number : TextInputType.text,
            decoration: InputDecoration(labelText: label),
            onChanged: (v) => value = v,
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, value), child: Text(action)),
      ],
    ),
  );
  final trimmed = out?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}
