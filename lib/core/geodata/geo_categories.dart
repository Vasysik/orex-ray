import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

/// GeoIPList and GeoSiteList both store repeated length-delimited entries
/// (field 1) starting with a country code / category name (also field 1).
/// This is only an index for suggestions. Unusual encodings remain usable
/// via manual input and Xray is still responsible for parsing the lists.
Future<List<String>> readGeoCategories(File file) =>
    Isolate.run(() => _readHeaders(file));

List<String> _readHeaders(File file) {
  const invalid = FormatException('Unsupported GeoData index');
  final input = file.openSync();
  try {
    final length = input.lengthSync();
    if (length == 0 || length > 256 * 1024 * 1024) throw invalid;
    final names = <String>{};
    var offset = 0;
    var count = 0;
    while (offset < length) {
      if (++count > 50000) throw invalid;
      input.setPositionSync(offset);
      final header = input.readSync(144);
      var cursor = 0;
      int readByte() {
        if (cursor >= header.length) throw invalid;
        return header[cursor++];
      }

      int readLength() {
        var result = 0;
        for (var shift = 0; shift <= 28; shift += 7) {
          final byte = readByte();
          result |= (byte & 0x7f) << shift;
          if (byte < 128) return result;
        }
        throw invalid;
      }

      if (readByte() != 10) throw invalid;
      final size = readLength();
      final end = offset + cursor + size;
      if (end > length || readByte() != 10) throw invalid;
      final nameBytes = readLength();
      if (nameBytes == 0 ||
          nameBytes > 128 ||
          offset + cursor + nameBytes > end ||
          cursor + nameBytes > header.length) {
        throw invalid;
      }
      final name = ascii.decode(header.sublist(cursor, cursor + nameBytes));
      names.add(name.toLowerCase());
      offset = end;
    }
    return names.toList()..sort();
  } finally {
    input.closeSync();
  }
}
