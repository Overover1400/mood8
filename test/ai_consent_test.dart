import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every screen that asks a model to write something must ask the learner
/// first. A new caller without the check fails here.
void main() {
  test('model callers ask for consent', () {
    for (final path in [
      'lib/widgets/insight_card.dart',
      'lib/screens/insights_screen.dart',
      'lib/screens/weekly_recap_screen.dart',
    ]) {
      expect(File(path).readAsStringSync(), contains('ensureAiConsent('),
          reason: path);
    }
    final coach = File('lib/screens/coach_screen.dart').readAsStringSync();
    expect(coach, contains('if (!coachEnabled()) return const CoachOptIn();'));
    expect(coach, contains('sent to OpenAI'));
  });
}
