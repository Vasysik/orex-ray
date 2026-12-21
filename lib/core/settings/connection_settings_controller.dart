import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../geodata/geo_rule.dart';
import '../tunnel/tunnel_models.dart';
import '../../shared/l10n/orex_l10n.dart';

enum DnsPreset {
  system,
  automatic,
  cloudflare,
  google,
  custom;

  String get storageValue => name;

  String get title => switch (this) {
        DnsPreset.system => 'System DNS'.tr,
        DnsPreset.automatic => 'DNS over VPN'.tr,
        DnsPreset.cloudflare => 'Cloudflare',
        DnsPreset.google => 'Google',
        DnsPreset.custom => 'Custom DNS'.tr,
      };

  String get description => switch (this) {
        DnsPreset.system =>
          'Do not set DNS in the VPN and use the current network\'s DNS'.tr,
        DnsPreset.automatic =>
          'App DNS: 1.1.1.1 and 8.8.8.8 through the tunnel'.tr,
        DnsPreset.cloudflare => '1.1.1.1 and 1.0.0.1'.tr,
        DnsPreset.google => '8.8.8.8 and 8.8.4.4'.tr,
        DnsPreset.custom => 'Manually set addresses'.tr,
      };

  static DnsPreset fromStorageValue(String? value) => switch (value) {
        'automatic' => DnsPreset.automatic,
        'cloudflare' => DnsPreset.cloudflare,
        'google' => DnsPreset.google,
        'custom' => DnsPreset.custom,
        'system' => DnsPreset.system,
        _ => DnsPreset.automatic,
      };
}

enum LatencyProbePreset {
  cloudflare,
  google,
  custom;

  static const cloudflareUrl = 'https://cloudflare.com/cdn-cgi/trace';
  static const googleUrl = 'https://www.gstatic.com/generate_204';

  String get storageValue => name;

  String get title => switch (this) {
        LatencyProbePreset.cloudflare => 'Cloudflare',
        LatencyProbePreset.google => 'Google',
        LatencyProbePreset.custom => 'Custom URL'.tr,
      };

  String get description => switch (this) {
        LatencyProbePreset.cloudflare => cloudflareUrl,
        LatencyProbePreset.google => googleUrl,
        LatencyProbePreset.custom => 'Public HTTP(S) address'.tr,
      };

  static LatencyProbePreset fromStorageValue(String? value) => switch (value) {
        'google' => LatencyProbePreset.google,
        'custom' => LatencyProbePreset.custom,
        'cloudflare' => LatencyProbePreset.cloudflare,
        _ => LatencyProbePreset.cloudflare,
      };
}

class ConnectionSettingsController extends ChangeNotifier {
  ConnectionSettingsController._({
    required SharedPreferences preferences,
    required Set<ConnectionMode> supportedModes,
    required ConnectionMode mode,
    required int socksPort,
    required int httpPort,
    required int mtu,
    required bool allowLan,
    required bool localProxyInVpn,
    required bool bypassPrivateNetworks,
    required bool sniffingEnabled,
    required String logLevel,
    required DnsPreset dnsPreset,
    required String customDns,
    required LatencyProbePreset latencyProbePreset,
    required String customLatencyProbeUrl,
    required bool geoRoutingEnabled,
    required String geoDirectRules,
    required String geoProxyRules,
    required String geoBlockRules,
    required int statsIntervalSeconds,
    required int notificationStatsIntervalSeconds,
    required int pingIntervalSeconds,
    required int subscriptionAutoUpdateHours,
    required int subscriptionMetadataRefreshMinutes,
    required bool showNotificationSpeed,
    required bool showNotificationPing,
    required bool restartServiceOnKill,
    required bool closeToTray,
    required bool windowsRunAsAdministrator,
    required bool autoStart,
    required bool autoConnectOnStartup,
  })  : _preferences = preferences,
        _supportedModes = Set.unmodifiable(supportedModes),
        _mode = mode,
        _socksPort = socksPort,
        _httpPort = httpPort,
        _mtu = mtu,
        _allowLan = allowLan,
        _localProxyInVpn = localProxyInVpn,
        _bypassPrivateNetworks = bypassPrivateNetworks,
        _sniffingEnabled = sniffingEnabled,
        _logLevel = logLevel,
        _dnsPreset = dnsPreset,
        _customDns = customDns,
        _latencyProbePreset = latencyProbePreset,
        _customLatencyProbeUrl = customLatencyProbeUrl,
        _geoRoutingEnabled = geoRoutingEnabled,
        _geoDirectRules = geoDirectRules,
        _geoProxyRules = geoProxyRules,
        _geoBlockRules = geoBlockRules,
        _statsIntervalSeconds = statsIntervalSeconds,
        _notificationStatsIntervalSeconds = notificationStatsIntervalSeconds,
        _pingIntervalSeconds = pingIntervalSeconds,
        _subscriptionAutoUpdateHours = subscriptionAutoUpdateHours,
        _subscriptionMetadataRefreshMinutes = subscriptionMetadataRefreshMinutes,
        _showNotificationSpeed = showNotificationSpeed,
        _showNotificationPing = showNotificationPing,
        _restartServiceOnKill = restartServiceOnKill,
        _closeToTray = closeToTray,
        _windowsRunAsAdministrator = windowsRunAsAdministrator,
        _autoStart = autoStart,
        _autoConnectOnStartup = autoConnectOnStartup;

