import 'package:url_launcher/url_launcher.dart';

/// Opens a web page over the app, in Safari's in-app view on iPhone, so the
/// user comes straight back when they close it. Resolves to false when the
/// page couldn't be opened.
typedef ExternalLinkOpener = Future<bool> Function(Uri uri);

class ExternalLinks {
  const ExternalLinks._();

  /// Swapped out in tests so they don't try to open a real browser.
  static ExternalLinkOpener opener = _openInAppBrowser;

  static Future<bool> open(Uri uri) async {
    try {
      return await opener(uri);
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _openInAppBrowser(Uri uri) {
    return launchUrl(uri, mode: LaunchMode.inAppBrowserView);
  }
}
