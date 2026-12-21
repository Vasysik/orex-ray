import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orex_ray/core/geodata/geo_rule.dart';
import 'package:orex_ray/core/geodata/geodata_controller.dart';
import 'package:orex_ray/core/profiles/proxy_link_parser.dart';
import 'package:orex_ray/core/settings/connection_settings_controller.dart';
import 'package:orex_ray/core/tunnel/tunnel_models.dart';
import 'package:orex_ray/core/xray/xray_config_builder.dart';
import 'package:orex_ray/features/geodata/filter_catalog.dart';
import 'package:orex_ray/features/geodata/filter_library.dart';
import 'package:orex_ray/features/geodata/geo_rules_editor.dart';
import 'package:orex_ray/features/geodata/geodata_screen.dart';
import 'package:orex_ray/features/network/network_screen.dart';
import 'package:orex_ray/shared/l10n/orex_l10n.dart';
import 'package:orex_ray/shared/theme/orex_theme.dart';
import 'package:orex_ray/shared/widgets/settings_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LibraryData extends Fake implements GeoDataController {
  @override
  final assets = const [
    GeoAssetStatus(name: 'GeoIP', fileName: 'geoip.dat', installed: true),
    GeoAssetStatus(name: 'GeoSite', fileName: 'geosite.dat', installed: true),
    GeoAssetStatus(
        name: 'geoip_RU.dat', fileName: 'geoip_RU.dat', installed: true),
  ];

  @override
  Map<String, String> libraryValues(GeoField field) => const {};

  @override
  Future<List<String>> categories(GeoAssetStatus asset) async =>
      switch (asset.fileName) {
        'geoip.dat' => ['pl', 'private', 'telegram'],
        'geosite.dat' => ['telegram', 'youtube', 'another-tag'],
        _ => ['ru'],
      };
}

class _CustomDatabase extends _LibraryData {
  @override
  Future<List<String>> categories(GeoAssetStatus asset) async => ['pl'];
}

class _BrokenExtra extends _LibraryData {
  @override
  Future<List<String>> categories(GeoAssetStatus asset) async {
    if (asset.fileName == 'geoip_RU.dat') throw const FormatException();
    return super.categories(asset);
  }
}