  static const _modeKey = 'orex_ray_connection_mode_v1';
  static const _socksPortKey = 'orex_ray_socks_port_v1';
  static const _httpPortKey = 'orex_ray_http_port_v1';
  static const _mtuKey = 'orex_ray_mtu_v1';
  static const _allowLanKey = 'orex_ray_allow_lan_v1';
  static const _localProxyInVpnKey = 'orex_ray_local_proxy_in_vpn_v1';
  static const _bypassPrivateKey = 'orex_ray_bypass_private_v1';
  static const _sniffingKey = 'orex_ray_sniffing_v1';
  static const _logLevelKey = 'orex_ray_log_level_v1';
  static const _dnsPresetKey = 'orex_ray_dns_preset_v1';
  static const _customDnsKey = 'orex_ray_custom_dns_v1';
  static const _latencyProbePresetKey = 'orex_ray_latency_probe_preset_v1';
  static const _customLatencyProbeUrlKey =
      'orex_ray_custom_latency_probe_url_v1';
  // Earlier dev builds ignore disabled flags. Keep their saved list separate.
  static const _legacyOrderedRulesKey = 'orex_ray_ordered_routes_v2';
  static const _orderedRulesKey = 'orex_ray_ordered_routes_v3';
  static const _geoRoutingEnabledKey = 'orex_ray_geo_routing_enabled_v1';
  static const _geoDirectRulesKey = 'orex_ray_geo_direct_rules_v1';
  static const _geoProxyRulesKey = 'orex_ray_geo_proxy_rules_v1';
  static const _geoBlockRulesKey = 'orex_ray_geo_block_rules_v1';
  static const _statsIntervalKey = 'orex_ray_stats_interval_v1';
  static const _notificationStatsIntervalKey =
      'orex_ray_notification_stats_interval_v1';
  static const _pingIntervalKey = 'orex_ray_ping_interval_v1';
  static const _subscriptionAutoUpdateHoursKey =
      'orex_ray_subscription_auto_update_hours_v1';
  static const _subscriptionMetadataRefreshMinutesKey =
      'orex_ray_subscription_metadata_refresh_minutes_v1';
  static const _notificationSpeedKey = 'orex_ray_notification_speed_v1';
  static const _notificationPingKey = 'orex_ray_notification_ping_v1';
  static const _restartServiceKey = 'orex_ray_restart_service_v1';
  static const _closeToTrayKey = 'orex_ray_close_to_tray_v1';
  static const _windowsRunAsAdministratorKey =
      'orex_ray_windows_run_as_administrator_v1';
  static const _autoStartKey = 'orex_ray_auto_start_v1';
  static const _autoConnectOnStartupKey = 'orex_ray_auto_connect_on_startup_v1';

  static const int defaultSocksPort = 20808;
  static const int defaultHttpPort = 20809;
  static const int defaultMtu = 1500;

  final SharedPreferences _preferences;
  final Set<ConnectionMode> _supportedModes;

