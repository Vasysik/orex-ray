import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as image;

void main() {
  final root = File.fromUri(Platform.script).parent.parent.path;
  for (final id in ['noir', 'cabbage', 'hardcore', 'hacker']) {
    final preset = jsonDecode(
      File('$root/assets/themes/presets/$id.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final uri = UriData.parse(preset['mascot'] as String);
    final mascot = image.decodeImage(uri.contentAsBytes());
    if (mascot == null || mascot.width != mascot.height) {
      throw FormatException('Expected square mascot artwork for $id');
    }
    final icon = image.copyResize(
      mascot,
      width: 192,
      height: 192,
      interpolation: image.Interpolation.average,
    );
    final file = File(
      '$root/android/app/src/main/res/drawable-nodpi/orex_icon_$id.png',
    );
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(image.encodePng(icon));
  }
}