Future<void> selectLibraryTab(WidgetTester tester, String label) async {
  final menu = find.byType(DropdownButton<int>);
  if (menu.evaluate().isNotEmpty) {
    await tester.tap(menu.last);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final target = TunnelTarget.single(
    const ProxyLinkParser().parse('socks5://example.test:1080'),
  );
  const builder = XrayConfigBuilder();
  test('Popular ranks all matching sources without duplicates or telemetry',
      () async {
    final catalog = FilterCatalog(GeoField.ip, _LibraryData(), [
      GeoRule.parse(GeoField.ip, GeoAction.direct, ['geoip:pl']),
      GeoRule.parse(
          GeoField.ip, GeoAction.proxy, ['ext:geoip_RU.dat:ru', 'geoip:pl']),
      GeoRule.parse(GeoField.ip, GeoAction.block, ['geoip:private'],
          enabled: false),
    ]);
    await catalog.load(saved: {
      'geoip:telegram': 'Duplicate',
      '2001:db8::/32': 'Example',
    });
    final values = catalog.popular.map((e) => e.value).toList();
    expect(
        values.take(3), ['geoip:pl', 'ext:geoip_RU.dat:ru', 'geoip:private']);
    expect(
        values,
        unorderedEquals([
          'geoip:private',
          'geoip:telegram',
          'geoip:pl',
          'ext:geoip_RU.dat:ru',
          '0.0.0.0/0',
          '::/0',
          '2001:db8::/32',
        ]));
    expect(catalog.countries.map((row) => row.value),
        ['geoip:pl', 'ext:geoip_RU.dat:ru']);
    catalog.includeSaved(const {});
    expect(catalog.popular.any((row) => row.value == '2001:db8::/32'), isFalse);
    final broken = FilterCatalog(GeoField.ip, _BrokenExtra(), []);
    await broken.load();
    expect(broken.unavailable.single.fileName, 'geoip_RU.dat');
    expect(broken.popular.map((row) => row.value), contains('geoip:pl'));
  });

  test('domain catalog includes rare services and country zones before search',
      () async {
    final domain = FilterCatalog(GeoField.domain, _LibraryData(), [
      GeoRule.parse(GeoField.domain, GeoAction.direct, ['.su']),
    ]);
    await domain.load();
    final values = domain.popular.map((row) => row.value);
    expect(values.first, r'regexp:.*\.su$');
    expect(domain.countries.take(3).map((row) => row.title),
        ['.ru', '.рф', '.su']);
    expect(
        values,
        containsAll([
          'geosite:another-tag',
          'geosite:youtube',
          r'regexp:.*\.su$',
          r'regexp:.*\.pl$',
          r'regexp:.*\.com$'
        ]));
    expect(values.toSet(), hasLength(values.length));
    expect(
        domain.countries.where((row) => row.region == 'ru').map((e) => e.title),
        ['.ru', '.рф', '.su']);
    expect(
        FilterOption('geosite:category-bank-ru', 'category-bank-ru',
                tag: 'category-bank-ru')
            .matches('россия'),
        isTrue);
    expect(
        FilterOption('geosite:category-ir', 'category-ir', tag: 'category-ir')
            .matches('iran'),
        isTrue);
    for (final field in [GeoField.protocol, GeoField.localNetworks]) {
      final catalog = FilterCatalog(field, _LibraryData(), []);
      await catalog.load();
      expect(
          catalog.popular.map((row) => row.value),
          field == GeoField.protocol
              ? GeoRule.protocols
              : GeoRule.privateNetworks);
    }
  });

  test('IPv4 and IPv6 match independent destination ranges on all platforms',
      () {
    final rules = [
      GeoRule.parse(GeoField.ip, GeoAction.block, ['::/0']),
      GeoRule.parse(GeoField.ip, GeoAction.proxy, ['0.0.0.0/0']),
    ];
    for (final config in [
      builder.buildAndroidTun(target,
          orderedRules: rules, geoRoutingEnabled: true),
      builder.buildWindowsTun(target,
          orderedRules: rules, geoRoutingEnabled: true),
      builder.buildLocalProxy(target,
          orderedRules: rules, geoRoutingEnabled: true),
    ]) {
      final routes = jsonDecode(config)['routing']['rules'] as List;
      expect(routes.take(4), [
        for (final cidr in ['::/1', '8000::/1'])
          {
            'type': 'field',
            'ip': [cidr],
            'outboundTag': 'block'
          },
        for (final cidr in ['0.0.0.0/1', '128.0.0.0/1'])
          {
            'type': 'field',
            'ip': [cidr],
            'outboundTag': 'proxy'
          },
      ]);
    }
    expect(rules.first.values, ['::/0']);
    expect(rules.last.values, ['0.0.0.0/0']);
  });

  test('family shortcuts preserve other values, priority and disabled rules',
      () {
    final rules = [
      GeoRule.parse(GeoField.ip, GeoAction.block, ['geoip:private']),
      GeoRule.parse(GeoField.ip, GeoAction.direct, [
        '0.0.0.0/0',
        'geoip:ru',
        'ext:geoip_RU.dat:ru',
        '::/0',
      ]),
      GeoRule.parse(GeoField.ip, GeoAction.block, ['::/0'], enabled: false),
      GeoRule.parse(GeoField.domain, GeoAction.block, ['example.org']),
    ];
    final config = builder.buildLocalProxy(target,
        orderedRules: rules, geoRoutingEnabled: true);
    final routes = jsonDecode(config)['routing']['rules'] as List;
    expect(routes, hasLength(8));
    expect(routes.first['ip'], ['geoip:private']);
    expect(routes[1]['ip'], ['geoip:ru', 'ext:geoip_RU.dat:ru']);
    expect(routes.skip(1).take(5).map((r) => r['outboundTag']),
        everyElement('direct'));
    expect(routes[6]['domain'], ['domain:example.org']);
    expect(routes.last['network'], 'tcp,udp');
    final disabled = builder.buildLocalProxy(target, orderedRules: rules);
    expect(jsonDecode(disabled)['routing']['rules'], hasLength(1));
  });

  final example = [
    GeoRule.parse(GeoField.protocol, GeoAction.block, ['bittorrent']),
    GeoRule.parse(GeoField.ip, GeoAction.direct, [
      'geoip:private',
      'ext:geoip_RU.dat:ru',
    ]),
    GeoRule.parse(GeoField.domain, GeoAction.direct, [
      'ext:geosite_RU.dat:ru-available-only-inside',
      '.ru',
      '.su',
      '.рф',
    ]),
    GeoRule.parse(GeoField.domain, GeoAction.block, [
      'geosite:category-ads-all',
      'ext:geosite_RU.dat:category-ads-all',
    ]),
    const GeoRule.localNetworks(),
  ];

  test('ordered field alternatives survive every connection mode and reload',
      () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await ConnectionSettingsController.load();
    await settings.saveOrderedRules(example);
    settings.dispose();
    final restored = await ConnectionSettingsController.load();
    addTearDown(restored.dispose);
    final rules = restored.connectionRules;
    expect(restored.rulesDamaged, isFalse);
    for (final config in [
      builder.buildAndroidTun(target,
          orderedRules: rules,
          geoRoutingEnabled: true,
          bypassPrivateNetworks: false),
      builder.buildWindowsTun(target,
          orderedRules: rules,
          geoRoutingEnabled: true,
          bypassPrivateNetworks: false),
      builder.buildLocalProxy(target,
          orderedRules: rules,
          geoRoutingEnabled: true,
          bypassPrivateNetworks: false),
    ]) {
      final document = jsonDecode(config);
      expect(document['routing']['rules'], [
        {
          'type': 'field',
          'protocol': ['bittorrent'],
          'outboundTag': 'block'
        },
        {
          'type': 'field',
          'ip': ['geoip:private', 'ext:geoip_RU.dat:ru'],
          'outboundTag': 'direct'
        },
        {
          'type': 'field',
          'domain': [
            'ext:geosite_RU.dat:ru-available-only-inside',
            r'regexp:.*\.ru$',
            r'regexp:.*\.su$',
            r'regexp:.*\.xn--p1ai$',
          ],
          'outboundTag': 'direct'
        },
        {
          'type': 'field',
          'domain': [
            'geosite:category-ads-all',
            'ext:geosite_RU.dat:category-ads-all'
          ],
          'outboundTag': 'block'
        },
        {'type': 'field', 'network': 'tcp,udp', 'outboundTag': 'proxy'},
      ]);
      expect(document['outbounds'].last['protocol'], 'blackhole');
      expect(document['outbounds'].last['tag'], 'block');
    }
    final off =
        jsonDecode(builder.buildLocalProxy(target, orderedRules: rules));
    expect(off['routing']['rules'], hasLength(2));
    expect(off['routing']['rules'][0]['ip'], contains('10.0.0.0/8'));
  });

  test('0.7.1 priority and preferences survive migration and reordering',
      () async {
    const direct = 'GEOIP:PRIVATE, geosite:ru';
    SharedPreferences.setMockInitialValues({
      'orex_ray_geo_routing_enabled_v1': true,
      'orex_ray_geo_direct_rules_v1': direct,
      'orex_ray_geo_proxy_rules_v1': 'geoip:telegram',
      'orex_ray_geo_block_rules_v1': 'geosite:category-ads-all',
    });
    final settings = await ConnectionSettingsController.load();
    addTearDown(settings.dispose);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('orex_ray_ordered_routes_v2'), isFalse);
    final ordered = settings.connectionRules;
    expect(ordered.map((r) => r.field), [
      GeoField.domain,
      GeoField.domain,
      GeoField.ip,
      GeoField.localNetworks,
      GeoField.ip,
    ]);
    expect(ordered.map((r) => r.action), [
      GeoAction.block,
      GeoAction.direct,
      GeoAction.direct,
      GeoAction.direct,
      GeoAction.proxy,
    ]);
    await settings.saveOrderedRules(ordered.reversed.toList());
    expect(prefs.getString('orex_ray_geo_direct_rules_v1'), direct);
    final restored = await ConnectionSettingsController.load();
    addTearDown(restored.dispose);
    expect(restored.connectionRules.first.action, GeoAction.proxy);
    expect(restored.connectionRules.last.action, GeoAction.block);
  });

  test('existing dev routes get optional presets only until first save',
      () async {
    final raw = jsonEncode([example[2], const GeoRule.localNetworks()]);
    SharedPreferences.setMockInitialValues({'orex_ray_ordered_routes_v2': raw});
    final settings = await ConnectionSettingsController.load();
    addTearDown(settings.dispose);
    expect(jsonEncode(settings.connectionRules), raw);
    expect(settings.editableRules.where((r) => !r.enabled), hasLength(2));
    await settings.saveOrderedRules(settings.editableRules.skip(1).toList());
    final restored = await ConnectionSettingsController.load();
    addTearDown(restored.dispose);
    expect(restored.editableRules.where((r) => !r.enabled), hasLength(1));
    expect(jsonEncode(restored.connectionRules.skip(1).toList()), raw);
    expect(
        (await SharedPreferences.getInstance())
            .getString('orex_ray_ordered_routes_v2'),
        raw);
  });

  test('invalid stored rule keeps valid entries and prevents silent bypass',
      () async {
    final raw = jsonEncode([
      ...example,
      {
        'field': 'ip',
        'values': ['../file']
      }
    ]);
    SharedPreferences.setMockInitialValues({
      'orex_ray_ordered_routes_v2': raw,
      'orex_ray_geo_routing_enabled_v1': true,
    });
    final settings = await ConnectionSettingsController.load();
    addTearDown(settings.dispose);
    expect(settings.rulesDamaged, isTrue);
    expect(settings.orderedRules.length, example.length);
    expect(() => settings.connectionRules, throwsFormatException);
    expect(
        (await SharedPreferences.getInstance())
            .getString('orex_ray_ordered_routes_v2'),
        raw);
  });

  test(
      'validation preserves case and rejects ambiguous fields, paths and bad masks',
      () {
    const pattern = r'regexp:^Node[0-9]{1,3}\.example$';
    final zones = GeoRule.parse(GeoField.domain, GeoAction.direct, [
      '.ru',
      '.рф',
      pattern,
      r'regexp:.*\.([ab])$',
    ]);
    expect(zones.editorEntries, ['.ru', '.рф', pattern, r'regexp:.*\.([ab])$']);
    expect(GeoRule.parse(zones.field, zones.action, zones.editorEntries).values,
        zones.values);
    expect(GeoRule.normalize(GeoField.domain, pattern), pattern);
    expect(GeoRule.normalize(GeoField.domain, 'Example.org'),
        'domain:example.org');
    expect(GeoRule.normalize(GeoField.ip, '2001:db8::/32'), '2001:db8::/32');
    for (final invalid in [
      '192.0.2.1/33',
      '::1/129',
      'ext:geosite_RU.dat:ru',
      'ext:../geoip_RU.dat:ru',
      r'ext:geoip_..\file.dat:x',
      'ext:geoip_RU.dat:'
    ]) {
      expect(GeoRule.normalize(GeoField.ip, invalid), isNull, reason: invalid);
    }
    for (final invalid in [
      'regexp:[',
      'regexp:',
      'geoip:ru',
      'regexp:(?=x)',
      'https://example.org'
    ]) {
      expect(GeoRule.normalize(GeoField.domain, invalid), isNull,
          reason: invalid);
    }
    expect(GeoRule.normalize(GeoField.protocol, 'ftp'), isNull);
  });

  test(
      'external assets are separate, bounded by name, and survive failed replacement',
      () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('orex-geo-');
    addTearDown(() => dir.delete(recursive: true));
    final geo = await GeoDataController.load(directoryOverride: dir);
    addTearDown(geo.dispose);
    XFile data(List<int> bytes) =>
        XFile.fromData(Uint8List.fromList(bytes), name: 'geoip_RU.dat');
    await geo.importCustomAsset('geoip.dat', data([1]));
    await geo.importCustomAsset('geoip_RU.dat', data([2, 3]));
    expect(geo.assets.last.fileName, 'geoip_RU.dat');
    expect(geo.assets.first.sizeBytes, 1);
    expect(geo.assets.last.sizeBytes, 2);
    await expectLater(geo.importCustomAsset('../geoip_RU.dat', data([1])),
        throwsFormatException);
    await geo.importCustomAsset('geoip_RU.dat', data([]));
    expect(geo.error, isNotNull);
    expect(await File.fromUri(dir.uri.resolve('geoip_RU.dat')).readAsBytes(),
        [2, 3]);
  });

  test('category index skips payloads and rejects truncated records', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('orex-categories-');
    addTearDown(() => dir.delete(recursive: true));
    final geo = await GeoDataController.load(directoryOverride: dir);
    addTearDown(geo.dispose);
    final file = File.fromUri(dir.uri.resolve('geosite_RU.dat'));
    await file.writeAsBytes([
      10,
      4,
      10,
      2,
      ...ascii.encode('RU'),
      10,
      136,
      1,
      10,
      3,
      ...ascii.encode('ADS'),
      18,
      128,
      1,
      ...List.filled(128, 0),
    ]);
    await geo.refreshStatus();
    expect(await geo.categories(geo.assets.last), ['ads', 'ru']);
    await file.writeAsBytes([10, 100, 10, 2, 65, 66]);
    await expectLater(geo.categories(geo.assets.last), throwsFormatException);
  });

  test('filter switches are opt-in, ordered and preserve the network bypass',
      () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await ConnectionSettingsController.load();
    addTearDown(settings.dispose);
    final rules = settings.editableRules;
    expect(rules.where((r) => !r.enabled).length, 2);
    expect(rules.last.field, GeoField.localNetworks);
    List<dynamic> routes(bool use, bool local, List<GeoRule> ordered) =>
        jsonDecode(builder.buildLocalProxy(target,
            geoRoutingEnabled: use,
            bypassPrivateNetworks: local,
            orderedRules: ordered))['routing']['rules'] as List;
    expect(routes(true, true, rules), hasLength(2));
    await settings.saveOrderedRules([
      GeoRule.parse(GeoField.localNetworks, GeoAction.direct, ['192.0.2.0/24']),
      rules[1].withEnabled(true),
      rules.first,
      GeoRule.parse(GeoField.domain, GeoAction.proxy, ['example.org'],
          name: 'My filter'),
    ]);
    final restored = await ConnectionSettingsController.load();
    addTearDown(restored.dispose);
    expect(restored.rulesDamaged, isFalse);
    expect(restored.editableRules.last.name, 'My filter');
    final active = routes(true, true, restored.connectionRules);
    expect(active, hasLength(4));
    expect(active.first['ip'], ['192.0.2.0/24']);
    expect(active[1]['domain'], ['geosite:category-ads-all']);
    expect(active[1]['outboundTag'], 'block');
    expect(active[2]['domain'], ['domain:example.org']);
    expect(routes(false, true, restored.connectionRules).first['ip'],
        GeoRule.privateNetworks);
    expect(routes(false, false, restored.connectionRules), hasLength(1));
    expect(routes(true, false, restored.connectionRules).first['outboundTag'],
        'block');
  });

  test('damaged standalone ranges cannot silently redirect traffic', () async {
    final raw = jsonEncode([
      {
        'field': 'localNetworks',
        'action': 'direct',
        'values': ['192.0.2.0/24', 'invalid'],
        'applyWithoutGeoData': true,
      }
    ]);
    SharedPreferences.setMockInitialValues({'orex_ray_ordered_routes_v3': raw});
    final settings = await ConnectionSettingsController.load();
    addTearDown(settings.dispose);
    expect(settings.rulesDamaged, isTrue);
    expect(() => settings.connectionRules, throwsFormatException);
    await settings.setBypassPrivateNetworks(false);
    expect(settings.connectionRules.single.entries, ['192.0.2.0/24']);
    expect(
        (await SharedPreferences.getInstance())
            .getString('orex_ray_ordered_routes_v3'),
        raw);
  });

  testWidgets('filter rows keep an even pitch with and without subtitles',
      (tester) async {
    SharedPreferences.setMockInitialValues({'orex_ray_language': 'ru'});
    await OrexL10n.load();
    final settings = await ConnectionSettingsController.load();
    addTearDown(settings.dispose);
    await settings.setGeoRoutingEnabled(true);
    await settings.saveOrderedRules([
      ...settings.editableRules,
      GeoRule.parse(GeoField.domain, GeoAction.direct, ['.ru', '.рф', '.su'],
          name: 'Российские домены'),
      GeoRule.parse(GeoField.domain, GeoAction.proxy, ['.org']),
    ]);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final (width, scale) in [(610.0, 1.0), (360.0, 1.0), (320.0, 1.2)]) {
      await tester.binding.setSurfaceSize(Size(width, 750));
      await tester.pumpWidget(MaterialApp(
        theme: OrexTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child:
                GeoRulesEditor(controller: _LibraryData(), settings: settings),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final centers = [
        for (var i = 0; i < 4; i++)
          tester.getCenter(find.byKey(ValueKey('filter-toggle-$i'))).dy,
      ];
      final gaps = [
        for (var i = 1; i < centers.length; i++) centers[i] - centers[i - 1],
      ];
      expect(gaps, everyElement(closeTo(64 * scale, 0.1)),
          reason: 'width $width, text scale $scale');
      expect(find.byIcon(Icons.alt_route_rounded), findsOneWidget);
      expect(find.byIcon(Icons.block_rounded), findsNWidgets(2));
      expect(find.byIcon(Icons.call_split_rounded), findsOneWidget);
      expect(find.byIcon(Icons.shield_rounded), findsOneWidget);
      expect(find.text('Local networks directly'.tr), findsNothing);
      expect(find.byKey(const ValueKey('filter-toggle-4')), findsNothing);
      expect(find.textContaining(GeoRule.privateNetworks.first), findsNothing);
    }
  });

  testWidgets('Windows can drag a filter by its action icon in a narrow window',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await ConnectionSettingsController.load();
    addTearDown(settings.dispose);
    await settings.setGeoRoutingEnabled(true);
    await tester.pumpWidget(MaterialApp(
      theme: OrexTheme.light.copyWith(platform: TargetPlatform.windows),
      home: Scaffold(
        body: SizedBox(
          width: 320,
          child: GeoRulesEditor(controller: _LibraryData(), settings: settings),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final icons = find.byIcon(Icons.block_rounded);
    final start = tester.getCenter(icons.last);
    final end = tester.getCenter(icons.first);
    final drag =
        await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    for (var step = 1; step <= 8; step++) {
      await drag.moveTo(Offset.lerp(start, end, step / 8)!);
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
    await drag.up();
    await tester.pumpAndSettle();
    expect(settings.orderedRules.first.field, GeoField.domain);
  });

  testWidgets('network bypass is editable independently and keeps old priority',
      (tester) async {
    final old = GeoRule.parse(
        GeoField.localNetworks, GeoAction.direct, ['192.0.2.0/24']);
    final initial = jsonEncode([example[0], old, example[2]]);
    SharedPreferences.setMockInitialValues({
      'orex_ray_language': 'ru',
      'orex_ray_ordered_routes_v3': initial,
    });
    await OrexL10n.load();
    final settings = await ConnectionSettingsController.load();
    addTearDown(settings.dispose);
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: OrexTheme.dark,
      home: Scaffold(
          body: NetworkScreen(settings: settings, geoData: _LibraryData())),
    ));
    Future<void> tap(String label) async {
      final item = find.text(label.tr).last;
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    expect(settings.geoRoutingEnabled, isFalse);
    await tester.scrollUntilVisible(find.text('IP ranges'.tr), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Свой список только с GeoData · 1'), findsOneWidget);
    final rangesNode = tester.getSemantics(find.text('IP ranges'.tr));
    expect(rangesNode.label, startsWith('IP ranges'.tr));
    expect(rangesNode.rect.height, lessThan(150));
    await tap('IP ranges');
    expect(find.text('192.0.2.0/24'), findsOneWidget);
    await tap('Restore default ranges');
    await tap('Cancel');
    expect(jsonEncode(settings.connectionRules), initial);
    await tap('IP ranges');
    await tester.enterText(find.byType(TextField), 'geoip:private');
    await tap('Save');
    expect(find.text('Check line {}'.trf([1])), findsOneWidget);
    await tester.enterText(
        find.byType(TextField), '192.0.2.0/25\n2001:db8::/32');
    await tap('Save');
    expect(find.text('Свой список · 2'), findsOneWidget);
    await tap('Local networks directly');
    expect(find.text('IP ranges'.tr), findsNothing);
    await tap('Local networks directly');
    final restored = await ConnectionSettingsController.load();
    addTearDown(restored.dispose);
    expect(restored.rulesDamaged, isFalse);
    expect(restored.geoRoutingEnabled, isFalse);
    expect(restored.bypassPrivateNetworks, isTrue);
    final rules = restored.connectionRules;
    expect(rules.map((r) => r.field),
        [GeoField.protocol, GeoField.localNetworks, GeoField.domain]);
    for (final config in [
      builder.buildAndroidTun(target, orderedRules: rules),
      builder.buildWindowsTun(target, orderedRules: rules),
      builder.buildLocalProxy(target, orderedRules: rules),
    ]) {
      final routes = jsonDecode(config)['routing']['rules'];
      expect(routes, hasLength(2));
      expect(routes.first['ip'], ['192.0.2.0/25', '2001:db8::/32']);
    }
    final disabled = builder.buildLocalProxy(target,
        orderedRules: rules, bypassPrivateNetworks: false);
    expect(jsonDecode(disabled)['routing']['rules'], hasLength(1));
    await restored.setGeoRoutingEnabled(true);
    await tester.pumpWidget(MaterialApp(
      theme: OrexTheme.dark,
      home: Scaffold(
          body: SingleChildScrollView(
              child: GeoRulesEditor(
                  controller: _LibraryData(), settings: restored))),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<int>).first);
    await tester.pumpAndSettle();
    await tap('Move down');
    expect(restored.orderedRules.map((r) => r.field),
        [GeoField.domain, GeoField.localNetworks, GeoField.protocol]);
    await tester.tap(find.byKey(const ValueKey('filter-toggle-1')));
    await tester.pumpAndSettle();
    expect(restored.orderedRules.last.enabled, isFalse);
    expect(restored.orderedRules[1].applyWithoutGeoData, isTrue);
    expect(restored.bypassPrivateNetworks, isTrue);
  });

  testWidgets('settings preserve standard one and two line tile heights',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: OrexTheme.light.copyWith(visualDensity: VisualDensity.standard),
      home: const Scaffold(
        body: SettingsSection(title: 'Settings', children: [
          ListTile(title: Text('One')),
          ListTile(title: Text('Two'), subtitle: Text('Details')),
        ]),
      ),
    ));
    expect(tester.getSize(find.byType(ListTile).first).height, 56);
    expect(tester.getSize(find.byType(ListTile).last).height, 72);
  });

  testWidgets(
      'library tab labels remain readable on light, dark and custom surfaces',
      (tester) async {
    // Keep the tab layout with Flutter's wide test font. Longer labels
    // use the dropdown covered by the enlarged-text tests below.
    SharedPreferences.setMockInitialValues({'orex_ray_language': 'en'});
    await OrexL10n.load();
    for (final theme in [
      OrexTheme.light,
      OrexTheme.dark,
      OrexTheme.withColors(Brightness.light, const {
        'accent': Color(0xffeed888),
        'surface': Color(0xfffdfae9),
        'text': Color(0xff232113),
      }),
    ]) {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: FilterLibrary(
            field: GeoField.protocol, controller: _LibraryData(), initial: ''),
      ));
      await tester.pumpAndSettle();
      final material = tester.widget<Material>(find
          .ancestor(of: find.byType(TabBar), matching: find.byType(Material))
          .first);
      final indicator = tester.widget<TabBar>(find.byType(TabBar)).indicator!
          as BoxDecoration;
      for (final tab in ['Popular'.tr, 'Custom entries'.tr]) {
        final surface = tab == 'Popular'.tr
            ? Color.alphaBlend(indicator.color!, material.color!)
            : material.color!;
        final bg = surface.computeLuminance();
        final label =
            DefaultTextStyle.of(tester.element(find.text(tab))).style.color!;
        final fg = Color.alphaBlend(label, surface).computeLuminance();
        final ratio = (fg + .05) / (bg + .05);
        expect(ratio < 1 ? 1 / ratio : ratio, greaterThanOrEqualTo(4.5));
      }
    }
  });

  testWidgets('preset names follow the locale unless explicitly renamed',
      (tester) async {
    SharedPreferences.setMockInitialValues({'orex_ray_language': 'ru'});
    final language = await OrexL10n.load();
    final settings = await ConnectionSettingsController.load();
    addTearDown(settings.dispose);
    await settings.setGeoRoutingEnabled(true);
    Future<void> show() async {
      await tester.pumpWidget(MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
            body:
                GeoRulesEditor(controller: _LibraryData(), settings: settings)),
      ));
      await tester.pumpAndSettle();
    }

    await show();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    for (final (index, key) in [(0, 'Block BitTorrent'), (1, 'Block ads')]) {
      await tap(find.byType(PopupMenuButton<int>).at(index));
      await tap(find.text('Edit'.tr));
      expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          key.tr);
      if (index == 1) {
        await tester.enterText(find.byType(TextField).first, 'My filter');
      }
      await tap(find.text('Save'.tr));
    }
    expect(settings.orderedRules.first.name, isEmpty);
    expect(settings.orderedRules[1].name, 'My filter');
    await language.setLanguage('en');
    await show();
    expect(find.text('Block BitTorrent'), findsOneWidget);
    await tap(find.text('My filter'));
    expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'My filter');
    await tap(find.text('Cancel'.tr));
  });

  testWidgets(
      'domain services, country expressions and generic zones share one selection',
      (tester) async {
    SharedPreferences.setMockInitialValues({'orex_ray_language': 'ru'});
    await OrexL10n.load();
    await tester.pumpWidget(MaterialApp(
      theme: OrexTheme.light,
      home: FilterLibrary(
          field: GeoField.domain, controller: _LibraryData(), initial: ''),
    ));
    await tester.pumpAndSettle();
    expect(find.text('geosite:youtube'), findsOneWidget);
    expect(find.text('geosite:google'), findsNothing);
    expect(find.text('Россия .ru'), findsOneWidget);
    expect(find.text('Россия .рф'), findsOneWidget);
    expect(find.text('Россия .su'), findsOneWidget);
    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();
    final search = find.byType(TextField);
    await tester.enterText(search, 'another');
    await tester.pumpAndSettle();
    expect(find.text('geosite:another-tag'), findsOneWidget);
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    await selectLibraryTab(tester, 'GeoSite');
    expect(find.text('Other categories'.tr), findsOneWidget);
    expect(find.text('geosite:youtube'), findsOneWidget);
    expect(tester.getTopLeft(find.text('geosite:youtube')).dy,
        lessThan(tester.getTopLeft(find.text('geosite:another-tag')).dy));
    await selectLibraryTab(tester, 'Countries'.tr);
    await tester.enterText(search, 'СССР');
    await tester.pumpAndSettle();
    expect(find.text('Россия .su'), findsOneWidget);
    expect(find.text(r'regexp:.*\.su$'), findsOneWidget);
    await tester.tap(find.text('Россия .su'));
    await tester.pumpAndSettle();
    await tester.enterText(search, 'Россия');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Россия .рф'));
    await tester.pumpAndSettle();
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    await selectLibraryTab(tester, 'Domain zones'.tr);
    await tester.tap(find.text('.com'));
    await tester.pumpAndSettle();
    await selectLibraryTab(tester, 'Selected only'.tr);
    expect(find.text('geosite:youtube'), findsOneWidget);
    expect(find.text(r'regexp:.*\.xn--p1ai$'), findsOneWidget);
    expect(find.text(r'regexp:.*\.com$'), findsOneWidget);
    expect(find.text(r'regexp:.*\.su$'), findsOneWidget);
  });

  testWidgets('country and zone menus fit all locales with enlarged text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final locale in OrexL10n.supportedLocales) {
      final code = locale.languageCode;
      SharedPreferences.setMockInitialValues({'orex_ray_language': code});
      await OrexL10n.load();
      await tester.pumpWidget(MaterialApp(
        theme: OrexTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.2)),
          child: Directionality(
            textDirection: code == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            child: child!,
          ),
        ),
        home: FilterLibrary(
          key: ValueKey(code),
          field: GeoField.domain,
          controller: _LibraryData(),
          initial: '',
        ),
      ));
      await tester.pumpAndSettle();
      await selectLibraryTab(tester, 'Countries'.tr);
      expect(find.text('Popular'.tr), findsOneWidget);
      final first = const {
        'en': 'us',
        'ru': 'ru',
        'pl': 'pl',
        'ar': 'ae',
        'tr': 'tr',
        'zh': 'cn'
      }[code]!;
      final firstTile =
          tester.widget<CheckboxListTile>(find.byType(CheckboxListTile).first);
      expect((firstTile.subtitle! as Text).data,
          GeoRule.normalize(GeoField.domain, '.$first'));
      await tester.enterText(find.byType(TextField), 'Россия');
      await tester.pumpAndSettle();
      expect(
          tester.widget<Text>(find.text(r'regexp:.*\.xn--p1ai$')).textDirection,
          TextDirection.ltr);
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await selectLibraryTab(tester, 'Domain zones'.tr);
      expect(find.text('.com'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('GeoIP separates service tags from the Countries list',
      (tester) async {
    SharedPreferences.setMockInitialValues({'orex_ray_language': 'pl'});
    await OrexL10n.load();
    await tester.pumpWidget(MaterialApp(
      theme: OrexTheme.dark,
      home: FilterLibrary(
          field: GeoField.ip, controller: _LibraryData(), initial: ''),
    ));
    await tester.pumpAndSettle();
    expect(find.text('geoip:pl'), findsOneWidget);
    expect(find.text('geoip:ru'), findsNothing);
    expect(find.text('geoip:su'), findsNothing);
    await selectLibraryTab(tester, 'GeoIP');
    expect(find.text('geoip:telegram'), findsOneWidget);
    expect(find.text('geoip:private'), findsOneWidget);
    expect(find.text('geoip:pl'), findsNothing);
    await selectLibraryTab(tester, 'Countries'.tr);
    expect(find.text('geoip:pl'), findsOneWidget);
    expect(find.text('geoip:telegram'), findsNothing);
  });

  testWidgets('a country-only GeoIP file shows its tags without a detour',
      (tester) async {
    SharedPreferences.setMockInitialValues({'orex_ray_language': 'ru'});
    await OrexL10n.load();
    await tester.pumpWidget(MaterialApp(
      theme: OrexTheme.dark,
      home: FilterLibrary(
          field: GeoField.ip, controller: _CustomDatabase(), initial: ''),
    ));
    await tester.pumpAndSettle();
    expect(find.text('geoip:telegram'), findsNothing);
    expect(find.text('geoip:pl'), findsOneWidget);
    expect(find.text('ext:geoip_RU.dat:pl'), findsOneWidget);
    expect(find.text('0.0.0.0/0'), findsOneWidget);
    expect(find.text('::/0'), findsOneWidget);
    await selectLibraryTab(tester, 'Countries'.tr);
    expect(find.text('geoip:pl'), findsOneWidget);
    expect(find.text('ext:geoip_RU.dat:pl'), findsOneWidget);
    expect(find.text('GeoIP'), findsNothing);
    expect(find.text('geoip_RU.dat'), findsNothing);
  });

  testWidgets('one filter can mix a CIDR and categories from two files',
      (tester) async {
    SharedPreferences.setMockInitialValues({'orex_ray_language': 'ru'});
    await OrexL10n.load();
    String? result;
    await tester.pumpWidget(MaterialApp(
      theme: OrexTheme.dark,
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await showDialog<String>(
                      context: context,
                      builder: (_) => FilterLibrary(
                        field: GeoField.ip,
                        controller: _LibraryData(),
                        initial: '192.0.2.0/24',
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              )),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('ext:geoip_RU.dat:ru'), findsOneWidget);
    expect(find.text('geoip:telegram'), findsOneWidget);
    expect(find.text('geoip:google'), findsNothing);
    expect(find.text('Private networks'.tr), findsOneWidget);
    await tester.tap(find.text('Telegram'));
    await tester.pumpAndSettle();
    await selectLibraryTab(tester, 'Countries'.tr);
    expect(find.text('geoip:telegram'), findsNothing);
    expect(find.text('geoip:ru'), findsNothing);
    expect(find.text('Популярные'), findsOneWidget);
    expect(find.text('ext:geoip_RU.dat:ru'), findsOneWidget);
    expect(find.text('geoip:pl'), findsOneWidget);
    await tester.tap(find.text('Польша'));
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(const Size(320, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
    final sources = find.byType(DropdownButton<int>);
    expect(tester.getSize(sources).height,
        greaterThanOrEqualTo(kMinInteractiveDimension));
    await tester.tap(sources);
    await tester.pumpAndSettle();
    final items = tester.widget<DropdownButton<int>>(sources).items!;
    expect((items[items.length - 2].child as Text).data, 'Пользовательские');
    expect((items.last.child as Text).data, 'Только выбранные');
    expect(find.text('geoip_RU.dat'), findsNothing);
    await tester.tap(find.text('Countries'.tr).last);
    await tester.pumpAndSettle();
    expect(find.text('ext:geoip_RU.dat:ru'), findsOneWidget);
    await tester.tap(find.text('Россия'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply ({})'.trf([4])));
    await tester.pumpAndSettle();
    expect(
        result, '192.0.2.0/24\ngeoip:telegram\ngeoip:pl\next:geoip_RU.dat:ru');
  });

  testWidgets(
      'saved library values are reusable, validated and independent of drafts',
      (tester) async {
    SharedPreferences.setMockInitialValues({'orex_ray_language': 'ru'});
    await OrexL10n.load();
    Future<GeoDataController> load() async {
      final geo = (await tester.runAsync(
          () => GeoDataController.load(directoryOverride: Directory.current)))!;
      addTearDown(geo.dispose);
      return geo;
    }

    await tester.binding.setSurfaceSize(const Size(320, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? draft;
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> open() async {
      final controller = await load();
      await tester.pumpWidget(MaterialApp(
        theme: OrexTheme.light,
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      draft = await showDialog<String>(
                        context: context,
                        builder: (_) => FilterLibrary(
                            field: GeoField.domain,
                            controller: controller,
                            initial: 'manual.test'),
                      );
                    },
                    child: const Text('Open'),
                  ),
                )),
      ));
      await tap(find.text('Open'));
      expect(find.text('Россия .su'), findsOneWidget);
      final sources = find.byType(DropdownButton<int>);
      if (sources.evaluate().isNotEmpty) await tap(sources);
      await tap(find.text('Custom entries'.tr).last);
    }

    await open();
    await tap(find.text('Add to library'.tr));
    await tester.enterText(find.byType(TextFormField), 'regexp:[');
    await tap(find.text('Save'.tr));
    expect(find.text('Invalid value'.tr), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Example.org');
    await tester.enterText(find.byType(TextField).last, 'Example');
    await tap(find.text('Save'.tr));
    expect(find.text('domain:example.org'), findsOneWidget);
    final search = find.byType(TextField);
    await tester.enterText(search, 'example');
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets =
        FakeViewPadding(bottom: 540 * tester.view.devicePixelRatio);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('domain:example.org'), findsOneWidget);
    await tap(find.text('Cancel'.tr));
    expect(draft, isNull);
    await open();
    await tap(find.text('Add to library'.tr));
    await tester.enterText(find.byType(TextFormField), 'domain:example.org');
    await tap(find.text('Save'.tr));
    expect(find.text('Already in library'.tr), findsOneWidget);
    await tap(find.text('Cancel'.tr).last);
    await tap(find.text('Example'));
    await tap(find.byTooltip('Remove from library'.tr));
    await tap(find.text('Delete'.tr));
    expect(find.text('Example'), findsNothing);
    await tap(find.text('Apply ({})'.trf([2])));
    expect(draft, 'manual.test\ndomain:example.org');
    expect((await load()).libraryValues(GeoField.domain), isEmpty);
  });

  test('malformed library entries do not hide other entries or change routes',
      () async {
    SharedPreferences.setMockInitialValues({
      'orex_ray_geo_library_domain_v1': jsonEncode({
        'domain:example.org': 'Example',
        'regexp:[': 'Bad',
        'domain:test.org': 42,
      }),
    });
    final controller =
        await GeoDataController.load(directoryOverride: Directory.current);
    addTearDown(controller.dispose);
    expect(controller.libraryValues(GeoField.domain),
        {'domain:example.org': 'Example'});
    expect(controller.libraryValues(GeoField.ip), isEmpty);
    await expectLater(
        controller
            .saveLibraryValues(GeoField.ip, {'domain:example.org': 'Example'}),
        throwsFormatException);
    final settings = await ConnectionSettingsController.load();
    addTearDown(settings.dispose);
    expect(settings.connectionRules.single.field, GeoField.localNetworks);
  });

  for (final language in ['ru', 'ar']) {
    testWidgets('zone shortcut, bad input and cancel at 320px ($language)',
        (tester) async {
      SharedPreferences.setMockInitialValues({'orex_ray_language': language});
      await OrexL10n.load();
      final settings = await ConnectionSettingsController.load();
      addTearDown(settings.dispose);
      final geo = (await tester.runAsync(
          () => GeoDataController.load(directoryOverride: Directory.current)))!;
      addTearDown(geo.dispose);
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: language == 'ar' ? OrexTheme.light : OrexTheme.dark,
        home:
            Scaffold(body: GeoDataScreen(controller: geo, settings: settings)),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.2)),
          child: Directionality(
              textDirection:
                  language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
              child: child!),
        ),
      ));
      await tester.pumpAndSettle();
      final toggle = find.text('Use GeoData in routes'.tr);
      expect(find.text('Add rule'.tr), findsNothing);
      final first =
          tester.widget<SettingsSection>(find.byType(SettingsSection).first);
      expect(first.title, 'Status'.tr);
      await tester.scrollUntilVisible(toggle, 150,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final add = find.text('Add rule'.tr);
      await tester.scrollUntilVisible(add, 150,
          scrollable: find.byType(Scrollable).first);
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('filter-toggle-0')));
      expect(settings.orderedRules.first.enabled, isTrue);
      await tap(find.byType(PopupMenuButton<int>).first);
      await tap(find.text('Move down'.tr));
      expect(settings.orderedRules[1].field, GeoField.protocol);
      final start = tester.getCenter(find.text('Block BitTorrent'.tr));
      final end = tester.getCenter(find.text('Block ads'.tr));
      final drag = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 600));
      for (var step = 1; step <= 8; step++) {
        await drag.moveTo(Offset.lerp(start, end, step / 8)!);
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pumpAndSettle();
      await drag.up();
      await tester.pumpAndSettle();
      expect(settings.orderedRules.first.field, GeoField.protocol);
      await tap(add);
      await tester.enterText(find.byType(TextField).last, 'example.org');
      final action = find.byType(DropdownButtonFormField<GeoAction>);
      final field = find.byType(DropdownButtonFormField<GeoField>);
      expect(tester.getBottomLeft(action).dy,
          lessThan(tester.getTopLeft(field).dy));
      await tester.binding.setSurfaceSize(const Size(720, 680));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(action).dy, tester.getTopLeft(field).dy);
      await tester.binding.setSurfaceSize(const Size(320, 640));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(action).dy,
          lessThan(tester.getTopLeft(field).dy));
      expect(
          tester
              .widget<TextField>(find.byType(TextField).last)
              .controller!
              .text,
          'example.org');
      await tap(find.text('Filter library'.tr));
      await tester.enterText(find.byType(TextField).last, 'Россия');
      await tester.pumpAndSettle();
      expect(find.textContaining('.ru'), findsWidgets);
      if (language == 'ru') {
        expect(find.text('Россия .ru'), findsOneWidget);
        expect(find.text('Россия .рф'), findsOneWidget);
      }
      await tap(find.text(r'regexp:.*\.ru$'));
      await tap(find.text(r'regexp:.*\.xn--p1ai$'));
      await tap(find.text('Apply ({})'.trf([3])));
      await tap(find.text('Filter library'.tr));
      final sources = find.byType(DropdownButton<int>);
      if (sources.evaluate().isNotEmpty) await tap(sources);
      await tap(find.text('Selected only'.tr).last);
      await tap(find.text(r'regexp:.*\.ru$'));
      expect(find.text('Apply ({})'.trf([2])), findsOneWidget);
      await tap(find.text('Cancel'.tr).last);
      await tap(find.text('Save'.tr));
      expect(
          settings.orderedRules
              .firstWhere((r) => r.action == GeoAction.direct)
              .values,
          ['domain:example.org', r'regexp:.*\.ru$', r'regexp:.*\.xn--p1ai$']);
      await tap(find.textContaining('domain:example.org'));
      expect(
          tester
              .widget<TextField>(find.byType(TextField).last)
              .controller!
              .text,
          'domain:example.org\nregexp:.*\\.ru\$\nregexp:.*\\.xn--p1ai\$');
      await tester.enterText(find.byType(TextField).last, 'regexp:[');
      await tap(find.text('Save'.tr));
      expect(find.text('Check line {}'.trf([1])), findsOneWidget);
      await tap(find.text('Cancel'.tr));
      expect(
          settings.orderedRules
              .firstWhere((r) => r.action == GeoAction.direct)
              .values,
          ['domain:example.org', r'regexp:.*\.ru$', r'regexp:.*\.xn--p1ai$']);
      expect(tester.takeException(), isNull);
    });
  }
}