  ConnectionMode _mode;
  int _socksPort;
  int _httpPort;
  int _mtu;
  bool _allowLan;
  bool _localProxyInVpn;
  bool _bypassPrivateNetworks;
  bool _sniffingEnabled;
  String _logLevel;
  DnsPreset _dnsPreset;
  String _customDns;
  LatencyProbePreset _latencyProbePreset;
  String _customLatencyProbeUrl;
  List<GeoRule>? _orderedRules;
  bool _geoRoutingEnabled;
  String _geoDirectRules;
  String _geoProxyRules;
  String _geoBlockRules;
  int _statsIntervalSeconds;
  int _notificationStatsIntervalSeconds;
  int _pingIntervalSeconds;
  int _subscriptionAutoUpdateHours;
  int _subscriptionMetadataRefreshMinutes;
  bool _showNotificationSpeed;
  bool _showNotificationPing;
  bool _restartServiceOnKill;
  bool _closeToTray;
  bool _windowsRunAsAdministrator;
  bool _autoStart;
  bool _autoConnectOnStartup;

  static Future<ConnectionSettingsController> load({
    String? operatingSystem,
    bool windowsLocalProxyOnly = false,
  }) async {
    final preferences = await SharedPreferences.getInstance();
    final platform = operatingSystem ?? Platform.operatingSystem;
    final supportedModes = windowsLocalProxyOnly
        ? const {ConnectionMode.localProxy}
        : supportedModesFor(platform);
    final stored = ConnectionMode.fromStorageValue(
      preferences.getString(_modeKey),
    );
    final fallback = windowsLocalProxyOnly
        ? ConnectionMode.localProxy
        : defaultModeFor(platform);
    final mode =
        stored != null && supportedModes.contains(stored) ? stored : fallback;
    final storedLatencyProbePreset = LatencyProbePreset.fromStorageValue(
      preferences.getString(_latencyProbePresetKey),
    );
    final customLatencyProbeUrl = _normalizePublicProbeUrl(
      preferences.getString(_customLatencyProbeUrlKey),
    );
    final latencyProbePreset =
        storedLatencyProbePreset == LatencyProbePreset.custom &&
                customLatencyProbeUrl == null
            ? LatencyProbePreset.cloudflare
            : storedLatencyProbePreset;

    final controller = ConnectionSettingsController._(
      preferences: preferences,
      supportedModes: supportedModes,
      mode: mode,
      socksPort: _validPort(preferences.getInt(_socksPortKey)) ??
          (windowsLocalProxyOnly ? 21808 : defaultSocksPort),
      httpPort: _validPort(preferences.getInt(_httpPortKey)) ??
          (windowsLocalProxyOnly ? 21809 : defaultHttpPort),
      mtu: _validMtu(preferences.getInt(_mtuKey)) ?? defaultMtu,
      allowLan: preferences.getBool(_allowLanKey) ?? false,
      localProxyInVpn: preferences.getBool(_localProxyInVpnKey) ?? true,
      bypassPrivateNetworks: preferences.getBool(_bypassPrivateKey) ?? true,
      sniffingEnabled: preferences.getBool(_sniffingKey) ?? true,
      logLevel: _normalizeLogLevel(preferences.getString(_logLevelKey)),
      dnsPreset: DnsPreset.fromStorageValue(
        preferences.getString(_dnsPresetKey),
      ),
      customDns: preferences.getString(_customDnsKey)?.trim() ?? '',
      latencyProbePreset: latencyProbePreset,
      customLatencyProbeUrl: customLatencyProbeUrl ?? '',
      geoRoutingEnabled: preferences.getBool(_geoRoutingEnabledKey) ?? false,
      geoDirectRules: preferences.getString(_geoDirectRulesKey)?.trim() ?? '',
      geoProxyRules: preferences.getString(_geoProxyRulesKey)?.trim() ?? '',
      geoBlockRules: preferences.getString(_geoBlockRulesKey)?.trim() ?? '',
      statsIntervalSeconds:
          _validStatsInterval(preferences.getInt(_statsIntervalKey)) ?? 2,
      notificationStatsIntervalSeconds: _validNotificationStatsInterval(
            preferences.getInt(_notificationStatsIntervalKey),
          ) ??
          5,
      pingIntervalSeconds:
          _validPingInterval(preferences.getInt(_pingIntervalKey)) ?? 60,
      subscriptionAutoUpdateHours: _validSubscriptionAutoUpdateHours(
            preferences.getInt(_subscriptionAutoUpdateHoursKey),
          ) ??
          12,
      subscriptionMetadataRefreshMinutes: _validSubscriptionMetadataRefreshMinutes(
            preferences.getInt(_subscriptionMetadataRefreshMinutesKey),
          ) ??
          10,
      showNotificationSpeed: preferences.getBool(_notificationSpeedKey) ?? true,
      showNotificationPing: preferences.getBool(_notificationPingKey) ?? true,
      restartServiceOnKill: preferences.getBool(_restartServiceKey) ?? true,
      closeToTray:
          preferences.getBool(_closeToTrayKey) ?? (platform == 'windows'),
      windowsRunAsAdministrator:
          preferences.getBool(_windowsRunAsAdministratorKey) ?? false,
      autoStart: preferences.getBool(_autoStartKey) ?? false,
      autoConnectOnStartup:
          preferences.getBool(_autoConnectOnStartupKey) ?? false,
    );
    final storedRules = preferences.get(_orderedRulesKey) ??
        preferences.get(_legacyOrderedRulesKey);
    if (storedRules != null && storedRules is! String) {
      controller._rulesDamaged = true;
    } else if (storedRules is String) {
      try {
        controller._orderedRules = GeoRule.decode(storedRules);
        controller._rulesDamaged = jsonEncode(controller._orderedRules) != storedRules;
      } on FormatException {
        // Leave the original data untouched and expose the last v1 settings.
        controller._rulesDamaged = true;
      }
    }
    return controller;
  }

