import 'package:flutter_test/flutter_test.dart';
import 'package:orex_ray/core/app_version.dart';

void main() {
  const sha = '0123456789abcdef0123456789abcdef01234567';

  test('links the short revision to the full GitHub commit', () {
    const version =
        OrexAppVersion(version: '0.7.1', buildNumber: '14', buildRevision: sha);
    expect(version.shortRevision, '0123456');
    expect(version.commitUrl.toString(),
        'https://github.com/Vasysik/orex-ray/commit/$sha');
    expect(version.diagnosticLabel, 'OrexRay 0.7.1+14 ($sha)');
  });

  test('shows a dirty checkout suffix without adding it to the commit URL', () {
    const version = OrexAppVersion(
      version: '0.7.1',
      buildNumber: '14',
      buildRevision: '$sha-dirty',
    );
    expect(version.shortRevision, '0123456-dirty');
    expect(version.commitUrl?.pathSegments.last, sha);
    expect(version.diagnosticLabel, 'OrexRay 0.7.1+14 ($sha-dirty)');
  });

  test('omits absent or invalid revision metadata', () {
    for (final revision in ['', 'not-a-commit', '$sha/another-path']) {
      final version = OrexAppVersion(
        version: '0.7.1',
        buildNumber: '14',
        buildRevision: revision,
      );
      expect(version.shortRevision, isNull);
      expect(version.commitUrl, isNull);
      expect(version.diagnosticLabel, 'OrexRay 0.7.1+14');
    }
  });

  group('OrexAppVersion.displayBuildNumberFromPlatform', () {
    test('extracts the logical build from Flutter split-per-ABI codes', () {
      expect(OrexAppVersion.displayBuildNumberFromPlatform('1003'), '3');
      expect(OrexAppVersion.displayBuildNumberFromPlatform('2003'), '3');
      expect(OrexAppVersion.displayBuildNumberFromPlatform('4001'), '1');
    });

    test('keeps ordinary and unknown build numbers unchanged', () {
      expect(OrexAppVersion.displayBuildNumberFromPlatform('3'), '3');
      expect(OrexAppVersion.displayBuildNumberFromPlatform('1000'), '1000');
      expect(OrexAppVersion.displayBuildNumberFromPlatform('5003'), '5003');
      expect(OrexAppVersion.displayBuildNumberFromPlatform('dev'), 'dev');
    });

    test('trims platform values before displaying them', () {
      expect(OrexAppVersion.displayBuildNumberFromPlatform(' 2003 '), '3');
    });
  });
}
