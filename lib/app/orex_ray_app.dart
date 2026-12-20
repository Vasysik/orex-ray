import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/app_version.dart';
import '../core/update/orexray_updates.dart';
import '../core/apps/app_routing_controller.dart';
import '../core/geodata/geodata_controller.dart';
import '../core/profiles/profiles_controller.dart';
import '../core/settings/connection_settings_controller.dart';
import '../core/tunnel/tunnel_engine.dart';
import '../features/home/tunnel_controller.dart';
import '../features/shell/app_shell.dart';
import '../platform/tunnel_engine_factory.dart';
import '../platform/android/android_startup_controller.dart';
import '../platform/windows/windows_lifecycle_controller.dart';
import '../shared/theme/glass.dart';
import '../shared/theme/orex_theme.dart';
import '../shared/theme/orex_palette.dart';
import '../shared/widgets/address_privacy.dart';
import '../shared/widgets/squirrel_mascot.dart';
import '../shared/theme/theme_controller.dart';
import '../shared/l10n/orex_l10n.dart';

String get orexRayWindowTitle => Platform.isAndroid
    ? switch ((kDebugMode, kProfileMode)) {
        (true, _) => 'OrexRay Debug',
        (_, true) => 'OrexRay Profile',
        _ => 'OrexRay',
      }
    : 'OrexRay';

class OrexRayApp extends StatefulWidget {
  const OrexRayApp({
    super.key,
    required this.theme,
    required this.profiles,
    required this.connectionSettings,
    required this.appRouting,
    required this.geoData,
    this.appVersion = OrexAppVersion.fallback,
    this.tunnelEngine,
    this.onFirstFrame,
  });

  final ThemeController theme;
  final ProfilesController profiles;
  final ConnectionSettingsController connectionSettings;
  final AppRoutingController appRouting;
  final GeoDataController geoData;
  final OrexAppVersion appVersion;
  final TunnelEngine? tunnelEngine;

  /// Fired once the shell has painted its first settled frames; the bootstrap
  /// keeps the splash window on top until then.
  final VoidCallback? onFirstFrame;

  @override
  State<OrexRayApp> createState() => _OrexRayAppState();
}

