import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orex_ray/core/egress/exit_location_refresh_coordinator.dart';
import 'package:orex_ray/core/profiles/latency_probe.dart';
import 'package:orex_ray/core/profiles/profiles_controller.dart';
import 'package:orex_ray/core/profiles/subscription_source.dart';
import 'package:orex_ray/core/settings/connection_settings_controller.dart';
import 'package:orex_ray/core/tunnel/tunnel_engine.dart';
import 'package:orex_ray/core/tunnel/tunnel_models.dart';
import 'package:orex_ray/features/home/home_screen.dart';
import 'package:orex_ray/features/home/tunnel_controller.dart';
import 'package:orex_ray/shared/widgets/address_privacy.dart';
import 'package:orex_ray/features/profiles/profiles_screen.dart';
import 'package:orex_ray/shared/theme/orex_theme.dart';
import 'package:orex_ray/shared/theme/orex_palette.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final (menuItem, pasteLabel, clipboardText) in [
    ('Импорт ссылки', 'Вставить из буфера', 'socks5://example.test:1080'),
    ('Импорт JSON Xray', 'Из буфера', '{"outbounds": []}'),
  ]) {
    testWidgets('D-pad can paste in $menuItem', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 569);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      SharedPreferences.setMockInitialValues({});
      final profiles = await ProfilesController.load();
      final settings = await ConnectionSettingsController.load(
        operatingSystem: 'android',
      );
      final tunnel = TunnelController(
        engine: const _ProfilesTestTunnelEngine(),
        profiles: profiles,
        settings: settings,
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': clipboardText};
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        tunnel.dispose();
        profiles.dispose();
        settings.dispose();
      });

      await tester.pumpWidget(MaterialApp(
        theme: OrexTheme.dark.copyWith(platform: TargetPlatform.android),
        home: Scaffold(body: ProfilesScreen(profiles: profiles, tunnel: tunnel)),
      ));
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      final option = find.text(menuItem).last;
      await tester.ensureVisible(option);
      final opensWithDpad = menuItem == 'Импорт ссылки';
      if (opensWithDpad) {
        Focus.of(tester.element(option)).requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
      } else {
        await tester.tap(option);
      }
      await tester.pumpAndSettle();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      final paste = find.text(pasteLabel);
      expect(Focus.of(tester.element(paste)).hasPrimaryFocus, isTrue);
      if (!opensWithDpad) {
        field.focusNode.requestFocus();
        tester.view.viewInsets = const FakeViewPadding(bottom: 180);
        await tester.pumpAndSettle();
      }

      expect(field.focusNode.hasPrimaryFocus, !opensWithDpad);
      if (!opensWithDpad) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      expect(field.focusNode.hasPrimaryFocus, isFalse);
      if (!Focus.of(tester.element(paste)).hasPrimaryFocus) {
        final focus = FocusManager.instance.primaryFocus!;
        final wrapped = tester.getCenter(paste).dy > focus.rect.bottom;
        await tester.sendKeyEvent(
          wrapped
              ? LogicalKeyboardKey.arrowDown
              : LogicalKeyboardKey.arrowRight,
        );
        await tester.pumpAndSettle();
      }
      expect(Focus.of(tester.element(paste)).hasPrimaryFocus, isTrue);
      expect(paste.hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(field.controller.text, clipboardText);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      if (!field.focusNode.hasPrimaryFocus) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
      }
      expect(field.focusNode.hasPrimaryFocus, isTrue);
      field.controller.value = const TextEditingValue(
        text: 'first\nsecond',
        selection: TextSelection.collapsed(offset: 0),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(field.focusNode.hasPrimaryFocus, isTrue);
      expect(field.controller.selection.extentOffset, 6);

      field.controller.text = clipboardText;
      final save = opensWithDpad;
      final dialogButton = find.text(save ? 'Сохранить' : 'Отмена');
      final buttonFocus = Focus.of(tester.element(dialogButton));
      buttonFocus.requestFocus();
      await tester.pumpAndSettle();
      expect(buttonFocus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(profiles.profiles, hasLength(save ? 1 : 0));
    });
  }

  testWidgets('manual profile form selects every supported outbound protocol',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: ProfilesScreen(profiles: profiles, tunnel: tunnel),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    // The QR action makes the bottom sheet scrollable at test dimensions.
    await tester.ensureVisible(find.text('Новый профиль'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Новый профиль'));
    await tester.pumpAndSettle();

    expect(find.text('Протокол'), findsOneWidget);
    final selector = find.byType(DropdownButtonFormField<OutboundProtocol>);
    expect(selector, findsOneWidget);

    await tester.tap(selector);
    await tester.pumpAndSettle();
    for (final protocol in OutboundProtocol.values) {
      expect(find.text(protocol.title), findsWidgets);
    }

    await tester.tap(find.text('SOCKS5').last);
    await tester.pumpAndSettle();

    expect(find.text('Имя пользователя (необязательно)'), findsOneWidget);
    expect(find.text('Пароль (необязательно)'), findsOneWidget);
  });

  testWidgets('compact profile and private home keep the original endpoint', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load(
      latencyProbe: _CountingProfilesLatencyProbe(
        const LatencyProbeResult.success(600),
      ),
    );
    final settings = await ConnectionSettingsController.load(operatingSystem: 'android');
    final profile = await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@192.0.2.1:443'
      '?encryption=none&security=none&type=tcp#private.example.org',
    );
    await profiles.refreshLatency(profile.id);
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });
    Future<void> show(bool hidden, Widget body) async {
      await tester.pumpWidget(MaterialApp(
        theme: OrexTheme.dark,
        builder: (_, child) => AddressPrivacy(enabled: hidden, child: child!),
        home: Scaffold(body: body),
      ));
      await tester.pumpAndSettle();
    }
    final list = ProfilesScreen(profiles: profiles, tunnel: tunnel);
    await show(false, list);
    final endpoint = find.text('${profile.endpoint} · ${profile.protocol} · ${profile.transportLabel}');
    expect(endpoint, findsOneWidget);
    expect(tester.widget<Text>(endpoint).maxLines, 1);
    final tile = find.ancestor(of: endpoint, matching: find.byType(ListTile));
    expect(tester.getSize(tile).height, lessThanOrEqualTo(80));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final compact = find.text('${profile.protocol} · ${profile.transportLabel}');
    for (final width in [360.0, 790.0]) {
      await tester.binding.setSurfaceSize(Size(width, 720));
      await tester.pumpAndSettle();
      final label = width == 360 ? compact : endpoint;
      expect(label, findsOneWidget);
      final row = find.ancestor(of: label, matching: find.byType(ListTile));
      final menu = find.descendant(
          of: row, matching: find.byType(PopupMenuButton<String>));
      final ping = find.descendant(of: row, matching: find.text('600 мс'));
      expect(tester.getCenter(ping).dy, closeTo(tester.getCenter(menu).dy, 1));
      expect(tester.getRect(menu).left - tester.getRect(ping).right,
          inInclusiveRange(0, 12));
      expect(tester.getSize(menu).width, greaterThanOrEqualTo(48));
    }
    await show(true, list);
    expect(find.textContaining('192.0.2.1'), findsNothing);
    expect(find.textContaining('private.example.org'), findsNothing);
    expect(compact, findsOneWidget);
    await show(true, HomeScreen(tunnel:tunnel));
    expect(find.textContaining('192.0.2.1'), findsNothing);
    expect(find.textContaining('private.example.org'), findsNothing);
    await show(false, list);
    expect(endpoint, findsOneWidget);
    expect(profiles.exportXrayJson(profileId: profile.id), contains('192.0.2.1'));

    // At the same width, only the longer endpoint should be omitted.
    final longHost = '${'long-server-name.' * 5}example.org';
    await profiles.importVlessLink(
      'vless://22222222-2222-4222-8222-222222222222@$longHost:443'
      '?encryption=none&security=none&type=tcp#Long',
    );
    await tester.pumpAndSettle();
    expect(endpoint, findsOneWidget);
    expect(compact, findsOneWidget);
    expect(find.textContaining(longHost), findsNothing);
  });

  testWidgets('long profile names keep the power button and ping target stable',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final probe = _CountingProfilesLatencyProbe(
      const LatencyProbeResult.success(47),
    );
    final profiles = await ProfilesController.load(latencyProbe: probe);
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'android',
    );
    final short = await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@one.example:443'
      '?encryption=none&security=none&type=tcp#Short',
    );
    final long = await profiles.importVlessLink(
      'vless://22222222-2222-4222-8222-222222222222@two.example:443'
      '?encryption=none&security=none&type=tcp#${'LongName' * 32}',
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
      egressRefreshPolicy: const ExitLocationRefreshPolicy.disabled(),
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
      return tester.binding.setSurfaceSize(null);
    });

    Future<void> show(Widget body) async {
      await tester.pumpWidget(MaterialApp(
        theme: OrexTheme.dark.copyWith(platform: TargetPlatform.android),
        home: Scaffold(body: body),
      ));
      await tester.pumpAndSettle();
    }

    for (final width in [360.0, 1000.0]) {
      await tester.binding.setSurfaceSize(Size(width, 840));
      await profiles.select(short.id);
      await show(HomeScreen(tunnel: tunnel));
      final button = find.bySemanticsLabel('Подключить OrexRay');
      final before = tester.getRect(button);
      await profiles.select(long.id);
      await tester.pumpAndSettle();
      expect(tester.getRect(button), before);
      final ready = tester.widget<Text>(find.textContaining('Готовы подключить'));
      expect(ready.maxLines, 1);
      expect(ready.overflow, TextOverflow.ellipsis);
    }

    await tester.binding.setSurfaceSize(const Size(360, 840));
    await profiles.select(short.id);
    await show(ProfilesScreen(profiles: profiles, tunnel: tunnel));
    Finder row(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(ListTile));
    expect(tester.getSize(row(long.name)).height,
        tester.getSize(row(short.name)).height);
    final text = find.descendant(of: row(long.name), matching: find.text('- мс'));
    final target = find.ancestor(of: text, matching: find.byType(TextButton));
    Rect badgeBounds(Finder label) => tester.getRect(
          find.ancestor(of: label, matching: find.byType(Container)).first,
        );
    final badge = badgeBounds(text);
    final ink = find.ancestor(of: text, matching: find.byType(InkWell)).first;
    expect(tester.getRect(ink), badge);
    final bounds = tester.getRect(target);
    expect(bounds.height, greaterThanOrEqualTo(kMinInteractiveDimension));
    expect(bounds.width, greaterThanOrEqualTo(kMinInteractiveDimension));
    expect(badge.height, lessThan(bounds.height));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(badge.center);
    await tester.pumpAndSettle();
    expect(tester.getRect(ink), badge);
    await mouse.removePointer();
    final edge = bounds.topCenter + const Offset(0, 2);
    expect(badge.contains(edge), isFalse);
    final before = probe.calls;
    await tester.tapAt(edge);
    await tester.pumpAndSettle();
    expect(probe.calls, before + 1);
    expect(profiles.selectedTarget?.id, short.id);
    Rect measured(int ms) => badgeBounds(find.descendant(
          of: row(long.name),
          matching: find.text('$ms мс'),
        ));
    expect(measured(47).width, closeTo(badge.width, 0.1));
    probe.result = const LatencyProbeResult.success(7);
    await profiles.refreshLatency(long.id);
    await tester.pumpAndSettle();
    expect(measured(7).width, closeTo(badge.width, 0.1));
    probe.result = const LatencyProbeResult.success(147);
    await profiles.refreshLatency(long.id);
    await tester.pumpAndSettle();
    expect(measured(147).width, greaterThan(badge.width));
    expect(tester.takeException(), isNull);
  });

  testWidgets('duplicate profile names show distinct stable IDs',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    final first = await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@same.example:443'
      '?encryption=none&security=none&type=tcp#Duplicate-name',
    );
    final second = await profiles.importVlessLink(
      'vless://22222222-2222-4222-8222-222222222222@same.example:443'
      '?encryption=none&security=none&type=tcp#Duplicate-name',
    );
    expect(first.id, isNot(second.id));
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(MaterialApp(
      theme: OrexTheme.dark,
      home: ProfilesScreen(profiles: profiles, tunnel: tunnel),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Duplicate-name'), findsNWidgets(2));
    expect(find.byKey(ValueKey('duplicate-profile-id-${first.id}')),
        findsOneWidget);
    expect(find.byKey(ValueKey('duplicate-profile-id-${second.id}')),
        findsOneWidget);
    final firstBadge = tester.widget<Text>(
      find.byKey(ValueKey('duplicate-profile-id-${first.id}')),
    );
    final secondBadge = tester.widget<Text>(
      find.byKey(ValueKey('duplicate-profile-id-${second.id}')),
    );
    expect(firstBadge.data, isNot(secondBadge.data));
  });

  testWidgets('copies selected Xray profiles as a JSON array', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@copy-all.example:443'
      '?encryption=none&security=none&type=tcp#Copy-all',
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? clipboardText;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Copy-all'));
    await tester.pumpAndSettle();
    expect(find.text('СЕРВЕРЫ'), findsOneWidget);
    expect(find.text('ВЫДЕЛЕНО'), findsOneWidget);
    expect(find.byTooltip('Готово'), findsOneWidget);
    expect(find.byTooltip('Удалить'), findsOneWidget);
    await tester.tap(find.byTooltip('Экспорт'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Копировать массив JSON'));
    await tester.pump();

    expect(clipboardText, isNotNull);
    final decoded = jsonDecode(clipboardText!);
    expect(decoded, isA<List>());
    expect(decoded as List, hasLength(1));
  });

  testWidgets('long press selection exposes bulk actions and direct drag',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@example.com:443'
      '?encryption=none&security=none&type=tcp#Bulk-actions',
    );
    await profiles.importVlessLink(
      'vless://22222222-2222-4222-8222-222222222222@example.net:443'
      '?encryption=none&security=none&type=tcp#Bulk-actions-2',
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final hold = await tester.startGesture(
      tester.getCenter(find.text('Bulk-actions')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await hold.up();
    await tester.pumpAndSettle();
    expect(find.text('СЕРВЕРЫ'), findsOneWidget);
    expect(find.text('ВЫДЕЛЕНО'), findsOneWidget);
    expect(find.byTooltip('Готово'), findsOneWidget);
    expect(find.byTooltip('Удалить'), findsOneWidget);
    expect(find.byTooltip('Пинг'), findsOneWidget);
    expect(find.byTooltip('Экспорт'), findsOneWidget);
    expect(find.byTooltip('Удалить'), findsOneWidget);
    expect(find.byTooltip('Выбрать все'), findsOneWidget);
    expect(find.byTooltip('Готово'), findsOneWidget);
    expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing);
    expect(
      find.descendant(
        of: find.byTooltip('Готово'),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );

    final drag = await tester.startGesture(
      tester.getCenter(find.text('Bulk-actions')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await drag.moveBy(const Offset(0, 150));
    await tester.pump(const Duration(milliseconds: 32));
    await drag.moveBy(const Offset(0, 80));
    await tester.pump(const Duration(milliseconds: 32));
    await drag.up();
    await tester.pumpAndSettle();
    expect(profiles.profiles.last.name, 'Bulk-actions');

    final selectAllButton = find.byTooltip('Выбрать все');
    final doneButton = find.byTooltip('Готово');
    expect(
      tester.getTopLeft(doneButton).dx,
      greaterThan(tester.getTopLeft(selectAllButton).dx),
    );
  });

  testWidgets('long press on a group selects its profiles and keeps balancers visible',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    final first = await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@one.example:443?encryption=none&security=none&type=tcp#One-group',
    );
    final second = await profiles.importVlessLink(
      'vless://22222222-2222-4222-8222-222222222222@two.example:443?encryption=none&security=none&type=tcp#Two-group',
    );
    await profiles.setProfilesGroup([first.id, second.id], 'Работа');
    await profiles.saveBalancer(
      name: 'Pool-visible',
      memberIds: [first.id],
      strategy: BalancerStrategy.random,
      probeUrl: 'https://www.gstatic.com/generate_204',
      probeIntervalSeconds: 30,
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Работа'));
    await tester.pumpAndSettle();

    expect(find.text('ВЫДЕЛЕНО'), findsOneWidget);
    expect(find.text('Pool-visible'), findsOneWidget);
    final checked = tester
        .widgetList<Checkbox>(find.byType(Checkbox))
        .where((checkbox) => checkbox.value == true)
        .length;
    expect(checked, greaterThanOrEqualTo(3));
  });

  testWidgets('subscription selection stays separate and exports source URL',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const subscriptionUrl = 'https://sub.example/user-token';
    const subscribed =
        'vless://aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa@sub.example:443'
        '?encryption=none&security=none&type=tcp#Subscribed-node';
    final source = _ProfilesSubscriptionSource(
      const SubscriptionFetchResult(
        body: subscribed,
        profileTitle: 'Test subscription',
      ),
    );
    final probe = _CountingProfilesLatencyProbe(
      const LatencyProbeResult.success(63),
    );
    final profiles = await ProfilesController.load(
      subscriptionSource: source, latencyProbe: probe,
    );
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@manual.example:443'
      '?encryption=none&security=none&type=tcp#Manual-node',
    );
    await profiles.importSubscription(subscriptionUrl);
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? clipboardText;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Test subscription'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Удалить подписки'), findsOneWidget);
    expect(find.byTooltip('Пинг'), findsOneWidget);
    await tester.tap(find.byTooltip('Пинг'));
    await tester.pumpAndSettle();
    expect(probe.calls, 1);
    expect(profiles.profiles.singleWhere(
      (profile) => profile.name == 'Subscribed-node',
    ).latencyMs, 63);
    expect(find.byTooltip('Группа'), findsNothing);
    expect(find.text('Manual-node'), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);

    await tester.tap(find.byTooltip('Экспорт'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Скопировать исходную ссылку'));
    await tester.pump();
    expect(clipboardText, subscriptionUrl);

    await tester.tap(find.byTooltip('Готово'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Manual-node'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Manual-node'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Группа'), findsOneWidget);
    expect(find.byTooltip('Удалить подписки'), findsNothing);
  });

  testWidgets('subscription summary does not repeat its host title',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const subscribed =
        'vless://aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa@node.example:443'
        '?encryption=none&security=none&type=tcp#Node';
    final source = _ProfilesSubscriptionSource(
      const SubscriptionFetchResult(
        body: subscribed,
        profileTitle: 'net4.su',
      ),
    );
    final profiles = await ProfilesController.load(subscriptionSource: source);
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    await profiles.importSubscription('https://net4.su/subscription');
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('net4.su'), findsOneWidget);
    expect(find.textContaining('обновлено сейчас'), findsOneWidget);
    expect(find.textContaining('серверы обновлены'), findsNothing);
  });

  testWidgets('subscription keeps raw provider notices beside structured links',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const subscribed = '''
vless://aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa@localhost:80?encryption=none&security=none&type=tcp#📅 Осталось: 23 дня
vless://bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb@127.0.0.1:8443?encryption=none&security=none&type=tcp#🟢 Остаток трафика LTE: 80/80GB
vless://cccccccc-cccc-4ccc-8ccc-cccccccccccc@real.example:443?encryption=none&security=none&type=tcp#Real-node
''';
    final source = _ProfilesSubscriptionSource(
      const SubscriptionFetchResult(
        body: subscribed,
        profileTitle: 'Provider subscription',
        supportUrl: 'https://support.example/help',
      ),
    );
    final profiles = await ProfilesController.load(subscriptionSource: source);
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    await profiles.importSubscription('https://sub.example/provider');
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
        '📅 Осталось: 23 дня · 🟢 Остаток трафика LTE: 80/80GB',
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(OutlinedButton, 'Поддержка'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.byTooltip('Действия подписки'));
    await tester.pumpAndSettle();
    expect(find.text('Поддержка'), findsOneWidget);
  });

  testWidgets('profile header action height stays stable on Android selection',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(800, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'android',
    );
    await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@height.example:443'
      '?encryption=none&security=none&type=tcp#Header-height',
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark.copyWith(platform: TargetPlatform.android),
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Size actionSize(String tooltip) => tester.getSize(
          find.descendant(
            of: find.byTooltip(tooltip),
            matching: find.byType(OutlinedButton),
          ),
        );

    expect(actionSize('Добавить профиль').height, 40);
    expect(actionSize('Проверить пинг').height, 40);

    await tester.longPress(find.text('Header-height'));
    await tester.pumpAndSettle();

    for (final tooltip in ['Пинг', 'Экспорт', 'Группа']) {
      expect(actionSize(tooltip).height, 40);
    }
  });

  testWidgets('profile header action buttons never wrap into multiple rows',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(740, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@header.example:443'
      '?encryption=none&security=none&type=tcp#Header-actions',
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    Future<void> pumpAt(double width) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      await tester.pumpWidget(
        MaterialApp(
          theme: OrexTheme.dark,
          home: Scaffold(
            body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final width in [740.0, 620.0, 500.0, 380.0, 300.0, 240.0]) {
      await pumpAt(width);
      final add = tester.getRect(find.byTooltip('Добавить профиль'));
      final ping = tester.getRect(find.byTooltip('Проверить пинг'));
      expect(add.top, closeTo(ping.top, 1), reason: 'width=$width');
      expect(add.height, closeTo(40, 1));
      expect(ping.height, closeTo(40, 1));
      expect(tester.takeException(), isNull, reason: 'width=$width');
    }
  });

  testWidgets('selection header keeps a single line at narrow widths',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(760, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@selection.example:443'
      '?encryption=none&security=none&type=tcp#Header-selection',
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Header-selection'));
    await tester.pumpAndSettle();

    for (final width in [760.0, 650.0, 500.0, 400.0, 320.0, 280.0]) {
      await tester.binding.setSurfaceSize(Size(width, 700));
      await tester.pumpAndSettle();
      final actions = [
        find.byTooltip('Пинг'),
        find.byTooltip('Экспорт'),
        find.byTooltip('Группа'),
        find.byTooltip('Удалить'),
        find.byTooltip('Выбрать все'),
        find.byTooltip('Готово'),
      ];
      final tops = <double>[];
      for (final action in actions) {
        expect(action, findsOneWidget);
        tops.add(tester.getRect(action).top);
      }
      for (final top in tops.skip(1)) {
        expect(top, closeTo(tops.first, 1), reason: 'width=$width');
      }
      expect(tester.takeException(), isNull, reason: 'width=$width');
    }
  });

  testWidgets('profile tab switches target while VPN is active',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'android',
    );
    final first = await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@first.example:443'
      '?encryption=none&security=none&type=tcp#First-active',
    );
    final second = await profiles.createProfile(
      TunnelProfile(
        id: 'second-active',
        name: 'Second-active',
        address: 'second.example',
        port: 443,
        userId: '22222222-2222-4222-8222-222222222222',
      ),
    );
    await profiles.select(first.id);
    final engine = _MutableProfilesTestTunnelEngine();
    final tunnel = TunnelController(
      engine: engine,
      profiles: profiles,
      settings: settings,
      egressRefreshPolicy: const ExitLocationRefreshPolicy.disabled(),
      routeLatencyProbe: _FixedProfilesRouteLatencyProbe(
        const LatencyProbeResult.unavailable(),
      ),
      routeProbeStartupDelay: Duration.zero,
      operatingSystem: 'android',
    );
    await tunnel.connect();
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(second.name));
    await tester.pump();
    await tester.pump(Duration.zero);

    // The screen owns the gesture/optimistic-selection contract. The full
    // asynchronous STOP -> persistence -> START transaction is covered by
    // tunnel_controller_test.dart where selectTarget() can be awaited
    // directly. A widget onTap callback intentionally does not expose that
    // Future to WidgetTester, so waiting for the whole native transaction
    // here makes this test dependent on fake-async/plugin scheduling.
    expect(profiles.selectedTarget?.id, second.id);
    expect(engine.stopCalls, 1);
    expect(
      find.textContaining('Сменить профиль при активном VPN можно на главном экране'),
      findsNothing,
    );
  });

  testWidgets('create menu no longer contains profile export', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Экспорт JSON Xray'), findsNothing);
  });

  testWidgets('copies one profile as a single Xray JSON object', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@copy-one.example:443'
      '?encryption=none&security=none&type=tcp#Copy-one',
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? clipboardText;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Экспорт JSON Xray'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Копировать JSON'));
    await tester.pump();

    expect(clipboardText, isNotNull);
    final decoded = jsonDecode(clipboardText!);
    expect(decoded, isA<Map>());
    expect((decoded as Map)['outbounds'], isA<List>());
  });

  testWidgets('copies one edited profile as a share-link', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    final original = await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@copy-one.example:443'
      '?encryption=none&security=none&type=tcp#Copy-one',
    );
    await profiles.updateProfile(
      original.copyWith(address: 'edited.example', name: 'Edited'),
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? clipboardText;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: Scaffold(
          body: ProfilesScreen(profiles: profiles, tunnel: tunnel),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Экспорт JSON Xray'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Скопировать ссылку'));
    await tester.pump();

    expect(clipboardText, startsWith('vless://'));
    expect(clipboardText, contains('edited.example:443'));
    expect(clipboardText, isNot(contains('copy-one.example:443')));
  });

  testWidgets('busy ping check keeps the static icon in profiles',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final probe = _PendingProfilesLatencyProbe();
    final profiles = await ProfilesController.load(latencyProbe: probe);
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'linux',
    );
    await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@example.com:443'
      '?encryption=none&security=none&type=tcp#Test',
    );
    final tunnel = TunnelController(
      engine: const _ProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    final refresh = tunnel.refreshAllLatencies();
    await tester.pump();
    expect(tunnel.refreshingLatency, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: ProfilesScreen(profiles: profiles, tunnel: tunnel),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.network_ping_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    probe.complete(const LatencyProbeResult.success(123));
    await refresh;
  });

  testWidgets(
      'active VPN list keeps saved direct pings and disables other refreshes',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final directProbe = _CountingProfilesLatencyProbe(
      const LatencyProbeResult.success(600),
    );
    final profiles = await ProfilesController.load(latencyProbe: directProbe);
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'windows',
    );
    final active = await profiles.importVlessLink(
      'vless://11111111-1111-4111-8111-111111111111@active.example:443'
      '?encryption=none&security=none&type=tcp#Active',
    );
    await profiles.refreshLatency(active.id);
    final inactive = await profiles.createProfile(
      TunnelProfile(
        id: 'inactive-profile',
        name: 'Inactive',
        address: 'inactive.example',
        port: 443,
        userId: '22222222-2222-4222-8222-222222222222',
        latencyMs: 1000,
        pingStatus: PingStatus.success,
      ),
    );
    final balancer = await profiles.saveBalancer(
      name: 'Pool',
      memberIds: [active.id, inactive.id],
      strategy: BalancerStrategy.random,
      probeUrl: 'https://www.gstatic.com/generate_204',
      probeIntervalSeconds: 30,
    );
    final tunnel = TunnelController(
      engine: _MutableProfilesTestTunnelEngine(),
      profiles: profiles,
      settings: settings,
      egressRefreshPolicy: const ExitLocationRefreshPolicy.disabled(),
      routeLatencyProbe: _FixedProfilesRouteLatencyProbe(
        const LatencyProbeResult.success(123),
      ),
      routeProbeStartupDelay: Duration.zero,
      operatingSystem: 'windows',
    );
    addTearDown(() {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
    });

    await tunnel.setMode(ConnectionMode.vpnTun);
    await tunnel.connect();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tunnel.refreshSelectedLatency();

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: ProfilesScreen(profiles: profiles, tunnel: tunnel),
      ),
    );
    await tester.pump();

    expect(find.text('123 мс'), findsNothing);
    expect(find.text('600 мс'), findsNWidgets(2));
    expect(find.text('1000 мс'), findsOneWidget);
    for (final theme in [
      OrexTheme.dark,
      OrexTheme.light,
      OrexTheme.withColors(Brightness.light, const {
        'surface': Color(0xfffafafa),
        'accent': Color(0xffffd209),
        'danger': Color(0xff9a0381),
      }),
    ]) {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        themeAnimationDuration: Duration.zero,
        home: ProfilesScreen(profiles: profiles, tunnel: tunnel),
      ));
      await tester.pump();
      final palette = OrexPalette.of(tester.element(find.byType(ProfilesScreen)));
      for (final (label, status) in [
        ('600 мс', palette.accent),
        ('1000 мс', palette.danger),
      ]) {
        final badges = find.text(label);
        expect(badges, findsWidgets);
        for (var i = 0; i < badges.evaluate().length; i++) {
          final text = tester.widget<Text>(badges.at(i));
          final container = tester.widget<Container>(find
              .ancestor(of: badges.at(i), matching: find.byType(Container))
              .first);
          final tint = (container.decoration! as BoxDecoration).color!;
          expect(tint, status.withValues(alpha: 0.12));
          final background = Color.alphaBlend(tint, palette.surface);
          final fg = Color.alphaBlend(text.style!.color!, background);
          final ratio = (fg.computeLuminance() + 0.05) /
              (background.computeLuminance() + 0.05);
          expect(ratio < 1 ? 1 / ratio : ratio, greaterThanOrEqualTo(4.5));
        }
      }
    }
    expect(tunnel.canRefreshTargetLatency(active.id), isTrue);
    expect(tunnel.canRefreshTargetLatency(inactive.id), isFalse);
    expect(tunnel.canRefreshTargetLatency(balancer.id), isFalse);

    await tester.tap(find.text('1000 мс'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(profiles.selectedTarget?.id, active.id);
    expect(tunnel.snapshot.profile?.id, active.id);
    await tunnel.refreshProfileLatency(inactive.id);
    expect(directProbe.calls, 1);

    // Cancel the Windows desktop ping timer before flutter_test checks for
    // leaked fake timers at the end of the widget test.
    await tunnel.disconnect();
    await tester.pump();
  });
}

