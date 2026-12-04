import 'package:flutter/foundation.dart';

/// The native iPhone / iPad app. App Store rules differ from every other
/// build: no purchase screen or outside purchase link (3.1.1), no redeem
/// codes, and no third-party sign-in without Sign in with Apple (4.8).
bool get isAppStoreBuild =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
