import 'package:flutter/material.dart';

import '../services/challenge_service.dart';

/// Asks first, then blocks. True when the block was saved.
Future<bool> confirmAndBlock(
  BuildContext context, {
  required int userId,
  required String name,
}) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Block $name?'),
      content: const Text(
        "You won't see each other's comments, profiles or habits, and "
        "you can't follow or invite each other. You can undo this in "
        'Settings.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Block'),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ChallengeService().block(userId);
    messenger.showSnackBar(SnackBar(content: Text('$name is blocked.')));
    return true;
  } catch (e) {
    messenger.showSnackBar(SnackBar(
        content: Text(e is ChallengeError ? e.message : 'Could not block.')));
    return false;
  }
}