class _ProfilesSubscriptionSource extends SubscriptionSource {
  _ProfilesSubscriptionSource(this.response);

  final SubscriptionFetchResult response;

  @override
  Future<SubscriptionFetchResult> loadUrl(
    String value, {
    String userAgent = 'OrexRay/Subscription',
  }) async =>
      response;
}

class _CountingProfilesLatencyProbe extends LatencyProbe {
  _CountingProfilesLatencyProbe(this.result);

  LatencyProbeResult result;
  int calls = 0;

  @override
  Future<LatencyProbeResult> measure(TunnelProfile profile) async {
    calls++;
    return result;
  }
}

class _PendingProfilesLatencyProbe extends LatencyProbe {
  final Completer<LatencyProbeResult> _result = Completer();

  @override
  Future<LatencyProbeResult> measure(TunnelProfile profile) => _result.future;

  void complete(LatencyProbeResult result) => _result.complete(result);
}

class _FixedProfilesRouteLatencyProbe extends TunnelRouteLatencyProbe {
  _FixedProfilesRouteLatencyProbe(this.result);

  final LatencyProbeResult result;

  @override
  Future<LatencyProbeResult> measure({
    required int httpPort,
    Uri? probeUri,
  }) async =>
      result;
}

class _ProfilesTestTunnelEngine implements TunnelEngine {
  const _ProfilesTestTunnelEngine();

