import 'dart:convert';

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
