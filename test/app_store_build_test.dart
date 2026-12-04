import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mood8/widgets/auth/or_divider.dart';

void main() {
  testWidgets('iPhone build hides the third-party sign-in divider',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await tester.pumpWidget(const MaterialApp(home: OrDivider()));
    expect(find.byType(Divider), findsNothing);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(const MaterialApp(home: OrDivider(key: Key('a'))));
    expect(find.byType(Divider), findsNWidgets(2));
    debugDefaultTargetPlatformOverride = null;
  });

  test('iPhone build has no Manage link to the payment site', () {
    final settings =
        File('lib/screens/settings_screen.dart').readAsStringSync();
    expect(settings, contains('if (!isAppStoreBuild) TextButton('));
  });
}
