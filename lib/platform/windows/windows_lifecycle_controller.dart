import 'dart:async';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/settings/connection_settings_controller.dart';
import '../../core/tunnel/tunnel_engine.dart';
import '../../core/tunnel/tunnel_models.dart';
import '../../shared/theme/connection_visual_status.dart';
import '../../shared/theme/orex_palette.dart';
import '../../shared/theme/theme_controller.dart';
import '../../features/home/tunnel_controller.dart';

class WindowsLifecycleController {
  WindowsLifecycleController({
    required TunnelController tunnel,
    required ConnectionSettingsController settings,
    ThemeController? theme,
  })  : _tunnel = tunnel,
        _settings = settings,
        _theme = theme;

  static const _channel = MethodChannel('ru.orex.ray/windows_lifecycle');
  static const _networkDebounce = Duration(seconds: 3);
  static const _resumeDebounce = Duration(milliseconds: 1200);
  static const _networkCooldown = Duration(seconds: 4);

  final TunnelController _tunnel;
  final ConnectionSettingsController _settings;
  final ThemeController? _theme;

  OrexPalette? get _palette {
    final theme = _theme;
    if (theme == null) return null;
    final brightness = theme.activeTheme?.light == true
        ? Brightness.light
        : Brightness.dark;
    return OrexPalette.resolve(brightness, theme.colors);
  }