  ConnectionMode get mode => _mode;
  Set<ConnectionMode> get supportedModes => _supportedModes;
  int get socksPort => _socksPort;
  int get httpPort => _httpPort;
  int get mtu => _mtu;
  bool get allowLan => _allowLan;
  bool get localProxyInVpn => _localProxyInVpn;
  bool get bypassPrivateNetworks => _bypassPrivateNetworks;
  bool get sniffingEnabled => _sniffingEnabled;
  String get logLevel => _logLevel;
  DnsPreset get dnsPreset => _dnsPreset;
  String get customDns => _customDns;
  LatencyProbePreset get latencyProbePreset => _latencyProbePreset;
  String get customLatencyProbeUrl => _customLatencyProbeUrl;
  String get latencyProbeUrl => switch (_latencyProbePreset) {
        LatencyProbePreset.cloudflare => LatencyProbePreset.cloudflareUrl,
        LatencyProbePreset.google => LatencyProbePreset.googleUrl,
        LatencyProbePreset.custom => _customLatencyProbeUrl,
      };
  Uri get latencyProbeUri => Uri.parse(latencyProbeUrl);
  bool _rulesDamaged = false;
  bool get rulesDamaged => _rulesDamaged;

  List<GeoRule> get orderedRules => _orderedRules ?? List.unmodifiable(
      GeoRule.legacy(block: geoBlockRules, direct: geoDirectRules, proxy: geoProxyRules));

  List<GeoRule> get editableRules => !rulesDamaged && !_preferences.containsKey(_orderedRulesKey)
      ? GeoRule.withPresets(orderedRules)
      : orderedRules;

  List<GeoRule> get connectionRules {
    if (rulesDamaged &&
        (geoRoutingEnabled ||
            (bypassPrivateNetworks &&
                orderedRules.any((rule) => rule.applyWithoutGeoData)))) {
      throw FormatException('Check your saved routing rules before connecting.'.tr);
    }
    return orderedRules;
  }

  Future<void> saveOrderedRules(List<GeoRule> rules) async {
    final encoded = jsonEncode(rules);
    final checked = GeoRule.decode(encoded);
    if (jsonEncode(checked) != encoded) {
      throw FormatException('Check your saved routing rules before connecting.'.tr);
    }
    if (!await _preferences.setString(_orderedRulesKey, encoded)) {
      throw StateError('Could not save routing rules'.tr);
    }
    _orderedRules = checked;
    _rulesDamaged = false;
    notifyListeners();
  }