class _OrexRayAppState extends State<OrexRayApp> with WidgetsBindingObserver {
  static const _androidTunnelChannel = MethodChannel('ru.orex.ray/tunnel');
  late final TunnelController _tunnel = TunnelController(
    engine: widget.tunnelEngine ??
        createTunnelEngine(
          settings: widget.connectionSettings,
          appRouting: widget.appRouting,
          profiles: widget.profiles,
          appVersion: widget.appVersion,
        ),
    profiles: widget.profiles,
    settings: widget.connectionSettings,
  );
  WindowsLifecycleController? _windowsLifecycle;
  OrexRayUpdates? _updates;
  bool? _lastAndroidBootSetting;
  bool? _lastStatsUiActive;
  int? _lastSubscriptionAutoUpdateHours;
  int? _lastSubscriptionMetadataRefreshMinutes;
  String? _lastAndroidThemeIcon;
  String? _lastAndroidLauncherIcon;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.theme.addListener(_onThemeChanged);
    OrexL10n.instance.addListener(_refresh);
    widget.connectionSettings.addListener(_syncPlatformStartupSettings);
    if (Platform.isWindows) {
      _windowsLifecycle = WindowsLifecycleController(
        tunnel: _tunnel,
        settings: widget.connectionSettings,
        theme: widget.theme,
      );
      unawaited(_windowsLifecycle!.initialize());
    }
    _syncPlatformStartupSettings();
    _notifyFirstFrameWhenSettled();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncAndroidThemeIcon();
        _syncAndroidLauncherIcon();
      }
      _syncStatsUiActivity(WidgetsBinding.instance.lifecycleState);
      unawaited(_initializeUpdates());
      _refreshSubscriptionStateIfDue();
      // One event-driven reachability check for the currently selected target.
      // A VPN that is already running uses its effective Xray route instead of
      // opening a direct socket through the TUN.
      unawaited(_tunnel.refreshLatencyOnAppOpen());
      if (widget.connectionSettings.autoConnectOnStartup &&
          _tunnel.selectedProfile != null) {
        unawaited(Future<void>.delayed(
          const Duration(milliseconds: 450),
          _tunnel.connect,
        ));
      }
    });
  }

  /// Android reveals the ready shell after its first frame. Windows waits for
  /// its initial layout to settle and caps that wait if a frame never arrives.
  void _notifyFirstFrameWhenSettled() {
    final callback = widget.onFirstFrame;
    if (callback == null) return;
    if (Platform.isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) callback();
      });
      return;
    }
    var frames = 0;
    void tick() {
      if (!mounted) return;
      frames++;
      if (frames >= 2) {
        Timer(const Duration(milliseconds: 280), () {
          if (mounted) callback();
        });
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) => tick());
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => tick());
    Timer(const Duration(milliseconds: 1500), () {
      if (mounted) callback();
    });
  }

  Future<void> _initializeUpdates() async {
    final updates = await OrexRayUpdates.create(widget.appVersion);
    if (!mounted) {
      updates.dispose();
      return;
    }
    setState(() => _updates = updates);
    await updates.checkAutomatically();
  }

  void _syncPlatformStartupSettings() {
    final subscriptionInterval =
        widget.connectionSettings.subscriptionAutoUpdateHours;
    final metadataInterval =
        widget.connectionSettings.subscriptionMetadataRefreshMinutes;
    final previousSubscriptionInterval = _lastSubscriptionAutoUpdateHours;
    final previousMetadataInterval = _lastSubscriptionMetadataRefreshMinutes;
    _lastSubscriptionAutoUpdateHours = subscriptionInterval;
    _lastSubscriptionMetadataRefreshMinutes = metadataInterval;
    if ((previousSubscriptionInterval != null &&
            previousSubscriptionInterval != subscriptionInterval &&
            subscriptionInterval > 0) ||
        (previousMetadataInterval != null &&
            previousMetadataInterval != metadataInterval &&
            metadataInterval > 0)) {
      _refreshSubscriptionStateIfDue();
    }

    if (!Platform.isAndroid) return;
    final enabled = widget.connectionSettings.autoConnectOnStartup;
    if (_lastAndroidBootSetting == enabled) return;
    _lastAndroidBootSetting = enabled;
    unawaited(
      AndroidStartupController.setAutoConnectOnBoot(enabled).catchError((_) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncStatsUiActivity(state);
    if (state == AppLifecycleState.resumed) {
      _refreshSubscriptionStateIfDue();
    } else if (state == AppLifecycleState.paused && Platform.isAndroid) {
      _syncAndroidLauncherIcon();
    }
  }

  void _refreshSubscriptionStateIfDue() {
    if (widget.profiles.subscriptions.isEmpty) return;
    unawaited(_refreshSubscriptionState());
  }

  Future<void> _refreshSubscriptionState() async {
    final intervalHours = widget.connectionSettings.subscriptionAutoUpdateHours;
    if (intervalHours > 0) {
      await widget.profiles.refreshSubscriptionsIfDue(
        minimumIntervalHours: intervalHours,
      );
    }
    final metadataMinutes =
        widget.connectionSettings.subscriptionMetadataRefreshMinutes;
    if (metadataMinutes > 0) {
      // Full GET refreshes also stamp metadata time, so this HEAD pass becomes
      // a no-op for subscriptions that were just updated. For the rest it is a
      // lightweight way to keep quota/expiry/status fresh on foreground.
      await widget.profiles.refreshSubscriptionMetadataIfDue(
        minimumInterval: Duration(minutes: metadataMinutes),
      );
    }
  }

  void _syncStatsUiActivity(AppLifecycleState? state) {
    final active = state == null || state == AppLifecycleState.resumed;
    if (_lastStatsUiActive == active) return;
    _lastStatsUiActive = active;
    unawaited(_tunnel.setStatsUiActive(active));
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (OrexL10n.instance.language == 'system') _refresh();
  }

  void _refresh() => setState(() {});

  void _onThemeChanged() {
    _refresh();
    _syncAndroidThemeIcon();
    _syncAndroidLauncherIcon();
  }

  void _syncAndroidThemeIcon() {
    if (!Platform.isAndroid) return;
    final icon = _androidThemeIcon;
    if (_lastAndroidThemeIcon == icon) return;
    _lastAndroidThemeIcon = icon;
    unawaited(_applyAndroidThemeIcon(icon));
  }

  String get _androidThemeIcon {
    final theme = widget.theme.selectedTheme;
    return theme != null && theme.builtin ? theme.id : 'preset_classic';
  }

  void _syncAndroidLauncherIcon() {
    if (!Platform.isAndroid) return;
    final icon = widget.theme.launcherIconFollowsTheme
        ? _androidThemeIcon
        : 'preset_classic';
    if (_lastAndroidLauncherIcon == icon) return;
    _lastAndroidLauncherIcon = icon;
    unawaited(_applyAndroidLauncherIcon(icon));
  }

  Future<void> _applyAndroidLauncherIcon(String icon) async {
    try {
      final applied = await _androidTunnelChannel.invokeMethod<bool>(
          'setLauncherIcon', icon);
      if (applied != true && _lastAndroidLauncherIcon == icon) {
        _lastAndroidLauncherIcon = null;
      }
    } on PlatformException catch (error) {
      if (_lastAndroidLauncherIcon == icon) _lastAndroidLauncherIcon = null;
      debugPrint('Could not change the Android launcher icon: ${error.code}');
    }
  }

  Future<void> _applyAndroidThemeIcon(String icon) async {
    try {
      await _androidTunnelChannel.invokeMethod<void>('setThemeIcon', icon);
    } on PlatformException catch (error) {
      if (_lastAndroidThemeIcon == icon) _lastAndroidThemeIcon = null;
      debugPrint('Could not change the Android app icon: ${error.code}');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.theme.removeListener(_onThemeChanged);
    OrexL10n.instance.removeListener(_refresh);
    widget.connectionSettings.removeListener(_syncPlatformStartupSettings);
    _windowsLifecycle?.dispose();
    _updates?.dispose();
    _tunnel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: orexRayWindowTitle,
      theme:
          OrexTheme.withColors(Brightness.light, widget.theme.colors).copyWith(
        extensions: [
          OrexPalette.resolve(Brightness.light, widget.theme.colors),
          OrexGlassAppearance(
            enabled: widget.theme.effectiveGlassEnabled,
            opacity: widget.theme.activeTheme?.glassOpacity,
            blur: widget.theme.activeTheme?.glassBlur,
            glow: widget.theme.activeTheme?.glassGlow ?? 0,
          ),
          OrexMascotAppearance(
            filePath: widget.theme.mascotPath,
            bytes: widget.theme.mascotBytes,
          ),
        ],
      ),
      darkTheme:
          OrexTheme.withColors(Brightness.dark, widget.theme.colors).copyWith(
        extensions: [
          OrexPalette.resolve(Brightness.dark, widget.theme.colors),
          OrexGlassAppearance(
            enabled: widget.theme.effectiveGlassEnabled,
            opacity: widget.theme.activeTheme?.glassOpacity,
            blur: widget.theme.activeTheme?.glassBlur,
            glow: widget.theme.activeTheme?.glassGlow ?? 0,
          ),
          OrexMascotAppearance(
            filePath: widget.theme.mascotPath,
            bytes: widget.theme.mascotBytes,
          ),
        ],
      ),
      themeMode: widget.theme.activeTheme == null
          ? ThemeMode.dark
          : (widget.theme.activeTheme!.light
              ? ThemeMode.light
              : ThemeMode.dark),
      locale: OrexL10n.instance.locale,
      supportedLocales: OrexL10n.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (_, child) => AddressPrivacy(
        enabled: widget.theme.hideAddresses,
        child: child!,
      ),
      home: AppShell(
        tunnel: _tunnel,
        profiles: widget.profiles,
        theme: widget.theme,
        settings: widget.connectionSettings,
        appRouting: widget.appRouting,
        geoData: widget.geoData,
        appVersion: widget.appVersion,
        updates: _updates,
      ),
    );
  }
}
