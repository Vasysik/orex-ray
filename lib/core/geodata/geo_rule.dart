import 'dart:convert';
import 'dart:io';

enum GeoAction { direct, proxy, block }

enum GeoField { domain, ip, protocol, localNetworks }

/// One Xray field per row. Values in a row are alternatives, different
/// fields in the same Xray rule would require all of them to match.
class GeoRule {
  GeoRule._(this.field, this.action, List<String> entries,
      {this.enabled = true, this.name = '', this.applyWithoutGeoData = false})
      : values = List.unmodifiable(entries);

  const GeoRule.localNetworks()
      : field = GeoField.localNetworks,
        action = GeoAction.direct,
        applyWithoutGeoData = false,
        enabled = true,
        name = '',
        values = const [];

  final GeoField field;
  final GeoAction action;
  final List<String> values;
  final bool enabled;
  final String name;

  // Old custom bypass lists were only active with GeoData on. Broaden
  // their scope only when the user explicitly saves them under Network.
  final bool applyWithoutGeoData;

  static const privateNetworks = [
    '10.0.0.0/8',
    '100.64.0.0/10',
    '127.0.0.0/8',
    '169.254.0.0/16',
    '172.16.0.0/12',
    '192.168.0.0/16',
    '224.0.0.0/4',
    '240.0.0.0/4',
  ];

  List<String> get entries => field == GeoField.localNetworks && values.isEmpty
      ? privateNetworks
      : values;

  /// Only shorten expressions which round-trip through the zone shortcut.
  /// Hand-written patterns with other semantics must remain verbatim.
  Iterable<String> get editorEntries => entries.map((value) {
        const prefix = r'regexp:.*\.';
        if (field != GeoField.domain ||
            !value.startsWith(prefix) ||
            !value.endsWith(r'$')) {
          return value;
        }
        final suffix = value.substring(prefix.length, value.length - 1);
        final zone = suffix == 'xn--p1ai' ? '.рф' : '.$suffix';
        return normalize(field, zone) == value ? zone : value;
      });

  GeoRule withEnabled(bool value) => GeoRule._(field, action, values,
      enabled: value, name: name, applyWithoutGeoData: applyWithoutGeoData);

  // Offer optional presets in the editor without modifying a 0.7.1 install.
  static List<GeoRule> withPresets(List<GeoRule> rules) => [
        if (!rules.any((r) => r.values.contains('bittorrent')))
          GeoRule._(GeoField.protocol, GeoAction.block, ['bittorrent'],
              enabled: false),
        if (!rules.any((r) => r.values.contains('geosite:category-ads-all')))
          GeoRule._(
              GeoField.domain, GeoAction.block, ['geosite:category-ads-all'],
              enabled: false),
        ...rules,
      ];

  static const protocols = ['bittorrent', 'http', 'tls', 'quic'];
  static final _asset = RegExp(
    r'^(geoip|geosite)[A-Za-z0-9_-]{1,80}\.dat$',
    caseSensitive: false,
  );
  static final _tag = RegExp(r'^[a-zA-Z0-9_.@!-]+$');
  static final _label =
      RegExp(r'^[a-zA-Z0-9_](?:[a-zA-Z0-9_-]{0,61}[a-zA-Z0-9_])?$');

  static GeoField? assetField(String name) {
    final match = _asset.firstMatch(name);
    if (match == null || match.end != name.length) return null;
    return match[1]!.toLowerCase() == 'geoip' ? GeoField.ip : GeoField.domain;
  }

  Iterable<String> get externalFiles =>
      values.where((v) => v.startsWith('ext:')).map((v) => v.split(':')[1]);