  bool get geoRoutingEnabled => _geoRoutingEnabled;
  String get geoDirectRulesText => _geoDirectRules;
  String get geoProxyRulesText => _geoProxyRules;
  String get geoBlockRulesText => _geoBlockRules;
  int get statsIntervalSeconds => _statsIntervalSeconds;
  int get notificationStatsIntervalSeconds => _notificationStatsIntervalSeconds;
  int get pingIntervalSeconds => _pingIntervalSeconds;
  int get subscriptionAutoUpdateHours => _subscriptionAutoUpdateHours;
  int get subscriptionMetadataRefreshMinutes =>
      _subscriptionMetadataRefreshMinutes;
  bool get showNotificationSpeed => _showNotificationSpeed;
  bool get showNotificationPing => _showNotificationPing;
  bool get restartServiceOnKill => _restartServiceOnKill;
  bool get closeToTray => _closeToTray;
  bool get windowsRunAsAdministrator => _windowsRunAsAdministrator;
  bool get autoStart => _autoStart;
  bool get autoConnectOnStartup => _autoConnectOnStartup;

  List<String> get dnsServers => switch (_dnsPreset) {
        DnsPreset.system => const [],
        DnsPreset.automatic => const ['1.1.1.1', '8.8.8.8'],
        DnsPreset.cloudflare => const ['1.1.1.1', '1.0.0.1'],
        DnsPreset.google => const ['8.8.8.8', '8.8.4.4'],
        DnsPreset.custom => _parseDnsList(_customDns),
      };

  List<String> get geoDirectRules => _parseGeoRules(_geoDirectRules);
  List<String> get geoProxyRules => _parseGeoRules(_geoProxyRules);
  List<String> get geoBlockRules => _parseGeoRules(_geoBlockRules);

  bool supports(ConnectionMode mode) => _supportedModes.contains(mode);

  Future<void> setMode(ConnectionMode mode) async {
    if (!_supportedModes.contains(mode) || _mode == mode) return;
    _mode = mode;
    await _preferences.setString(_modeKey, mode.storageValue);
    notifyListeners();
  }

  Future<void> setSocksPort(int value) async {
    final port = _validPort(value);
    if (port == null) {
      throw FormatException('The port must be between 1 and 65535'.tr);
    }
    if (port == _httpPort) {
      throw FormatException(
          'SOCKS and HTTP must use different ports'.tr);
    }
    if (_socksPort == port) return;
    _socksPort = port;
    await _preferences.setInt(_socksPortKey, port);
    notifyListeners();
  }

  Future<void> setHttpPort(int value) async {
    final port = _validPort(value);
    if (port == null) {
      throw FormatException('The port must be between 1 and 65535'.tr);
    }
    if (port == _socksPort) {
      throw FormatException(
          'SOCKS and HTTP must use different ports'.tr);
    }
    if (_httpPort == port) return;
    _httpPort = port;
    await _preferences.setInt(_httpPortKey, port);
    notifyListeners();
  }

  Future<void> setMtu(int value) async {
    final mtu = _validMtu(value);
    if (mtu == null) {
      throw FormatException('MTU must be between 1280 and 9000'.tr);
    }
    if (_mtu == mtu) return;
    _mtu = mtu;
    await _preferences.setInt(_mtuKey, mtu);
    notifyListeners();
  }

  Future<void> setAllowLan(bool value) async {
    if (_allowLan == value) return;
    _allowLan = value;
    await _preferences.setBool(_allowLanKey, value);
    notifyListeners();
  }

  Future<void> setLocalProxyInVpn(bool value) async {
    if (_localProxyInVpn == value) return;
    _localProxyInVpn = value;
    await _preferences.setBool(_localProxyInVpnKey, value);
    notifyListeners();
  }

  Future<void> setBypassPrivateNetworks(bool value) async {
    if (_bypassPrivateNetworks == value) return;
    _bypassPrivateNetworks = value;
    await _preferences.setBool(_bypassPrivateKey, value);
    notifyListeners();
  }

  Future<void> setSniffingEnabled(bool value) async {
    if (_sniffingEnabled == value) return;
    _sniffingEnabled = value;
    await _preferences.setBool(_sniffingKey, value);
    notifyListeners();
  }

  Future<void> setLogLevel(String value) async {
    final normalized = _normalizeLogLevel(value);
    if (_logLevel == normalized) return;
    _logLevel = normalized;
    await _preferences.setString(_logLevelKey, normalized);
    notifyListeners();
  }

  Future<void> setDnsPreset(DnsPreset value) async {
    if (_dnsPreset == value) return;
    _dnsPreset = value;
    await _preferences.setString(_dnsPresetKey, value.storageValue);
    notifyListeners();
  }

