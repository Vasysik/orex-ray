import 'package:flutter_test/flutter_test.dart';
import 'package:orex_ray/core/app_version.dart';
import 'package:orex_ray/core/update/orexray_updates.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('automatic offers can be disabled across launches', () async {
    SharedPreferences.setMockInitialValues({});
    final release = OrexRayRelease(
      version: '0.7.1',
      build: 14,
      assetName: 'test.apk',
      assetUri: Uri.parse('https://example.test/test.apk'),
      assetBytes: 1,
      checksumUri: Uri.parse('https://example.test/SHA256SUMS.txt'),
      notes: '',
      htmlUri: Uri.parse('https://example.test/release'),
    );
    final updates = await OrexRayUpdates.create(OrexAppVersion.fallback);
    addTearDown(updates.dispose);
    expect(updates.automaticOffersEnabled, isTrue);

    await updates.setAutomaticOffersEnabled(false);
    updates.available = release;
    expect(updates.showBanner, isFalse);

    final reopened = await OrexRayUpdates.create(OrexAppVersion.fallback);
    addTearDown(reopened.dispose);
    expect(reopened.automaticOffersEnabled, isFalse);
    await reopened.checkAutomatically();
    expect(reopened.state, OrexRayUpdateState.idle);
    reopened.available = release;
    expect(reopened.showBanner, isFalse);
    await reopened.setAutomaticOffersEnabled(true);
    expect(reopened.showBanner, isTrue);
    await reopened.dismiss();
    expect(reopened.showBanner, isFalse);
  });

  test('versions compare numerically, not lexicographically', () {
    expect(
        OrexRayRelease.compareVersions('0.7.0+12', '0.6.8+11'), greaterThan(0));
    expect(OrexRayRelease.compareVersions('0.7.0+12', '0.7.0+12'), 0);
    expect(OrexRayRelease.compareVersions('0.7.0+2', '0.7.0+12'), lessThan(0));
    expect(OrexRayRelease.compareVersions('bad', '0.7.0+12'), isNull);
    expect(OrexRayRelease.shouldOffer('0.7.0+12', '0.7.0+12'), isFalse);
    expect(OrexRayRelease.shouldOffer('0.7.0+12', '0.7.0+12', allowSame: true),
        isTrue);
    expect(OrexRayRelease.shouldOffer('0.6.8+11', '0.7.0+12', allowSame: true),
        isFalse);
  });

  test('parses official GitHub asset names only with checksums', () {
    Map<String, dynamic> fixture(
      String asset, {
      String host = 'github.com',
      String tag = '0.7.0+12',
      bool draft = false,
      bool prerelease = false,
    }) =>
        {
          'tag_name': tag,
          'draft': draft,
          'prerelease': prerelease,
          'body': 'Описание релиза',
          'assets': [
            {
              'name': asset,
              'size': 42000,
              'browser_download_url':
                  'https://$host/Vasysik/orex-ray/releases/download/${Uri.encodeComponent(tag)}/$asset'
            },
            {
              'name': 'SHA256SUMS.txt',
              'size': 300,
              'browser_download_url':
                  'https://github.com/Vasysik/orex-ray/releases/download/${Uri.encodeComponent(tag)}/SHA256SUMS.txt'
            },
          ],
        };
    const name = 'OrexRay-0.7.0+12-arm64-v8a.apk';
    final r = OrexRayRelease.parse(fixture(name), 'arm64-v8a.apk');
    expect(r?.tag, '0.7.0+12');
    expect(r?.assetName, name);
    expect(
        OrexRayRelease.parse(
            fixture(name, host: 'evil.example'), 'arm64-v8a.apk'),
        isNull);
    expect(OrexRayRelease.parse(fixture('wrong.apk'), 'arm64-v8a.apk'), isNull);
    expect(OrexRayRelease.parse(fixture(name, draft: true), 'arm64-v8a.apk'),
        isNull);
    expect(
        OrexRayRelease.parse(fixture(name, prerelease: true), 'arm64-v8a.apk'),
        isNull);
    expect(
      OrexRayRelease.parse(
        fixture('OrexRay-0.7.1-rc.1-arm64-v8a.apk', tag: '0.7.1-rc.1'),
        'arm64-v8a.apk',
      ),
      isNull,
    );
  });
}