  bool _initialized = false;
  bool _exitInProgress = false;
  String? _lastTrayState;
  Future<void> _trayUpdateQueue = Future<void>.value();
  Timer? _recoveryDebounce;
  bool _recoveryInProgress = false;
  TunnelRecoveryReason? _pendingRecoveryReason;
  DateTime? _networkCooldownUntil;
  bool? _lastStartupEnabled;
  String _windowMascotPath = '';
  int _windowIconRequest = 0;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler(_handleNativeCall);
    _settings.addListener(_onSettingsChanged);
    _tunnel.addListener(_onTunnelChanged);
    _theme?.addListener(_onThemeChanged);
    unawaited(_syncWindowIcon());
    await _syncCloseBehavior();
    await _syncStartupRegistration();
    await _queueTrayStatus();
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'requestExit':
        await _shutdownAndExit();
        return;
      case 'trayDisconnect':
        await _tunnel.disconnect();
        return;
      case 'powerResume':
        _scheduleRecovery(TunnelRecoveryReason.systemResume);
        return;
      case 'networkChanged':
        _scheduleRecovery(TunnelRecoveryReason.networkChanged);
        return;
      default:
        throw MissingPluginException(
          'Unknown Windows lifecycle method: ${call.method}',
        );
    }
  }

  void _onSettingsChanged() {
    unawaited(_syncCloseBehavior());
    unawaited(_syncStartupRegistration());
  }

  void _onTunnelChanged() {
    unawaited(_queueTrayStatus());
  }

  void _onThemeChanged() {
    unawaited(_queueTrayStatus());
    unawaited(_syncWindowIcon());
  }

  Future<void> _syncWindowIcon() async {
    final path = _theme?.selectedTheme?.mascotPath ?? '';
    if (path == _windowMascotPath) return;
    _windowMascotPath = path;
    final request = ++_windowIconRequest;
    Map<String, Object>? icon;
    if (path.isNotEmpty) {
      try {
        final file = File(path);
        final bytes = await file
            .openRead(0, ThemeController.maxMascotBytes + 1)
            .fold(BytesBuilder(copy: false),
                (buffer, chunk) => buffer..add(chunk));
        if (bytes.length > ThemeController.maxMascotBytes) {
          throw const FormatException('Window mascot exceeds size limit');
        }
        final buffer = await ui.ImmutableBuffer.fromUint8List(
          bytes.takeBytes(),
        );
        final codec = await ui.instantiateImageCodecWithSize(
          buffer,
          getTargetSize: (width, height) => width >= height
              ? ui.TargetImageSize(width: width.clamp(1, 64).toInt())
              : ui.TargetImageSize(height: height.clamp(1, 64).toInt()),
        );
        try {
          final image = (await codec.getNextFrame()).image;
          try {
            final data =
                await image.toByteData(format: ui.ImageByteFormat.rawRgba);
            if (data != null) {
              icon = {
                'width': image.width,
                'height': image.height,
                'rgba': data.buffer
                    .asUint8List(data.offsetInBytes, data.lengthInBytes),
              };
            }
          } finally {
            image.dispose();
          }
        } finally {
          codec.dispose();
        }
      } on Exception catch (error) {
        debugPrint(
            'Could not decode Windows window icon: ${error.runtimeType}');
      }
    }
    if (!_initialized || request != _windowIconRequest) return;
    try {
      await _channel.invokeMethod<void>('setWindowIcon', icon);
    } on PlatformException catch (error) {
      debugPrint('Could not update Windows window icon: ${error.code}');
    }
  }

  Future<void> _queueTrayStatus() {
    // A completed older channel request must not overwrite a newer state.
    _trayUpdateQueue = _trayUpdateQueue
        .catchError((Object _) {})
        .then((_) => _syncTrayStatus());
    return _trayUpdateQueue;
  }

  void _scheduleRecovery(TunnelRecoveryReason reason) {
    if (_recoveryInProgress) {
      // Re-evaluate the network after the current recovery. A second physical
      // switch can happen while Xray is stopping/starting; dropping it would
      // leave the new TUN bound to the adapter that just disappeared. Resume
      // is stronger than a generic interface notification.
      if (_pendingRecoveryReason != TunnelRecoveryReason.systemResume ||
          reason == TunnelRecoveryReason.systemResume) {
        _pendingRecoveryReason = reason;
      }
      return;
    }

    final now = DateTime.now();
    final cooldownUntil = _networkCooldownUntil;
    if (reason == TunnelRecoveryReason.networkChanged &&
        cooldownUntil?.isAfter(now) == true) {
      // Do not drop a real interface transition just because it happened soon
      // after a previous recovery. Re-check once the short anti-loop cooldown
      // expires; the engine will ignore it if the physical adapter is unchanged.
      _recoveryDebounce?.cancel();
      _recoveryDebounce = Timer(
        cooldownUntil!.difference(now),
        () => unawaited(_runRecovery(reason)),
      );
      return;
    }

    _recoveryDebounce?.cancel();
    final delay = reason == TunnelRecoveryReason.systemResume
        ? _resumeDebounce
        : _networkDebounce;
    _recoveryDebounce = Timer(delay, () => unawaited(_runRecovery(reason)));
  }

  Future<void> _runRecovery(TunnelRecoveryReason reason) async {
    if (_recoveryInProgress) return;
    _recoveryInProgress = true;
    try {
      await _tunnel.recover(reason);
    } finally {
      _recoveryInProgress = false;
      _networkCooldownUntil = DateTime.now().add(_networkCooldown);
      final pending = _pendingRecoveryReason;
      _pendingRecoveryReason = null;
      if (pending != null && _initialized) {
        _recoveryDebounce?.cancel();
        _recoveryDebounce = Timer(_networkCooldown, () {
          if (_initialized) unawaited(_runRecovery(pending));
        });
      }
    }
  }

  Future<void> _syncStartupRegistration() async {
    if (_lastStartupEnabled == _settings.autoStart) return;
    try {
      await _channel.invokeMethod<void>(
        'setStartupEnabled',
        _settings.autoStart,
      );
      _lastStartupEnabled = _settings.autoStart;
    } catch (_) {
      // Startup registration is optional. Keep the previous cached value so a
      // later settings change or launch can retry without breaking lifecycle.
    }
  }

  Future<void> _shutdownAndExit() async {
    if (_exitInProgress) return;
    _exitInProgress = true;

    final snapshot = _tunnel.snapshot;
    if (snapshot.status != TunnelStatus.disconnected) {
      try {
        final disconnecting = snapshot.copyWith(
          status: TunnelStatus.disconnecting,
        );
        final visual = ConnectionVisualStatus.fromSnapshot(
          disconnecting,
          PingStatus.unknown,
          palette: _palette,
        );
        await _trayUpdateQueue;
        await _channel.invokeMethod<void>(
          'updateTray',
          visual.trayArguments(
            snapshot: disconnecting,
            targetName: snapshot.profile?.name.trim(),
          ),
        );
      } catch (_) {
        // Exit cleanup still has to run even if Explorer or the tray channel is
        // temporarily unavailable.
      }
    }

    try {
      await _tunnel.shutdown();
    } finally {
      await _channel.invokeMethod<void>('completeExit');
    }
  }

  Future<void> _syncCloseBehavior() async {
    await _channel.invokeMethod<void>('setCloseToTray', _settings.closeToTray);
  }

  Future<void> _syncTrayStatus() async {
    final snapshot = _tunnel.snapshot;
    final targetName = snapshot.profile?.name.trim();
    final routePing = snapshot.isConnected
        ? _tunnel.effectivePingStatusFor(snapshot.profile)
        : PingStatus.unknown;
    final visual = ConnectionVisualStatus.fromSnapshot(
      snapshot,
      routePing,
      palette: _palette,
    );
    final arguments = visual.trayArguments(
      snapshot: snapshot,
      targetName: targetName,
    );
    final stateKey = '${arguments['status']}|${arguments['label']}|'
        '${arguments['colorRgb']}|${targetName ?? ''}|'
        '${arguments['canDisconnect']}';
    if (_lastTrayState == stateKey) return;

    await _channel.invokeMethod<void>('updateTray', arguments);
    // Retry on the next notification if the platform update failed.
    _lastTrayState = stateKey;
  }

  void dispose() {
    if (!_initialized) return;
    _recoveryDebounce?.cancel();
    _settings.removeListener(_onSettingsChanged);
    _tunnel.removeListener(_onTunnelChanged);
    _theme?.removeListener(_onThemeChanged);
    _channel.setMethodCallHandler(null);
    _windowIconRequest++;
    _initialized = false;
  }
}