  Future<void> setCustomDns(String value) async {
    final normalized = value.trim();
    final parsed = _parseDnsList(normalized);
    if (normalized.isNotEmpty && parsed.isEmpty) {
      throw FormatException('Provide at least one valid DNS address'.tr);
    }
    if (_customDns == normalized) return;
    _customDns = normalized;
    await _preferences.setString(_customDnsKey, normalized);
    notifyListeners();
  }

  Future<void> setLatencyProbePreset(LatencyProbePreset value) async {
    if (value == LatencyProbePreset.custom && _customLatencyProbeUrl.isEmpty) {
      throw FormatException('Provide a public HTTP(S) URL first'.tr);
    }
    if (_latencyProbePreset == value) return;
    _latencyProbePreset = value;
    await _preferences.setString(_latencyProbePresetKey, value.storageValue);
    notifyListeners();
  }

  /// Saves a public HTTP(S) endpoint and switches the route probe to it.
  /// The next active VPN check reads this value without restarting Xray.
  Future<void> setCustomLatencyProbeUrl(String value) async {
    final normalized = _normalizePublicProbeUrl(value);
    if (normalized == null) {
      throw FormatException(
        'The check URL must be a public HTTP(S) address'.tr,
      );
    }
    if (_customLatencyProbeUrl == normalized &&
        _latencyProbePreset == LatencyProbePreset.custom) {
      return;
    }
    _customLatencyProbeUrl = normalized;
    _latencyProbePreset = LatencyProbePreset.custom;
    await _preferences.setString(_customLatencyProbeUrlKey, normalized);
    await _preferences.setString(
      _latencyProbePresetKey,
      LatencyProbePreset.custom.storageValue,
    );
    notifyListeners();
  }

  static String? validateLatencyProbeUrl(String value) {
    final normalized = value.trim();
    if (normalized.isEmpty) return 'Provide the check URL'.tr;
    if (normalized.length > 8192) return 'Check URL is too long'.tr;
    if (!_isSafePublicHttpUri(Uri.tryParse(normalized))) {
      return 'A public HTTP(S) URL without credentials is required'.tr;
    }
    return null;
  }

  Future<void> setGeoRoutingEnabled(bool value) async {
    if (_geoRoutingEnabled == value) return;
    _geoRoutingEnabled = value;
    await _preferences.setBool(_geoRoutingEnabledKey, value);
    notifyListeners();
  }

  Future<void> setGeoDirectRules(String value) =>
      _setGeoRules(_geoDirectRulesKey, value, (normalized) {
        _geoDirectRules = normalized;
      });

  Future<void> setGeoProxyRules(String value) =>
      _setGeoRules(_geoProxyRulesKey, value, (normalized) {
        _geoProxyRules = normalized;
      });

  Future<void> setGeoBlockRules(String value) =>
      _setGeoRules(_geoBlockRulesKey, value, (normalized) {
        _geoBlockRules = normalized;
      });

  Future<void> _setGeoRules(
    String key,
    String value,
    void Function(String normalized) assign,
  ) async {
    if (_orderedRules != null || _rulesDamaged) {
      throw StateError('Cannot overwrite ordered rules with legacy settings');
    }
    final normalized = value.trim();
    final invalid = _rawRuleTokens(normalized)
        .where((rule) => !_isGeoRule(rule))
        .toList(growable: false);
    if (invalid.isNotEmpty) {
      throw FormatException(
        'The rule "{}" must start with geoip: or geosite:'.trf([invalid.first]),
      );
    }
    assign(normalized);
    await _preferences.setString(key, normalized);
    notifyListeners();
  }

  Future<void> setStatsIntervalSeconds(int value) async {
    final normalized = _validStatsInterval(value);
    if (normalized == null) {
      throw FormatException(
        'The interface interval must be 1, 2, 3, 5, 10, 15 or 30 seconds'.tr,
      );
    }
    if (_statsIntervalSeconds == normalized) return;
    _statsIntervalSeconds = normalized;
    await _preferences.setInt(_statsIntervalKey, normalized);
    notifyListeners();
  }

