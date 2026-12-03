import 'package:package_info_plus/package_info_plus.dart';
import '../shared/l10n/orex_l10n.dart';

class OrexAppVersion {
  const OrexAppVersion({
    required this.version,
    required this.buildNumber,
    this.buildRevision = const String.fromEnvironment('OREXRAY_BUILD_REVISION'),
  });

  static const fallback = OrexAppVersion(version: '0.0.0', buildNumber: '0');

  final String version;
  final String buildNumber;
  final String buildRevision;

  static final _revisionPattern = RegExp(r'^([0-9a-f]{40})(-dirty)?$');

  String? get fullRevision =>
      _revisionPattern.hasMatch(buildRevision) ? buildRevision : null;

  String? get shortRevision {
    final revision = fullRevision;
    if (revision == null) return null;
    return '${revision.substring(0, 7)}${revision.substring(40)}';
  }

  Uri? get commitUrl {
    final revision = fullRevision;
    if (revision == null) return null;
    return Uri.https(
      'github.com',
      '/Vasysik/orex-ray/commit/${revision.substring(0, 40)}',
    );
  }

  String get diagnosticLabel {
    final revision = fullRevision;
    return revision == null ? 'OrexRay $label' : 'OrexRay $label ($revision)';
  }

  String get label => '$version+$buildNumber';
  String get versionLine => 'Version: {}'.trf([version]);
  String get buildLine => 'Build: {}'.trf([buildNumber]);
  String get settingsSubtitle =>
      'Version {} · Build {}'.trf([version, buildNumber]);

  /// Android split-per-ABI APKs can expose a platform `versionCode` like
  /// `2003` for logical build `3` (Flutter encodes ABI in the thousands and
  /// keeps the app build in the lower three digits). For user-facing labels we
  /// show the logical app build, not the Android installer code. The real
  /// platform versionCode stays unchanged.
  static String displayBuildNumberFromPlatform(String raw) {
    final value = raw.trim();
    final code = int.tryParse(value);
    if (code == null) return value;

    final logicalBuild = code % 1000;
    final abiPrefix = code ~/ 1000;
    if (abiPrefix >= 1 && abiPrefix <= 4 && logicalBuild > 0) {
      return logicalBuild.toString();
    }
    return value;
  }

  static Future<OrexAppVersion> load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final platformVersion = info.version.trim();
      final version =
          platformVersion.isEmpty ? fallback.version : platformVersion;
      final rawBuild = info.buildNumber.trim();
      final build = rawBuild.isEmpty
          ? fallback.buildNumber
          : displayBuildNumberFromPlatform(rawBuild);
      return OrexAppVersion(version: version, buildNumber: build);
    } catch (_) {
      return fallback;
    }
  }
}
