import 'dart:io';
import 'dart:ui' show TextDirection;

import '../../core/geodata/geo_rule.dart';
import '../../core/geodata/geodata_controller.dart';
import '../../shared/l10n/orex_l10n.dart';
import 'region_names.dart';

class FilterOption {
  FilterOption(this.value, this.title, {this.region, this.tag});

  factory FilterOption.zone(String zone, [String? region]) =>
      FilterOption(GeoRule.normalize(GeoField.domain, zone)!, zone,
          region: region);

  final String value;
  final String title;
  final String? region;
  final String? tag;

  // Country groups in GeoSite (e.g. category-bank-ru) remain domain
  // categories. A localized country name should find them in search too.
  late final _searchRegion =
      region ?? _siteGroup.firstMatch(tag ?? '')?.group(1);
  static final _siteGroup =
      RegExp(r'^(?:category|tld|geolocation)(?:-[a-z0-9]+)*-([a-z]{2})$');

  late final sortTitle =
      (region == null ? title : _regionTitle(region!)).toLowerCase();

  // Keep the historical name searchable while grouping .su under Russia.
  static final _sovietNames = [
    for (final locale in OrexL10n.supportedLocales)
      OrexL10n.catalogFor(locale)['USSR'] ?? 'USSR',
  ];

  String label(TextDirection direction) {
    final code = region;
    if (code == null) return title;
    final country = _regionTitle(code);
    if (!title.startsWith('.')) return country;
    final zone = direction == TextDirection.rtl ? '\u2066$title\u2069' : title;
    return '$country $zone';
  }

  bool matches(String query) =>
      query.isEmpty ||
      value.toLowerCase().contains(query) ||
      (region?.contains(query) ?? false) ||
      (title == '.su' &&
          _sovietNames.any((name) => name.toLowerCase().contains(query))) ||
      title.toLowerCase().contains(query) ||
      (regionNames[_searchRegion]
              ?.any((s) => s.toLowerCase().contains(query)) ??
          false);
}

String _regionTitle(String code) {
  final names = regionNames[code];
  if (names == null) return code.toUpperCase();
  final index = regionLanguages.indexOf(OrexL10n.instance.locale.languageCode);
  return names[index < 0 ? 0 : index];
}

/// A snapshot for one editor. Sorting here never reorders the draft or routes.
class FilterCatalog {
  FilterCatalog(this.field, this._controller, Iterable<GeoRule> rules) {
    for (final rule in rules) {
      if (rule.enabled && rule.field == field) {
        for (final value in rule.values) {
          _uses[value] = (_uses[value] ?? 0) + 1;
        }
      }
    }
    assets = _controller.assets
        .where((a) =>
            a.installed &&
            switch (a.fileName) {
              'geoip.dat' => field == GeoField.ip,
              'geosite.dat' => field == GeoField.domain,
              _ => GeoRule.assetField(a.fileName) == field,
            })
        .toList();
    for (final option in _builtins) {
      _known[option.value] = option;
    }
  }

  final GeoField field;
  final GeoDataController _controller;
  late final List<GeoAssetStatus> assets;
  final _uses = <String, int>{};
  final _known = <String, FilterOption>{};
  final categories = <GeoAssetStatus, List<FilterOption>>{};
  final unavailable = <GeoAssetStatus>{};
  List<FilterOption> popular = [];
  List<FilterOption> countries = [];
  int popularCountryCount = 0;

  FilterOption? lookup(String value) => _known[value];

  // Resolve only tags actually present. Keep the rest of the library usable
  // if an optional file disappears or has an unsupported index.
  Future<void> load({Map<String, String> saved = const {}}) async {
    for (final asset in assets) {
      try {
        final tags = await _controller.categories(asset);
        final rows = _fromTags(asset, tags);
        // Country tags from every file are already grouped in Countries.
        // Keep all rows in the combined catalog, including ext: references.
        categories[asset] = rows.where((row) => row.region == null).toList();
        for (final row in rows) {
          _known[row.value] = row;
        }
      } on FormatException {
        unavailable.add(asset);
      } on IOException {
        unavailable.add(asset);
      }
    }
    includeSaved(saved);
    // Keep sibling zones and databases together on the Countries page,
    // even when one entry is used more often than its neighbours.
    final groups = <String, List<FilterOption>>{};
    for (final row in _known.values) {
      final code = row.region;
      if (code != null) (groups[code] ??= []).add(row);
    }
    for (final row in popular) {
      if (row.region == null) continue;
      final group = groups.remove(row.region);
      if (group == null) continue;
      countries.addAll(group);
      if (isPopular(row)) popularCountryCount += group.length;
    }
  }

  void includeSaved(Map<String, String> saved) {
    popular = [
      ..._known.values,
      for (final entry in saved.entries)
        if (!_known.containsKey(entry.key))
          FilterOption(entry.key, entry.value),
    ]..sort(_compare);
  }