  Future<void> setNotificationStatsIntervalSeconds(int value) async {
    final normalized = _validNotificationStatsInterval(value);
    if (normalized == null) {
      throw FormatException(
        'The notification interval must be 5, 10, 15, 30 or 60 seconds'.tr,
      );
    }
    if (_notificationStatsIntervalSeconds == normalized) return;
    _notificationStatsIntervalSeconds = normalized;
    await _preferences.setInt(_notificationStatsIntervalKey, normalized);
    notifyListeners();
  }

  Future<void> setPingIntervalSeconds(int value) async {
    final normalized = _validPingInterval(value);
    if (normalized == null) {
      throw FormatException(
        'The ping interval must be 15, 30, 60, 120 or 300 seconds'.tr,
      );
    }
    if (_pingIntervalSeconds == normalized) return;
    _pingIntervalSeconds = normalized;
    await _preferences.setInt(_pingIntervalKey, normalized);
    notifyListeners();
  }

  Future<void> setSubscriptionAutoUpdateHours(int value) async {
    final normalized = _validSubscriptionAutoUpdateHours(value);
    if (normalized == null) {
      throw FormatException(
        'Subscription auto-update: 0, 1, 6, 12, 24 or 72 hours'.tr,
      );
    }
    if (_subscriptionAutoUpdateHours == normalized) return;
    _subscriptionAutoUpdateHours = normalized;
    await _preferences.setInt(_subscriptionAutoUpdateHoursKey, normalized);
    notifyListeners();
  }

  Future<void> setSubscriptionMetadataRefreshMinutes(int value) async {
    final normalized = _validSubscriptionMetadataRefreshMinutes(value);
    if (normalized == null) {
      throw FormatException(
        'Subscription metadata: 0, 10, 30, 60, 360 or 720 minutes'.tr,
      );
    }
    if (_subscriptionMetadataRefreshMinutes == normalized) return;
    _subscriptionMetadataRefreshMinutes = normalized;
    await _preferences.setInt(
      _subscriptionMetadataRefreshMinutesKey,
      normalized,
    );
    notifyListeners();
  }

  Future<void> setShowNotificationSpeed(bool value) async {
    if (_showNotificationSpeed == value) return;
    _showNotificationSpeed = value;
    await _preferences.setBool(_notificationSpeedKey, value);
    notifyListeners();
  }

  Future<void> setShowNotificationPing(bool value) async {
    if (_showNotificationPing == value) return;
    _showNotificationPing = value;
    await _preferences.setBool(_notificationPingKey, value);
    notifyListeners();
  }

  Future<void> setRestartServiceOnKill(bool value) async {
    if (_restartServiceOnKill == value) return;
    _restartServiceOnKill = value;
    await _preferences.setBool(_restartServiceKey, value);
    notifyListeners();
  }

  Future<void> setCloseToTray(bool value) async {
    if (_closeToTray == value) return;
    _closeToTray = value;
    await _preferences.setBool(_closeToTrayKey, value);
    notifyListeners();
  }

  Future<void> setWindowsRunAsAdministrator(bool value) async {
    if (_windowsRunAsAdministrator == value) return;
    _windowsRunAsAdministrator = value;
    await _preferences.setBool(_windowsRunAsAdministratorKey, value);
    notifyListeners();
  }

  Future<void> setAutoStart(bool value) async {
    if (_autoStart == value) return;
    _autoStart = value;
    await _preferences.setBool(_autoStartKey, value);
    notifyListeners();
  }

  Future<void> setAutoConnectOnStartup(bool value) async {
    if (_autoConnectOnStartup == value) return;
    _autoConnectOnStartup = value;
    await _preferences.setBool(_autoConnectOnStartupKey, value);
    notifyListeners();
  }

  static Set<ConnectionMode> supportedModesFor(String operatingSystem) =>
      switch (operatingSystem) {
        'windows' => const {
            ConnectionMode.systemProxy,
            ConnectionMode.vpnTun,
            ConnectionMode.localProxy,
          },
        'android' => const {
            ConnectionMode.vpnTun,
            ConnectionMode.localProxy,
          },
        _ => const {ConnectionMode.localProxy},
      };

  static ConnectionMode defaultModeFor(String operatingSystem) =>
      switch (operatingSystem) {
        'windows' => ConnectionMode.systemProxy,
        'android' => ConnectionMode.vpnTun,
        _ => ConnectionMode.localProxy,
      };

  static int? _validPort(int? value) =>
      value != null && value >= 1 && value <= 65535 ? value : null;

