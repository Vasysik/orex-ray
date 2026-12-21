import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_version.dart';
import 'geo_categories.dart';
import 'geo_rule.dart';
import '../../shared/l10n/orex_l10n.dart';

class GeoAssetStatus {
  const GeoAssetStatus({
    required this.name,
    required this.fileName,
    this.sizeBytes = 0,
    this.modifiedAt,
    this.installed = false,
  });

  final String name;
  final String fileName;
  final int sizeBytes;
  final DateTime? modifiedAt;
  final bool installed;
}

class GeoDataController extends ChangeNotifier {
  GeoDataController._({
    required SharedPreferences preferences,
    required Directory directory,
    required bool autoUpdate,
    required int updateIntervalHours,
    required DateTime? lastCheckedAt,
    required String userAgent,
  })  : _preferences = preferences,
        _directory = directory,
        _autoUpdate = autoUpdate,
        _updateIntervalHours = updateIntervalHours,
        _lastCheckedAt = lastCheckedAt,
        _userAgent = userAgent;

  static const _channel = MethodChannel('ru.orex.ray/tunnel');
  static const _autoUpdateKey = 'orex_ray_geodata_auto_update_v1';
  static const _intervalKey = 'orex_ray_geodata_interval_hours_v1';
  static const _lastCheckedKey = 'orex_ray_geodata_last_checked_v1';
  static const _maxAssetBytes = 256 * 1024 * 1024;
  static const _maxChecksumBytes = 16 * 1024;
  static const _networkTimeout = Duration(seconds: 60);
  static const _progressInterval = Duration(milliseconds: 250);

  static const _releaseBase =
      'https://raw.githubusercontent.com/Loyalsoldier/v2ray-rules-dat/release';

  final SharedPreferences _preferences;
  final Directory _directory;
  final String _userAgent;

  bool _autoUpdate;
  int _updateIntervalHours;
  DateTime? _lastCheckedAt;
  List<GeoAssetStatus> _assets = const [];
  bool _updating = false;
  double _progress = 0;
  String? _message;
  String? _error;

  static Future<GeoDataController> load({
    Directory? directoryOverride,
    OrexAppVersion appVersion = OrexAppVersion.fallback,
  }) async {
    final preferences = await SharedPreferences.getInstance();
    final directory = directoryOverride ?? await _resolveDirectory();
    await directory.create(recursive: true);
    final rawLastChecked = preferences.getString(_lastCheckedKey);
    final controller = GeoDataController._(
      preferences: preferences,
      directory: directory,
      autoUpdate: preferences.getBool(_autoUpdateKey) ?? true,
      updateIntervalHours: _validInterval(
            preferences.getInt(_intervalKey),
          ) ??
          24,
      lastCheckedAt:
          rawLastChecked == null ? null : DateTime.tryParse(rawLastChecked),
      userAgent: 'OrexRay/${appVersion.version}',
    );
    await controller.refreshStatus();
    return controller;
  }

  bool get autoUpdate => _autoUpdate;
  int get updateIntervalHours => _updateIntervalHours;
  DateTime? get lastCheckedAt => _lastCheckedAt;
  List<GeoAssetStatus> get assets => List.unmodifiable(_assets);
  bool get updating => _updating;
  double get progress => _progress;
  String? get message => _message;
  String? get error => _error;
  String get directoryPath => _directory.path;

  // Reusable values are independent of the ordered rules used by the tunnel.
  String _libraryKey(GeoField field) => 'orex_ray_geo_library_${field.name}_v1';