  // Seed order for a fresh installation. Actual occurrences in the user's
  // enabled filters take priority. No tracking, network calls or stored counters.
  static const _sites = {
    'category-ads-all': 'Ads',
    'youtube': 'YouTube',
    'telegram': 'Telegram',
    'google': 'Google',
    'discord': 'Discord',
    'whatsapp': 'WhatsApp',
    'openai': 'OpenAI',
    'github': 'GitHub',
    'netflix': 'Netflix',
    'apple': 'Apple',
    'microsoft': 'Microsoft',
    'steam': 'Steam',
    'instagram': 'Instagram',
    'tiktok': 'TikTok',
    'facebook': 'Facebook',
    'twitter': 'X (Twitter)',
    'spotify': 'Spotify',
    'twitch': 'Twitch',
    'cloudflare': 'Cloudflare',
    'yandex': 'Yandex',
    'vk': 'VK',
    'mailru': 'Mail.ru',
    'sber': 'Sber',
    'rutube': 'RUTUBE',
    'ozon': 'Ozon',
    'avito': 'Avito',
    'wildberries': 'Wildberries',
    'baidu': 'Baidu',
    'tencent': 'Tencent',
    'bilibili': 'Bilibili',
  };

  static const _networks = {
    'private': 'Private networks',
    'telegram': 'Telegram',
    'google': 'Google',
    'netflix': 'Netflix',
    'cloudflare': 'Cloudflare',
    'facebook': 'Facebook',
    'twitter': 'X (Twitter)',
    'cloudfront': 'Amazon CloudFront',
    'fastly': 'Fastly',
    'tor': 'Tor',
  };

  late final _regions = <String>{
    switch (OrexL10n.instance.locale.languageCode) {
      'tr' => 'tr',
      'pl' => 'pl',
      'zh' => 'cn',
      'ar' => 'ae',
      'en' => 'us',
      _ => 'ru',
    },
    'ru',
    'cn',
    'ir',
    'tr',
  };

  late final zones = [
    if (field == GeoField.domain)
      for (final zone in ['.app', '.com', '.dev', '.eu', '.net', '.org'])
        FilterOption.zone(zone),
  ];

  late final _countryZones = [
    if (field == GeoField.domain)
      for (final code in regionNames.keys)
        if (code != 'xk' && code != 'eh') ...[
          FilterOption.zone(code == 'gb' ? '.uk' : '.$code', code),
          if (code == 'ru') ...[
            FilterOption.zone('.рф', code),
            FilterOption.zone('.su', code),
          ],
        ],
  ];

  late final _builtins = switch (field) {
    GeoField.domain => [..._countryZones, ...zones],
    GeoField.ip => [
        FilterOption('0.0.0.0/0', 'All IPv4 addresses'.tr),
        FilterOption('::/0', 'All IPv6 addresses'.tr),
      ],
    GeoField.protocol => [
        for (final protocol in GeoRule.protocols)
          FilterOption(protocol,
              protocol == 'bittorrent' ? 'BitTorrent' : protocol.toUpperCase()),
      ],
    GeoField.localNetworks => [
        for (final cidr in GeoRule.privateNetworks) FilterOption(cidr, cidr),
      ],
  };

  late final _priority = <String>[
    if (field == GeoField.domain) ...[
      ..._sites.keys.take(3),
      for (final code in _regions)
        for (final row in _countryZones)
          if (row.region == code) row.value,
      ..._sites.keys.skip(3),
      for (final country in _regions) 'category-$country',
      'cn',
      'geolocation-cn',
      'geolocation-!cn',
      for (final zone in zones) zone.value,
    ] else if (field == GeoField.ip) ...[
      'private',
      'telegram',
      ..._regions,
      '0.0.0.0/0',
      '::/0',
      ..._networks.keys.skip(2),
    ] else
      for (final row in _builtins) row.value,
  ];

  late final _ranks = {for (final (rank, key) in _priority.indexed) key: rank};

  int _rank(FilterOption row) => _ranks[row.tag ?? row.value] ?? _ranks.length;

  bool isPopular(FilterOption row) =>
      _uses.containsKey(row.value) || _rank(row) < _ranks.length;

  int _compare(FilterOption a, FilterOption b) {
    final usage = (_uses[b.value] ?? 0).compareTo(_uses[a.value] ?? 0);
    if (usage != 0) return usage;
    final rank = _rank(a).compareTo(_rank(b));
    if (rank != 0) return rank;
    final title = a.sortTitle.compareTo(b.sortTitle);
    if (title != 0) return title;
    // Prefer a standard category over its namesake in an extra database.
    final external = a.value.startsWith('ext:');
    if (external != b.value.startsWith('ext:')) return external ? 1 : -1;
    return a.value.compareTo(b.value);
  }

  List<FilterOption> _fromTags(GeoAssetStatus asset, List<String> tags) {
    final prefix = switch (asset.fileName) {
      'geoip.dat' => 'geoip:',
      'geosite.dat' => 'geosite:',
      _ => 'ext:${asset.fileName}:',
    };
    final titles = field == GeoField.ip ? _networks : _sites;
    final rows = <FilterOption>[];
    for (final tag in tags) {
      final value = '$prefix$tag';
      if (GeoRule.normalize(field, value) == null) continue;
      final title = switch (titles[tag]) {
        'Ads' => 'Ads'.tr,
        'Private networks' => 'Private networks'.tr,
        final name => name ?? tag,
      };
      rows.add(FilterOption(value, title,
          tag: tag,
          region: field == GeoField.ip && regionNames.containsKey(tag)
              ? tag
              : null));
    }
    return rows..sort(_compare);
  }
}