  static int? _validMtu(int? value) =>
      value != null && value >= 1280 && value <= 9000 ? value : null;

  static int? _validStatsInterval(int? value) =>
      const {1, 2, 3, 5, 10, 15, 30}.contains(value) ? value : null;

  static int? _validNotificationStatsInterval(int? value) =>
      const {5, 10, 15, 30, 60}.contains(value) ? value : null;

  static int? _validPingInterval(int? value) =>
      const {15, 30, 60, 120, 300}.contains(value) ? value : null;

  static int? _validSubscriptionAutoUpdateHours(int? value) =>
      const {0, 1, 6, 12, 24, 72}.contains(value) ? value : null;

  static int? _validSubscriptionMetadataRefreshMinutes(int? value) =>
      const {0, 10, 30, 60, 360, 720}.contains(value) ? value : null;

  static String _normalizeLogLevel(String? value) => switch (value) {
        'warning' => 'warning',
        'info' => 'info',
        'debug' => 'debug',
        _ => 'error',
      };

  static String? _normalizePublicProbeUrl(String? value) {
    final normalized = value?.trim() ?? '';
    return validateLatencyProbeUrl(normalized) == null ? normalized : null;
  }

  static bool _isSafePublicHttpUri(Uri? uri) {
    if (uri == null ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        uri.fragment.isNotEmpty) {
      return false;
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) return false;
    final rawHost = uri.host.trim().toLowerCase();
    final host = rawHost.endsWith('.')
        ? rawHost.substring(0, rawHost.length - 1)
        : rawHost;
    if (host.isEmpty ||
        host.length > 253 ||
        host == 'localhost' ||
        host.endsWith('.localhost') ||
        host.endsWith('.local')) {
      return false;
    }

    final address = InternetAddress.tryParse(host);
    if (address == null) return true;
    final bytes = address.rawAddress;
    if (address.type == InternetAddressType.IPv4) {
      return _isPublicIpv4(bytes);
    }

    final unspecified = bytes.every((value) => value == 0);
    final loopback =
        bytes.take(15).every((value) => value == 0) && bytes[15] == 1;
    final uniqueLocal = bytes[0] == 0xfc || bytes[0] == 0xfd;
    final linkLocal = bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80;
    final multicast = bytes[0] == 0xff;
    final ipv4Mapped = bytes.take(10).every((value) => value == 0) &&
        bytes[10] == 0xff &&
        bytes[11] == 0xff;
    if (ipv4Mapped) return _isPublicIpv4(bytes.sublist(12));
    return !unspecified &&
        !loopback &&
        !uniqueLocal &&
        !linkLocal &&
        !multicast;
  }

  static bool _isPublicIpv4(List<int> bytes) {
    final first = bytes[0];
    final second = bytes[1];
    final third = bytes[2];
    return first != 0 &&
        first != 10 &&
        first != 127 &&
        !(first == 100 && second >= 64 && second <= 127) &&
        !(first == 169 && second == 254) &&
        !(first == 172 && second >= 16 && second <= 31) &&
        !(first == 192 && second == 0 && third == 0) &&
        !(first == 192 && second == 168) &&
        !(first == 198 && (second == 18 || second == 19)) &&
        first < 224;
  }

  static List<String> _parseDnsList(String value) {
    final seen = <String>{};
    for (final part in value.split(RegExp(r'[\s,;]+'))) {
      final item = part.trim();
      if (item.isEmpty) continue;
      if (_looksLikeHostOrIp(item)) seen.add(item);
    }
    return seen.toList(growable: false);
  }

  static List<String> _parseGeoRules(String value) =>
      _rawRuleTokens(value).where(_isGeoRule).toSet().toList(growable: false);

  static Iterable<String> _rawRuleTokens(String value) => value
      .split(RegExp(r'[\s,;]+'))
      .map((item) => item.trim().toLowerCase())
      .where((item) => item.isNotEmpty);

  static bool _isGeoRule(String value) =>
      (value.startsWith('geoip:') || value.startsWith('geosite:')) &&
      value.length > value.indexOf(':') + 1;

  static bool _looksLikeHostOrIp(String value) {
    if (value.length > 253 || value.contains(' ')) return false;
    return RegExp(r'^[A-Za-z0-9._:-]+$').hasMatch(value);
  }
}