  @override
  TunnelSnapshot get current => const TunnelSnapshot(
        status: TunnelStatus.disconnected,
        stats: TrafficStats(),
      );

  @override
  Stream<TunnelSnapshot> get snapshots => const Stream.empty();

  @override
  Set<ConnectionMode> get supportedModes => const {ConnectionMode.localProxy};

  @override
  Future<void> start(TunnelTarget profile, ConnectionMode mode) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class _MutableProfilesTestTunnelEngine implements TunnelEngine {
  int stopCalls = 0;
  final List<String> startedTargets = <String>[];

  TunnelSnapshot _current = const TunnelSnapshot(
    status: TunnelStatus.disconnected,
    stats: TrafficStats(),
  );

  @override
  TunnelSnapshot get current => _current;

  @override
  Stream<TunnelSnapshot> get snapshots => const Stream.empty();

  @override
  Set<ConnectionMode> get supportedModes => const {
        ConnectionMode.vpnTun,
        ConnectionMode.localProxy,
        ConnectionMode.systemProxy,
      };

  @override
  Future<void> start(TunnelTarget profile, ConnectionMode mode) async {
    startedTargets.add(profile.id);
    _current = TunnelSnapshot(
      status: TunnelStatus.connected,
      mode: mode,
      profile: profile,
      stats: const TrafficStats(),
    );
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _current = TunnelSnapshot(
      status: TunnelStatus.disconnected,
      mode: _current.mode,
      profile: _current.profile,
      stats: const TrafficStats(),
    );
  }

  @override
  Future<void> dispose() async {}
}
