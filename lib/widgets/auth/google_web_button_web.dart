import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart' as web;

/// Google's own button. On the web it is the only way to get an ID token:
/// `GoogleSignIn.signIn()` returns just an access token there.
Widget googleWebButton() => web.renderButton(
      configuration: web.GSIButtonConfiguration(
        size: web.GSIButtonSize.large,
        text: web.GSIButtonText.continueWith,
        shape: web.GSIButtonShape.pill,
        minimumWidth: 360,
      ),
    );
