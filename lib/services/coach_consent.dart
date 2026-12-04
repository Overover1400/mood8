import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'database_service.dart';
import 'preferences_service.dart';

/// Whether this learner switched the AI coach on.
///
/// People who already talked to the coach keep it. Everyone else starts with
/// it off and nothing is sent to a model until they turn it on.
bool coachEnabled() {
  final stored = PreferencesService.instance.coachEnabledStored;
  if (stored != null) return stored;
  try {
    final db = DatabaseService.instance;
    final used = db.chatBox.isNotEmpty || db.reflectionBox.isNotEmpty;
    if (used) {
      // ignore: discarded_futures
      PreferencesService.instance.setCoachEnabled(true);
    }
    return used;
  } catch (_) {
    return false;
  }
}

/// Call before anything is sent to a model from outside the coach tab.
/// True when AI features are already on, or the learner turns them on now.
Future<bool> ensureAiConsent(BuildContext context) async {
  if (coachEnabled()) return true;
  final allowed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Turn on AI features?'),
      content: const Text(
        'To write this, Mood8 sends your data to OpenAI: your messages, or '
        'the habits, mood and patterns the summary is about. You can switch '
        'this off in Settings > AI Coach.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Allow'),
        ),
      ],
    ),
  );
  if (allowed != true) return false;
  await PreferencesService.instance.setCoachEnabled(true);
  return true;
}

/// True when the server has an EU-hosted model configured.
Future<bool> euCoachAvailable({http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final res = await c
        .get(Uri.parse('https://mood8.app/api/coach/options'))
        .timeout(const Duration(seconds: 8));
    return res.statusCode == 200 &&
        (jsonDecode(res.body) as Map)['eu_available'] == true;
  } catch (_) {
    return false;
  } finally {
    if (client == null) c.close();
  }
}
