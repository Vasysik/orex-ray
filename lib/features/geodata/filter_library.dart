import 'package:country_flags/country_flags.dart';
import 'package:flutter/material.dart';

import '../../core/geodata/geo_rule.dart';
import '../../core/geodata/geodata_controller.dart';
import '../../shared/l10n/orex_l10n.dart';
import '../../shared/theme/orex_palette.dart';
import '../../shared/widgets/orex_confirm_dialog.dart';
import 'library_value_dialog.dart';
import 'region_names.dart';

/// The library edits a draft. Applying a selection must not discard manual
/// lines (including incomplete expressions), change their order or re-escape them.
class FilterLibrary extends StatefulWidget {
  const FilterLibrary({
    super.key,
    required this.field,
    required this.controller,
    required this.initial,
  });

  final GeoField field;
  final GeoDataController controller;
  final String initial;

  @override
  State<FilterLibrary> createState() => _FilterLibraryState();
}

class _Option {
  const _Option(this.value, this.title, {this.region});

  factory _Option.zone(String zone, [String? region]) =>
      _Option(GeoRule.normalize(GeoField.domain, zone)!, zone, region: region);

  final String value;
  final String title;
  final String? region;

  // .su is still a usable domain zone. It has no modern GeoIP country
  // equivalent, and resolving SU via CLDR would incorrectly label it Russia.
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
      (region == 'su' &&
          _sovietNames.any((name) => name.toLowerCase().contains(query))) ||
      title.toLowerCase().contains(query) ||
      (regionNames[region]?.any((s) => s.toLowerCase().contains(query)) ??
          false);
}

String _regionTitle(String code) {
  if (code == 'su') return 'USSR'.tr;
  final names = regionNames[code];
  if (names == null) return code.toUpperCase();
  final index = regionLanguages.indexOf(OrexL10n.instance.locale.languageCode);
  return names[index < 0 ? 0 : index];
}

class _FilterLibraryState extends State<FilterLibrary> {
  final _selected = <String, String>{};
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _loaded = <String, Future<List<_Option>>>{};
  bool _saving = false;
  Map<String, String>? _savedValues;
  String? _saveError;
  int _tab = 0;
  String _query = '';

  late final _assets = widget.controller.assets
      .where((a) =>
          a.installed &&
          switch (a.fileName) {
            'geoip.dat' => widget.field == GeoField.ip,
            'geosite.dat' => widget.field == GeoField.domain,
            _ => GeoRule.assetField(a.fileName) == widget.field,
          })
      .toList();

  late final _standard = _assets
      .where((a) => a.fileName == 'geoip.dat' || a.fileName == 'geosite.dat')
      .firstOrNull;

  String _key(String line) =>
      GeoRule.normalize(widget.field, line) ?? line.trim();

