import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orex_ray/core/profiles/profiles_controller.dart';
import 'package:orex_ray/core/settings/connection_settings_controller.dart';
import 'package:orex_ray/features/home/tunnel_controller.dart';
import 'package:orex_ray/platform/common/unsupported_tunnel_engine.dart';
import 'package:orex_ray/platform/windows/windows_lifecycle_controller.dart';
import 'package:orex_ray/shared/theme/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('refreshes the taskbar after saving the current shortcut icon',
      () async {
    SharedPreferences.setMockInitialValues({});
    final theme = await ThemeController.load();
    final profiles = await ProfilesController.load();
    final settings = await ConnectionSettingsController.load(
      operatingSystem: 'windows',
    );
    final tunnel = TunnelController(
      engine: UnsupportedTunnelEngine('test'),
      profiles: profiles,
      settings: settings,
    );
    final lifecycle = WindowsLifecycleController(
      tunnel: tunnel,
      settings: settings,
      theme: theme,
    );
    addTearDown(() {
      lifecycle.dispose();
      tunnel.dispose();
      profiles.dispose();
      settings.dispose();
      theme.dispose();
    });

    const channel = MethodChannel('ru.orex.ray/windows_lifecycle');
    final methods = <String>[];
    final firstIconUpdate = Completer<void>();
    final allowFirstIconUpdate = Completer<void>();
    final refreshed = Completer<void>();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'setWindowIcon':
          methods.add(call.method);
          if (!firstIconUpdate.isCompleted) {
            firstIconUpdate.complete();
            await allowFirstIconUpdate.future;
          }
        case 'setShortcutIcon':
          methods.add(call.method);
        case 'refreshTaskbarIcon':
          methods.add(call.method);
          if (!refreshed.isCompleted) refreshed.complete();
      }
      return null;
    });
    addTearDown(() {
      if (!allowFirstIconUpdate.isCompleted) allowFirstIconUpdate.complete();
      messenger.setMockMethodCallHandler(channel, null);
    });

    await lifecycle.initialize();
    expect(methods, isEmpty);
    await theme.setLauncherIconFollowsTheme(true);
    await firstIconUpdate.future;
    await theme.setLauncherIconFollowsTheme(false);
    await refreshed.future;
    allowFirstIconUpdate.complete();
    await Future<void>.delayed(Duration.zero);

    expect(methods, [
      'setWindowIcon',
      'setWindowIcon',
      'setShortcutIcon',
      'refreshTaskbarIcon',
    ]);
  });
}