  Map<String, String> libraryValues(GeoField field) {
    final stored = _preferences.get(_libraryKey(field));
    if (stored == null) return {};
    if (stored is! String) throw const FormatException('Invalid library');
    final data = jsonDecode(stored);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid library');
    }
    return {
      for (final entry in data.entries)
        if (entry.value is String &&
            GeoRule.normalize(field, entry.key) == entry.key)
          entry.key: entry.value as String,
    };
  }

  Future<void> saveLibraryValues(
      GeoField field, Map<String, String> values) async {
    for (final input in values.keys) {
      if (GeoRule.normalize(field, input) != input) {
        throw const FormatException('Invalid library value');
      }
    }
    if (!await _preferences.setString(_libraryKey(field), jsonEncode(values))) {
      throw StateError('Could not save library');
    }
  }

  Future<void> setAutoUpdate(bool value) async {
    if (_autoUpdate == value) return;
    _autoUpdate = value;
    await _preferences.setBool(_autoUpdateKey, value);
    notifyListeners();
  }

  Future<void> setUpdateIntervalHours(int value) async {
    final normalized = _validInterval(value);
    if (normalized == null) {
      throw FormatException('The interval must be 12, 24, 72 or 168 hours'.tr);
    }
    if (_updateIntervalHours == normalized) return;
    _updateIntervalHours = normalized;
    await _preferences.setInt(_intervalKey, normalized);
    notifyListeners();
  }

  Future<void> maybeAutoUpdate() async {
    if (!_autoUpdate || _updating) return;
    final last = _lastCheckedAt;
    if (last != null &&
        DateTime.now().difference(last) <
            Duration(hours: _updateIntervalHours)) {
      return;
    }
    await updateNow(silent: true);
  }

  Future<void> refreshStatus() async {
    final statuses = <GeoAssetStatus>[];
    for (final item in const [
      ('GeoIP', 'geoip.dat'),
      ('GeoSite', 'geosite.dat'),
    ]) {
      final file = File(p.join(_directory.path, item.$2));
      if (await file.exists()) {
        final stat = await file.stat();
        statuses.add(GeoAssetStatus(
          name: item.$1,
          fileName: item.$2,
          installed: true,
          sizeBytes: stat.size,
          modifiedAt: stat.modified,
        ));
      } else {
        statuses.add(GeoAssetStatus(name: item.$1, fileName: item.$2));
      }
    }
    final extras = <GeoAssetStatus>[];
    await for (final entity in _directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (GeoRule.assetField(name) == null) continue;
      final stat = await entity.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      extras.add(GeoAssetStatus(
        name: name,
        fileName: name,
        sizeBytes: stat.size,
        modifiedAt: stat.modified,
        installed: true,
      ));
    }
    extras.sort((a, b) => a.name.compareTo(b.name));
    _assets = [...statuses, ...extras];
    notifyListeners();
  }

  Future<List<String>> categories(GeoAssetStatus asset) async {
    if (!_assets.contains(asset) || !asset.installed) {
      throw const FormatException('Unavailable GeoData file');
    }
    return readGeoCategories(File(p.join(_directory.path, asset.fileName)));
  }

  Future<void> importCustomAsset(String targetFileName, XFile source) async {
    if (_updating) return;
    if (targetFileName != 'geoip.dat' && targetFileName != 'geosite.dat' &&
        GeoRule.assetField(targetFileName) == null) {
      throw FormatException('Use a name like geoip_RU.dat or geosite_RU.dat'.tr);
    }
    _updating = true;
    _progress = 0;
    _error = null;
    _message = 'Importing {}…'.trf([targetFileName]);
    notifyListeners();

    final temp = File(p.join(_directory.path, '.$targetFileName.import'));
    final destination = File(p.join(_directory.path, targetFileName));
    final backup = File('${destination.path}.bak');
    try {
      if (await temp.exists()) await temp.delete();
      final sink = temp.openWrite();
      try {
        var received = 0;
        await sink.addStream(source.openRead().map((chunk) {
          received += chunk.length;
          if (received > _maxAssetBytes) {
            throw FormatException('GeoData file is larger than 256 MB'.tr);
          }
          return chunk;
        }));
        await sink.flush();
      } finally {
        await sink.close();
      }
      final length = await temp.length();
      if (length <= 0) {
        throw FormatException('An empty GeoData file is selected'.tr);
      }
      if (length > _maxAssetBytes) {
        throw FormatException('GeoData file is larger than 256 MB'.tr);
      }

      if (await backup.exists()) await backup.delete();
      if (await destination.exists()) await destination.rename(backup.path);
      try {
        await temp.rename(destination.path);
        if (await backup.exists()) await backup.delete();
      } catch (_) {
        if (await backup.exists() && !await destination.exists()) {
          await backup.rename(destination.path);
        }
        rethrow;
      }
      _message = '{} imported. Reconnect so Xray rereads the data.'.trf([targetFileName]);
      await refreshStatus();
    } on Object catch (error) {
      _error = _friendlyError(error);
      _message = null;
      if (await temp.exists()) {
        try {
          await temp.delete();
        } catch (_) {
          // Best-effort cleanup after a failed custom import.
        }
      }
    } finally {
      _updating = false;
      _progress = 0;
      notifyListeners();
    }
  }

  Future<void> updateNow({bool silent = false}) async {
    if (_updating) return;
    _updating = true;
    _progress = 0;
    _error = null;
    _message = silent ? null : 'Checking GeoData…'.tr;
    notifyListeners();

    final client = HttpClient()
      ..userAgent = _userAgent
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 30);
    try {
      const files = ['geoip.dat', 'geosite.dat'];
      for (var index = 0; index < files.length; index++) {
        final fileName = files[index];
        _message = 'Updating {}…'.trf([fileName]);
        _progress = index / files.length;
        notifyListeners();
        await _downloadVerified(client, fileName, index, files.length);
      }
      _lastCheckedAt = DateTime.now();
      await _preferences.setString(
        _lastCheckedKey,
        _lastCheckedAt!.toIso8601String(),
      );
      _message = 'GeoData updated. The new data will apply on the next connection.'.tr;
      _progress = 1;
      await refreshStatus();
    } on Object catch (error) {
      _error = _friendlyError(error);
      _message = null;
    } finally {
      client.close(force: true);
      _updating = false;
      notifyListeners();
    }
  }

  Future<void> _downloadVerified(
    HttpClient client,
    String fileName,
    int fileIndex,
    int fileCount,
  ) async {
    final expectedHash = await _downloadText(
      client,
      Uri.parse('$_releaseBase/$fileName.sha256sum'),
      maxBytes: _maxChecksumBytes,
    ).then(_parseSha256);

    final destination = File(p.join(_directory.path, fileName));
    if (await destination.exists()) {
      final localHash = await sha256.bind(destination.openRead()).first;
      if (localHash.toString().toLowerCase() == expectedHash) {
        _progress = (fileIndex + 1) / fileCount;
        notifyListeners();
        return;
      }
    }

    final uri = Uri.parse('$_releaseBase/$fileName');
    final request = await client.getUrl(uri).timeout(_networkTimeout);
    request.followRedirects = true;
    request.maxRedirects = 5;
    final response = await request.close().timeout(_networkTimeout);
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'The server returned HTTP {} for {}'.trf([response.statusCode, fileName]),
        uri: uri,
      );
    }
    if (response.contentLength > _maxAssetBytes) {
      throw FormatException('{} is larger than 256 MB'.trf([fileName]));
    }

    final temp = File(p.join(_directory.path, '.$fileName.download'));
    if (await temp.exists()) await temp.delete();
    final sink = temp.openWrite();
    final total = response.contentLength;
    var received = 0;
    var lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);
    Object? downloadError;
    StackTrace? downloadStackTrace;
    try {
      await for (final chunk in response.timeout(_networkTimeout)) {
        received += chunk.length;
        if (received > _maxAssetBytes) {
          throw FormatException('{} is larger than 256 MB'.trf([fileName]));
        }
        sink.add(chunk);
        final now = DateTime.now();
        if (total > 0 && now.difference(lastProgressAt) >= _progressInterval) {
          lastProgressAt = now;
          _progress = (fileIndex + (received / total)) / fileCount;
          notifyListeners();
        }
      }
      await sink.flush();
    } catch (error, stackTrace) {
      downloadError = error;
      downloadStackTrace = stackTrace;
    } finally {
      await sink.close();
    }
    if (downloadError != null) {
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {
        // Preserve the original network/size error.
      }
      Error.throwWithStackTrace(downloadError, downloadStackTrace!);
    }

    _progress = (fileIndex + 1) / fileCount;
    notifyListeners();

    final actualHash = await sha256.bind(temp.openRead()).first;
    final actual = actualHash.toString().toLowerCase();
    if (actual != expectedHash) {
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {
        // The checksum failure is the important error; temp cleanup is best effort.
      }
      throw StateError('SHA-256 mismatch for {}'.trf([fileName]));
    }

    final backup = File('${destination.path}.bak');
    if (await backup.exists()) await backup.delete();
    if (await destination.exists()) await destination.rename(backup.path);
    try {
      await temp.rename(destination.path);
      if (await backup.exists()) await backup.delete();
    } catch (_) {
      if (await backup.exists() && !await destination.exists()) {
        await backup.rename(destination.path);
      }
      rethrow;
    }
  }

  Future<String> _downloadText(
    HttpClient client,
    Uri uri, {
    required int maxBytes,
  }) async {
    final request = await client.getUrl(uri).timeout(_networkTimeout);
    request.followRedirects = true;
    request.maxRedirects = 5;
    final response = await request.close().timeout(_networkTimeout);
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    if (response.contentLength > maxBytes) {
      throw FormatException('The GeoData server response is too large'.tr);
    }

    final bytes = <int>[];
    await for (final chunk in response.timeout(_networkTimeout)) {
      bytes.addAll(chunk);
      if (bytes.length > maxBytes) {
        throw FormatException('The GeoData server response is too large'.tr);
      }
    }
    return utf8.decode(bytes);
  }

  String _parseSha256(String value) {
    final token = value.trim().split(RegExp(r'\s+')).first.toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(token)) {
      throw FormatException('Invalid GeoData checksum'.tr);
    }
    return token;
  }

  String _friendlyError(Object error) {
    final text = error.toString();
    if (text.contains('SocketException') || text.contains('HttpException')) {
      return 'Failed to download GeoData. Check your internet connection and try again.'.tr;
    }
    return text.replaceFirst('Bad state: ', '').replaceFirst('FormatException: ', '');
  }

  static Future<Directory> _resolveDirectory() async {
    if (Platform.isAndroid) {
      try {
        final path = await _channel.invokeMethod<String>('assetDirectory');
        if (path != null && path.trim().isNotEmpty) return Directory(path);
      } catch (_) {
        // Fall back to the standard app support directory.
      }
    }
    final support = await getApplicationSupportDirectory();
    if (Platform.isWindows) return Directory(p.join(support.path, 'xray-core'));
    return Directory(p.join(support.path, 'xray'));
  }

  static int? _validInterval(int? value) =>
      const {12, 24, 72, 168}.contains(value) ? value : null;
}