  @override
  void initState() {
    super.initState();
    for (final line in widget.initial.split('\n')) {
      if (line.trim().isNotEmpty) _selected[_key(line)] = line;
    }
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  late final _regions = [
    ...regionNames.keys.where((code) => code != 'xk'),
    if (widget.field == GeoField.domain) 'su',
  ]..sort((a, b) =>
      _regionTitle(a).toLowerCase().compareTo(_regionTitle(b).toLowerCase()));

  // Shortcuts shared by public routing profiles, not usage telemetry.
  // Never suggest a tag missing from an installed replacement database.
  late final List<_Option> _popular = switch (widget.field) {
    GeoField.domain => [
        _Option('geosite:category-ads-all', 'Ads'.tr),
        const _Option('geosite:youtube', 'YouTube'),
        const _Option('geosite:telegram', 'Telegram'),
        const _Option('geosite:google', 'Google'),
        const _Option('geosite:discord', 'Discord'),
        const _Option('geosite:whatsapp', 'WhatsApp'),
        const _Option('geosite:openai', 'OpenAI'),
        const _Option('geosite:github', 'GitHub'),
        const _Option('geosite:netflix', 'Netflix'),
        const _Option('geosite:apple', 'Apple'),
        const _Option('geosite:microsoft', 'Microsoft'),
        const _Option('geosite:steam', 'Steam'),
      ],
    GeoField.ip => [
        _Option('geoip:private', 'Private networks'.tr),
        const _Option('geoip:telegram', 'Telegram'),
        const _Option('geoip:google', 'Google'),
        const _Option('geoip:netflix', 'Netflix'),
        const _Option('geoip:cloudflare', 'Cloudflare'),
        const _Option('geoip:facebook', 'Facebook'),
        const _Option('geoip:twitter', 'X (Twitter)'),
        const _Option('geoip:cloudfront', 'Amazon CloudFront'),
        const _Option('geoip:fastly', 'Fastly'),
        const _Option('geoip:tor', 'Tor'),
      ],
    GeoField.protocol => [
        for (final protocol in GeoRule.protocols)
          _Option(protocol,
              protocol == 'bittorrent' ? 'BitTorrent' : protocol.toUpperCase()),
      ],
    GeoField.localNetworks => [
        for (final cidr in GeoRule.privateNetworks) _Option(cidr, cidr),
      ],
  };

  late final _countries = [
    for (final code in _regions)
      if (widget.field == GeoField.ip)
        _Option('geoip:$code', code, region: code)
      else if (widget.field == GeoField.domain && code != 'eh') ...[
        _Option.zone(code == 'gb' ? '.uk' : '.$code', code),
        if (code == 'ru') _Option.zone('.рф', code),
      ],
  ];

  late final _zones = [
    if (widget.field == GeoField.domain)
      for (final zone in ['.app', '.com', '.dev', '.eu', '.net', '.org'])
        _Option.zone(zone),
  ];

  late final _known = {
    for (final item in [..._popular, ..._zones, ..._countries])
      item.value: item,
  };

  Future<List<_Option>> _read(GeoAssetStatus asset) async {
    final prefix = switch (asset.fileName) {
      'geoip.dat' => 'geoip:',
      'geosite.dat' => 'geosite:',
      _ => 'ext:${asset.fileName}:',
    };
    final tags = await widget.controller.categories(asset);
    final items = [
      for (final tag in tags)
        if (GeoRule.normalize(widget.field, '$prefix$tag') != null)
          _known['$prefix$tag'] ??
              _Option('$prefix$tag', tag,
                  region: widget.field == GeoField.ip &&
                          regionNames.containsKey(tag)
                      ? tag
                      : null),
    ];
    if (widget.field == GeoField.ip) {
      String sortKey(_Option item) => item.region == null
          ? item.title
          : _regionTitle(item.region!).toLowerCase();
      items.sort((a, b) => sortKey(a).compareTo(sortKey(b)));
    }
    for (final item in items) {
      _known.putIfAbsent(item.value, () => item);
    }
    return items;
  }

  Widget _leading(_Option row) {
    final region = row.region;
    if (region != null &&
        region != 'su' &&
        FlagCode.fromCountryCode(region.toUpperCase()) != null) {
      return CountryFlag.fromCountryCode(
        region.toUpperCase(),
        theme: ImageTheme(width: 28, height: 19, shape: RoundedRectangle(3)),
      );
    }
    return SizedBox(
      width: 28,
      child: Icon(
          switch (widget.field) {
            GeoField.domain => Icons.language_rounded,
            GeoField.ip || GeoField.localNetworks => Icons.lan_outlined,
            GeoField.protocol => Icons.account_tree_outlined,
          },
          size: 21,
          color: OrexPalette.of(context).accent),
    );
  }

  late final _shortcuts = _shortcutCodes();

  Set<String> _shortcutCodes() {
    // Shortcuts only. Do not infer the user's location or change rule order.
    final first = switch (OrexL10n.instance.locale.languageCode) {
      'tr' => 'tr',
      'pl' => 'pl',
      'zh' => 'cn',
      'ar' => 'ae',
      'en' => 'us',
      _ => 'ru',
    };
    return {first, 'ru', 'cn', 'ir', 'tr'};
  }

  List<_Option> _quickCountries(List<_Option> source) => [
        for (final code in _shortcuts)
          ...source.where((row) => row.region == code),
      ];

  Widget _countryList(List<_Option> source) {
    final countries = source.where((item) => item.region != null).toList();
    if (_query.isNotEmpty) return _list(countries);
    final pinned = _quickCountries(countries);
    return _list([
      ...pinned,
      ...countries.where((row) => !_shortcuts.contains(row.region)),
    ], headers: {
      if (pinned.isNotEmpty) 0: 'Quick access'.tr,
      if (pinned.isNotEmpty) pinned.length: 'Other countries'.tr,
    });
  }

  Widget _list(List<_Option> source,
      {Map<String, String>? saved, Map<int, String> headers = const {}}) {
    final rows = source.where((item) => item.matches(_query)).toList();
    final theme = Theme.of(context);
    if (rows.isEmpty && saved == null) {
      return Center(
          child: Text('Nothing found'.tr, style: theme.textTheme.bodyMedium));
    }
    return ListView.separated(
      key: ValueKey((_tab, _query)),
      padding: EdgeInsets.zero,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: saved == null ? rows.length : rows.length + 1,
      separatorBuilder: (context, index) =>
          const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (context, index) {
        if (saved != null && index == 0) {
          return Column(children: [
            ListTile(
              leading: Icon(Icons.add_rounded,
                  color: OrexPalette.of(context).accent),
              title: Text('Add to library'.tr),
              onTap: _saving ? null : () => _add(saved),
            ),
            if (_saveError != null) Text(_saveError!),
            if (rows.isEmpty && _saveError == null)
              Padding(
                padding: const EdgeInsets.all(16),
                child:
                    Text('Nothing found'.tr, style: theme.textTheme.bodyMedium),
              ),
          ]);
        }
        final row = rows[saved == null ? index : index - 1];
        final key = row.value;
        final label = row.label(Directionality.of(context));
        final tile = CheckboxListTile(
          contentPadding: EdgeInsetsDirectional.only(
              start: 16, end: saved == null ? 12 : 0),
          visualDensity: const VisualDensity(vertical: -2),
          value: _selected.containsKey(key),
          title: Text(label,
              style: theme.textTheme.titleSmall,
              textDirection: label == key || label.startsWith('.')
                  ? TextDirection.ltr
                  : null),
          subtitle: label == key
              ? null
              : Text(key,
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          secondary: saved == null ? _leading(row) : null,
          onChanged: (checked) {
            if (_searchFocus.hasFocus) _searchFocus.unfocus();
            setState(() {
              if (checked == true) {
                _selected[key] = key;
                _known[key] = row;
              } else {
                _selected.remove(key);
              }
            });
          },
        );
        final header = headers[index];
        if (header != null) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
                  child: Semantics(
                    header: true,
                    child: Text(header,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: OrexPalette.readableText(
                              theme.colorScheme.primary,
                              theme.colorScheme.surface),
                        )),
                  ),
                ),
                tile,
              ]);
        }
        if (saved == null) return tile;
        return Row(children: [
          Expanded(child: tile),
          IconButton(
            tooltip: 'Remove from library'.tr,
            onPressed: _saving ? null : () => _remove(saved, row),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ]);
      },
    );
  }

  Future<void> _save(Map<String, String> next) async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.controller.saveLibraryValues(widget.field, next);
      if (!mounted) return;
      _savedValues = next;
      _search.clear();
      _query = '';
    } catch (_) {
      _saveError = 'Could not save library'.tr;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _add(Map<String, String> saved) async {
    _searchFocus.unfocus();
    final result = await showDialog<MapEntry<String, String>>(
      context: context,
      builder: (_) => LibraryValueDialog(
        field: widget.field,
        existing: saved.keys,
        initial: _search.text.trim(),
      ),
    );
    if (!mounted || result == null) return;
    await _save({result.key: result.value, ...saved});
  }

  Future<void> _remove(Map<String, String> saved, _Option row) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (_) => OrexConfirmDialog(
        title: 'Remove from library'.tr,
        content: Text(row.value, textDirection: TextDirection.ltr),
        confirmLabel: 'Delete'.tr,
      ),
    );
    if (!mounted || remove != true) return;
    await _save({...saved}..remove(row.value));
  }

  Widget _saved() {
    final Map<String, String> saved;
    try {
      saved = _savedValues ??= widget.controller.libraryValues(widget.field);
    } on FormatException {
      return Center(child: Text('Could not read library'.tr));
    }
    if (saved.isEmpty && _saveError == null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: _saving ? null : () => _add(saved),
            icon: const Icon(Icons.add_rounded),
            label: Text('Add to library'.tr),
          ),
        ),
      );
    }
    return _list([
      for (final entry in saved.entries) _Option(entry.key, entry.value),
    ], saved: saved);
  }

  List<_Option> _availablePopular(List<_Option>? database) {
    if (database == null) return _popular;
    final available = database.map((item) => item.value).toSet();
    return _popular.where((row) => available.contains(row.value)).toList();
  }

  Widget _suggestions([List<_Option>? database]) {
    final popular = _availablePopular(database);
    final countries =
        widget.field == GeoField.ip ? database ?? _countries : _countries;
    if (_query.isEmpty) {
      final quick = _quickCountries(countries);
      if (popular.isEmpty &&
          quick.isEmpty &&
          _standard != null &&
          database != null &&
          database.isNotEmpty) {
        return Center(
          child: TextButton.icon(
            icon: const Icon(Icons.storage_rounded),
            label: Text(_standard.name),
            onPressed: () => setState(() =>
                _tab = _tabs.indexWhere((tab) => tab.$1 == _standard.name)),
          ),
        );
      }
      return _list([
        ...popular,
        ...quick
      ], headers: {
        if (quick.isNotEmpty) popular.length: 'Countries'.tr,
      });
    }
    // Search all standard tags and countries, even outside the shortlist.
    final shown = popular.map((item) => item.value).toSet();
    return _list([
      ...popular,
      if (database != null)
        ...database.where((row) => !shown.contains(row.value)),
      ..._zones,
      if (widget.field == GeoField.domain || database == null) ..._countries,
    ]);
  }

  Widget _categories(List<_Option> rows) {
    if (_query.isNotEmpty) return _list(rows);
    final pinned = _availablePopular(rows);
    if (pinned.isEmpty) return _list(rows);
    final shown = pinned.map((item) => item.value).toSet();
    return _list([
      ...pinned,
      ...rows.where((row) => !shown.contains(row.value)),
    ], headers: {
      0: 'Popular'.tr,
      pinned.length: 'Other categories'.tr
    });
  }

  late final _tabs = <(String, Widget Function())>[
    (
      'Popular'.tr,
      () => _standard == null
          ? _suggestions()
          : _database(_standard, display: _suggestions)
    ),
    if (widget.field == GeoField.domain || widget.field == GeoField.ip)
      (
        'Countries'.tr,
        () => widget.field == GeoField.ip && _standard != null
            ? _database(_standard, display: _countryList)
            : _countryList(_countries)
      ),
    if (widget.field == GeoField.domain)
      (
        'Domain zones'.tr,
        () => _list([
              ..._zones,
              ..._countries.where((row) => row.region == 'su'),
            ])
      ),
    for (final asset in _assets)
      (
        asset.name,
        () => _database(asset, display: asset == _standard ? _categories : null)
      ),
    ('Custom entries'.tr, _saved),
    (
      'Selected only'.tr,
      () => _list([
            for (final entry in _selected.entries)
              _known[entry.key] ?? _Option(entry.key, entry.value),
          ])
    ),
  ];

  Widget _database(GeoAssetStatus asset,
      {Widget Function(List<_Option>)? display}) {
    return FutureBuilder<List<_Option>>(
      key: ValueKey(asset.fileName),
      future: _loaded.putIfAbsent(asset.fileName, () => _read(asset)),
      builder: (context, state) {
        if (state.hasError) {
          return Center(
              child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
                'Category list unavailable. Enter a value in the editor.'.tr),
          ));
        }
        if (!state.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return display == null
            ? _list(state.requireData)
            : display(state.requireData);
      },
    );
  }

  Widget _sources(double width, double inset) {
    final theme = Theme.of(context);
    final palette = OrexPalette.of(context);
    final style =
        theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold);
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
        textDirection: Directionality.of(context), textScaler: scaler);
    var requiredWidth = 2 * (inset - 8);
    for (final tab in _tabs) {
      painter.text = TextSpan(text: tab.$1, style: style);
      painter.layout();
      requiredWidth += painter.width.ceil() + 24;
      if (requiredWidth > width) break;
    }
    painter.dispose();
    if (requiredWidth > width) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: DropdownButton<int>(
          value: _tab,
          isExpanded: true,
          itemHeight: null,
          dropdownColor: theme.colorScheme.surface,
          underline: const SizedBox.shrink(),
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurface),
          selectedItemBuilder: (context) => [
            for (final tab in _tabs)
              Container(
                constraints:
                    const BoxConstraints(minHeight: kMinInteractiveDimension),
                alignment: AlignmentDirectional.centerStart,
                child:
                    Text(tab.$1, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          items: [
            for (var i = 0; i < _tabs.length; i++)
              DropdownMenuItem(value: i, child: Text(_tabs[i].$1)),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _tab = value);
          },
        ),
      );
    }
    return DefaultTabController(
      initialIndex: _tab,
      length: _tabs.length,
      child: TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        padding: EdgeInsets.symmetric(horizontal: inset - 8),
        dividerHeight: 0,
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorPadding: const EdgeInsets.symmetric(vertical: 5),
        indicator: BoxDecoration(
          color: palette.accent.withValues(alpha: 0.20),
          borderRadius: BorderRadius.circular(20),
        ),
        labelPadding: const EdgeInsets.symmetric(horizontal: 12),
        labelColor: OrexPalette.readableText(
          palette.text,
          Color.alphaBlend(
              palette.accent.withValues(alpha: 0.20), palette.surface),
        ),
        labelStyle: style,
        unselectedLabelStyle: theme.textTheme.labelMedium,
        unselectedLabelColor: theme.colorScheme.onSurface,
        onTap: (tab) => setState(() => _tab = tab),
        tabs: [
          for (final tab in _tabs) Tab(text: tab.$1),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Dialog(
      constraints: const BoxConstraints(maxWidth: 568, maxHeight: 620),
      child: LayoutBuilder(builder: (context, constraints) {
        final short = constraints.maxHeight < 340;
        final compact = constraints.maxHeight < 220;
        final inset = constraints.maxWidth < 400 ? 16.0 : 24.0;
        return Column(children: [
          if (!short && !keyboard)
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 20, inset, 14),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text('Filter library'.tr,
                    style: theme.textTheme.headlineSmall),
              ),
            ),
          Padding(
            key: const ValueKey('library-search'),
            padding: short
                ? const EdgeInsets.symmetric(horizontal: 8)
                : EdgeInsets.fromLTRB(inset, keyboard ? 12 : 0, inset, 8),
            child: TextField(
              controller: _search,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Search categories'.tr,
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        tooltip: MaterialLocalizations.of(context)
                            .clearButtonTooltip,
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          if (!compact) _sources(constraints.maxWidth, inset),
          if (!compact) const Divider(height: 1),
          Expanded(
            child: ListTileTheme(
              data: ListTileTheme.of(context).copyWith(
                minLeadingWidth: 28,
                minTileHeight: 64,
                horizontalTitleGap: 12,
                minVerticalPadding: 6,
              ),
              child: _tabs[_tab].$2(),
            ),
          ),
          if (!short || (!keyboard && constraints.maxHeight >= 168)) ...[
            const Divider(height: 1),
            Padding(
              padding: EdgeInsets.symmetric(
                  horizontal: inset, vertical: short ? 4 : 12),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text('Cancel'.tr)),
                  FilledButton(
                    onPressed: () =>
                        Navigator.pop(context, _selected.values.join('\n')),
                    child: Text('Apply ({})'.trf([_selected.length])),
                  ),
                ],
              ),
            ),
          ],
        ]);
      }),
    );
  }
}
