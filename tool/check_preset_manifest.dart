import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

void main(List<String> arguments) {
  final assets = Directory('assets/themes/presets');
  final manifest = File('${assets.path}/manifest.json');
  final files = assets
      .listSync()
      .whereType<File>()
      .where(
          (file) => file.path.endsWith('.json') && file.path != manifest.path)
      .toList()
    ..sort(
        (a, b) => a.uri.pathSegments.last.compareTo(b.uri.pathSegments.last));
  final revisions = <String, Object>{};
  for (final file in files) {
    final name = file.uri.pathSegments.last;
    if (name == 'manifest.json') continue;
    final id = name.substring(0, name.length - '.json'.length);
    final source = file.readAsStringSync().replaceAll('\r\n', '\n');
    final data = jsonDecode(source) as Map<String, dynamic>;
    final image = data['mascot'] as String?;
    revisions[id] = {
      'revision': sha256.convert(utf8.encode(source)).toString(),
      if (image != null)
        'mascotHash':
            sha256.convert(base64Decode(image.split(',').last)).toString(),
    };
  }
  final expected = '${const JsonEncoder.withIndent('  ').convert(revisions)}\n';
  if (arguments.length == 1 && arguments.single == '--update') {
    manifest.writeAsStringSync(expected);
  } else if (arguments.isNotEmpty ||
      !manifest.existsSync() ||
      manifest.readAsStringSync().replaceAll('\r\n', '\n') != expected) {
    stderr.writeln(
      'Preset manifest is out of date. Run dart run tool/check_preset_manifest.dart --update.',
    );
    exitCode = 1;
  } else {
    stdout.writeln('${revisions.length} built-in preset revisions verified.');
  }
}
