import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orex_ray/core/app_version.dart';
import 'package:orex_ray/core/apps/app_routing_controller.dart';
import 'package:orex_ray/core/geodata/geodata_controller.dart';
import 'package:orex_ray/core/profiles/profiles_controller.dart';
import 'package:orex_ray/core/settings/connection_settings_controller.dart';
import 'package:orex_ray/core/tunnel/tunnel_engine.dart';
import 'package:orex_ray/core/tunnel/tunnel_models.dart';
import 'package:orex_ray/core/update/orexray_updates.dart';
import 'package:orex_ray/features/home/tunnel_controller.dart';
import 'package:orex_ray/features/settings/more_screen.dart';
import 'package:orex_ray/features/shell/app_shell.dart';
import 'package:orex_ray/shared/theme/orex_palette.dart';
import 'package:orex_ray/shared/theme/orex_theme.dart';
import 'package:orex_ray/shared/theme/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'mobile back returns to home after a tab and dismisses dialogs first',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues({});
      final profiles = await ProfilesController.load();
      final settings = await ConnectionSettingsController.load(
        operatingSystem: 'android',
      );
      final theme = await ThemeController.load();
      final appRouting = await AppRoutingController.load();
      final updates = await OrexRayUpdates.create(OrexAppVersion.fallback);
      final geoData = (await tester.runAsync(
        () => GeoDataController.load(directoryOverride: Directory.current),
      ))!;
      final tunnel = TunnelController(
        engine: const _TestTunnelEngine(),
        profiles: profiles,
        settings: settings,
      );
      addTearDown(() async {
        tunnel.dispose();
        profiles.dispose();
        settings.dispose();
        theme.dispose();
        appRouting.dispose();
        geoData.dispose();
        updates.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: OrexTheme.dark,
          home: AppShell(
            tunnel: tunnel,
            profiles: profiles,
            theme: theme,
            settings: settings,
            appRouting: appRouting,
            geoData: geoData,
            appVersion: const OrexAppVersion(
              version: '0.7.1',
              buildNumber: '14',
              buildRevision: '0123456789abcdef0123456789abcdef01234567',
            ),
            updates: updates,
          ),
        ),
      );
      await tester.pump();

      // A cold start in mobile layout must never mount the desktop sidebar.
      // It used to be kept in the Stack with an offscreen AnimatedSlide and
      // could briefly flash over the content as startup metrics settled.
      expect(
        find.byKey(const ValueKey('desktop-side-navigation-panel')),
        findsNothing,
      );

      final addProfile = find.widgetWithText(FilledButton, 'Добавить профиль');
      await tester.ensureVisible(addProfile);
      await tester.pumpAndSettle();
      await tester.tap(addProfile);
      await tester.pumpAndSettle();
      expect(_mobileNavigationBar(tester).selectedIndex, 1);
      expect(find.text('Серверы, пинг и балансировщики Xray'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_mobileNavigationBar(tester).selectedIndex, 0);

      await _tapMobileTab(tester, 'Подключение');
      expect(_mobileNavigationBar(tester).selectedIndex, 2);
      await tester.tap(find.text('SOCKS5'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AlertDialog), findsNothing);
      expect(_mobileNavigationBar(tester).selectedIndex, 2);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_mobileNavigationBar(tester).selectedIndex, 0);

      await _tapMobileTab(tester, 'Подключение');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.arrowLeft,
      );
      await tester.pump();
      expect(_mobileNavigationBar(tester).selectedIndex, 0);

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var exitCalls = 0;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.pop') exitCalls++;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.arrowLeft,
      );
      expect(exitCalls, 1);

      await _tapMobileTab(tester, 'Ещё');
      final more = find.byType(MoreScreen);
      for (final title in [
        if (!Platform.isWindows) 'Приложения',
        'Сеть',
        'GeoData',
        'Фоновая работа',
        'Интерфейс',
        'Диагностика',
        'О приложении',
      ]) {
        final tile = find.descendant(of: more, matching: find.text(title));
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(more.hitTestable(), findsNothing);

        if (title == 'Диагностика') {
          final slider = find.byType(Slider).first;
          await tester.ensureVisible(slider);
          await tester.drag(slider, const Offset(300, 0));
          await tester.pumpAndSettle();
          expect(settings.statsIntervalSeconds, 30);

          final dropdown = find.byType(DropdownButton<String>);
          await tester.ensureVisible(dropdown);
          final palette = OrexPalette.of(tester.element(dropdown));
          final menu = tester.widget<DropdownButton<String>>(dropdown);
          expect(menu.dropdownColor, palette.surface);
          expect(menu.style?.color, palette.text);
        }

        if (title == 'О приложении') {
          final version = tester.widget<ListTile>(
            find.ancestor(
              of: find.textContaining('0123456'),
              matching: find.byType(ListTile),
            ),
          );
          expect(version.subtitle, isA<Text>());
          expect(version.isThreeLine, isNot(isTrue));
          expect(version.trailing, isNull);
          expect(version.onTap, isNotNull);

          final toggle =
              find.byKey(const ValueKey('orexray-automatic-update-offers'));
          final manualTile =
              find.byKey(const ValueKey('orexray-check-updates'));
          await tester.ensureVisible(toggle);
          expect(tester.getTopLeft(toggle).dy,
              greaterThan(tester.getTopLeft(manualTile).dy));
          final updateOffers = tester.widget<SwitchListTile>(toggle);
          expect(updateOffers.secondary, isA<Icon>());
          expect(updateOffers.subtitle, isA<Text>());
          await tester.tap(toggle);
          await tester.pump();
          expect(updates.automaticOffersEnabled, isFalse);
          final manual = tester.widget<ListTile>(
            manualTile,
          );
          expect(manual.onTap, isNotNull);
        }

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(more.hitTestable(), findsOneWidget);
        expect(_mobileNavigationBar(tester).selectedIndex, 3);
      }
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(_mobileNavigationBar(tester).selectedIndex, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
    timeout: const Timeout(Duration(seconds: 20)),
  );
  testWidgets('sidebar remains at 660 and moves below at 659', (tester) async {
    await tester.binding.setSurfaceSize(const Size(820, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    SharedPreferences.setMockInitialValues({});
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'windows',
    );
    final theme = await ThemeController.load();
    final appRouting = await AppRoutingController.load();
    final geoData = (await tester.runAsync(
      () => GeoDataController.load(directoryOverride: Directory.current),
    ))!;
    final tunnel = TunnelController(
      engine: const _TestTunnelEngine(),
      profiles: profiles,
      settings: settings,
    );
    addTearDown(() async {
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
      theme.dispose();
      appRouting.dispose();
      geoData.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: OrexTheme.dark,
        home: AppShell(
          tunnel: tunnel,
          profiles: profiles,
          theme: theme,
          settings: settings,
          appRouting: appRouting,
          geoData: geoData,
          appVersion: OrexAppVersion.fallback,
        ),
      ),
    );
    await tester.pump();

    final home = find.byKey(const ValueKey('desktop-nav-Главная'));
    final profilesNav = find.byKey(const ValueKey('desktop-nav-Профили'));
    expect(home, findsOneWidget);
    expect(profilesNav, findsOneWidget);
    expect(tester.getRect(home).height, 58);
    expect(tester.getRect(profilesNav).height, 58);
    expect(
      tester.getRect(profilesNav).top - tester.getRect(home).bottom,
      4,
    );

    final addProfile = find.widgetWithText(FilledButton, 'Добавить профиль');
    await tester.ensureVisible(addProfile);
    await tester.pumpAndSettle();
    await tester.tap(addProfile);
    await tester.pumpAndSettle();
    expect(find.text('Серверы, пинг и балансировщики Xray'), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(660, 800));
    await tester.pumpAndSettle();
    // At exactly 660 px the home cards already stack, but side navigation is
    // still interactive.  The app should not waste horizontal space by
    // switching to bottom navigation yet.
    await tester.tap(home);
    await tester.pumpAndSettle();
    final hero = find.text('Белочка пока без маршрута');
    final profile = find.text('Нет активного профиля');
    expect(hero, findsOneWidget);
    expect(profile, findsOneWidget);
    expect((tester.getCenter(hero).dx - tester.getCenter(profile).dx).abs(),
        lessThan(10));
    await tester.tap(profilesNav);
    await tester.pumpAndSettle();
    expect(find.text('Серверы, пинг и балансировщики Xray'), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(659, 800));
    await tester.pumpAndSettle();
    // A real desktop -> mobile resize keeps the sidebar for its exit motion.
    expect(
      find.byKey(const ValueKey('desktop-side-navigation-panel')),
      findsOneWidget,
    );
    // Desktop destinations stay mounted for animation, but bottom navigation
    // becomes the interactive navigation surface below the shell breakpoint.
    final bottom = find.byType(NavigationBar);
    expect(bottom, findsOneWidget);
    await _tapMobileTab(tester, 'Главная');
    expect(_mobileNavigationBar(tester).selectedIndex, 0);
    await _tapMobileTab(tester, 'Профили');
    expect(_mobileNavigationBar(tester).selectedIndex, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

}

Future<void> _tapMobileTab(WidgetTester tester, String label) async {
  final tab = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
  expect(tab, findsOneWidget);
  await tester.tap(tab);
  await tester.pump();
}

NavigationBar _mobileNavigationBar(WidgetTester tester) =>
    tester.widget<NavigationBar>(find.byType(NavigationBar));

class _TestTunnelEngine implements TunnelEngine {
  const _TestTunnelEngine();

  @override
  TunnelSnapshot get current => const TunnelSnapshot(
        status: TunnelStatus.disconnected,
        stats: TrafficStats(),
      );

  @override
  Stream<TunnelSnapshot> get snapshots => const Stream.empty();

  @override
  Set<ConnectionMode> get supportedModes => const {
        ConnectionMode.vpnTun,
        ConnectionMode.localProxy,
      };

  @override
  Future<void> start(TunnelTarget profile, ConnectionMode mode) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}