  /// A leading dot is a shortcut for a zone. Regexps are entered verbatim,
  /// without JSON escaping. Never lowercase patterns or file names.
  static String? normalize(GeoField field, String input) {
    final text = input.trim();
    if (text.isEmpty || text.contains(RegExp(r'[\x00-\x1f]'))) return null;
    if (field == GeoField.protocol) {
      return protocols.contains(text.toLowerCase()) ? text.toLowerCase() : null;
    }
    if (field == GeoField.localNetworks) {
      // The separate Network switch promises an IP bypass, never a site list.
      if (text.startsWith('ext:') || text.toLowerCase().startsWith('geoip:')) {
        return null;
      }
      return normalize(GeoField.ip, text);
    }
    if (text.startsWith('ext:')) {
      final parts = text.split(':');
      if (parts.length != 3 ||
          assetField(parts[1]) != field ||
          !_tag.hasMatch(parts[2])) {
        return null;
      }
      return text;
    }
    final lower = text.toLowerCase();
    final prefix = field == GeoField.ip ? 'geoip:' : 'geosite:';
    if (lower.startsWith(prefix)) {
      return _tag.hasMatch(lower.substring(prefix.length)) ? lower : null;
    }
    if (field == GeoField.ip) {
      final parts = text.split('/');
      final address = InternetAddress.tryParse(parts.first);
      if (address == null || parts.length > 2 || text.contains('%')) {
        return null;
      }
      if (parts.length == 2) {
        final bits = int.tryParse(parts.last);
        if (!RegExp(r'^\d+$').hasMatch(parts.last) ||
            bits == null ||
            bits > address.rawAddress.length * 8) {
          return null;
        }
      }
      return text;
    }
    if (text.startsWith('regexp:')) {
      final pattern = text.substring(7);
      if (pattern.isEmpty ||
          pattern.length > 2048 ||
          RegExp(r'\(\?(?:[=!]|<[=!])|\\[1-9]').hasMatch(pattern)) {
        return null;
      }
      try {
        // Preliminary syntax check only. Xray validates its own dialect.
        RegExp(pattern.replaceFirst(RegExp(r'^\(\?[imsU]+\)'), ''));
        return text;
      } on FormatException {
        return null;
      }
    }
    if (text.startsWith('keyword:')) return text.length > 8 ? text : null;
    final exact = lower.startsWith('full:');
    var host = lower.replaceFirst(RegExp(r'^(domain:|full:)'), '');
    final zone = host.startsWith('.');
    if (zone) host = host.substring(1);
    if (host == 'рф') host = 'xn--p1ai';
    if (host.length > 253 || !host.split('.').every(_label.hasMatch)) {
      return null;
    }
    if (zone && !exact) {
      final suffix = host.replaceAll('.', r'\.');
      return 'regexp:.*\\.$suffix\$';
    }
    return (exact ? 'full:' : 'domain:') + host;
  }

  factory GeoRule.parse(
      GeoField field, GeoAction action, Iterable<String> lines,
      {String name = '',
      bool enabled = true,
      bool applyWithoutGeoData = false}) {
    final values = <String>{};
    var line = 0;
    for (final input in lines) {
      line++;
      if (input.trim().isEmpty) continue;
      final normalized = normalize(field, input);
      if (normalized == null) throw FormatException('Invalid rule', null, line);
      values.add(normalized);
    }
    if (values.isEmpty) throw const FormatException('Empty rule', null, 1);
    if (field == GeoField.localNetworks) {
      return GeoRule._(field, GeoAction.direct, values.toList(),
          applyWithoutGeoData: applyWithoutGeoData);
    }
    return GeoRule._(field, action, values.toList(),
        name: name.trim(), enabled: enabled);
  }

  static List<GeoRule> legacy({
    required List<String> block,
    required List<String> direct,
    required List<String> proxy,
  }) {
    Iterable<GeoRule> groups(GeoAction action, List<String> items) sync* {
      for (final field in [GeoField.domain, GeoField.ip]) {
        final prefix = field == GeoField.ip ? 'geoip:' : 'geosite:';
        final values = items
            .map((s) => s.trim().toLowerCase())
            .where((s) => s.startsWith(prefix) && s.length > prefix.length);
        if (values.isNotEmpty) yield GeoRule._(field, action, values.toList());
      }
    }

    return [
      ...groups(GeoAction.block, block),
      ...groups(GeoAction.direct, direct),
      const GeoRule.localNetworks(),
      ...groups(GeoAction.proxy, proxy),
    ];
  }

  Map<String, Object> toJson() => {
        'field': field.name,
        'action': action.name,
        'values': values,
        if (!enabled) 'enabled': false,
        if (applyWithoutGeoData) 'applyWithoutGeoData': true,
        if (name.isNotEmpty) 'name': name,
      };

  static List<GeoRule> decode(String source) {
    final data = jsonDecode(source);
    if (data is! List) throw const FormatException('Invalid route list');
    final rules = <GeoRule>[];
    for (final row in data) {
      if (row is! Map || row['values'] is! List) continue;
      final field =
          GeoField.values.where((f) => f.name == row['field']).firstOrNull;
      final action =
          GeoAction.values.where((a) => a.name == row['action']).firstOrNull;
      if (field == null || action == null) continue;
      final values = (row['values'] as List)
          .whereType<String>()
          .map((s) => normalize(field, s))
          .whereType<String>()
          .toList();
      if (field == GeoField.localNetworks) {
        if (!rules.any((r) => r.field == field)) {
          rules.add(GeoRule._(field, GeoAction.direct, values,
              applyWithoutGeoData: row['applyWithoutGeoData'] == true));
        }
      } else if (values.isNotEmpty) {
        rules.add(GeoRule._(field, action, values,
            name: row['name'] is String ? row['name'] as String : '',
            enabled: row['enabled'] != false));
      }
    }
    if (rules.isEmpty) throw const FormatException('Missing rules');
    if (!rules.any((r) => r.field == GeoField.localNetworks)) {
      rules.add(const GeoRule.localNetworks());
    }
    return List.unmodifiable(rules);
  }
}
