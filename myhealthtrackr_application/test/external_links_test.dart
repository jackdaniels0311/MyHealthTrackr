import 'package:flutter_test/flutter_test.dart';
import 'package:myhealthtrackr/config/app_config.dart';
import 'package:myhealthtrackr/services/external_links.dart';

void main() {
  late ExternalLinkOpener original;

  setUp(() => original = ExternalLinks.opener);
  tearDown(() => ExternalLinks.opener = original);

  test('privacy policy and support pages are on the public HTTPS site', () {
    expect(
      AppConfig.privacyPolicyUri.toString(),
      'https://jackdaniels0311.github.io/MyHealthTrackr/privacy.html',
    );
    expect(
      AppConfig.supportUri.toString(),
      'https://jackdaniels0311.github.io/MyHealthTrackr/support.html',
    );
  });

  test('open passes the page to the opener and returns its result', () async {
    Uri? opened;
    ExternalLinks.opener = (uri) async {
      opened = uri;
      return true;
    };

    expect(await ExternalLinks.open(AppConfig.supportUri), isTrue);
    expect(opened, AppConfig.supportUri);
  });

  test(
    'open returns false instead of throwing when the opener fails',
    () async {
      ExternalLinks.opener = (_) async => throw Exception('no browser');

      expect(await ExternalLinks.open(AppConfig.privacyPolicyUri), isFalse);
    },
  );
}
