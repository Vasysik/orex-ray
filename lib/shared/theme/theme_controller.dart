import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'orex_palette.dart';
import 'orex_builtin_presets.dart';
import 'simple_theme_profile.dart';
import '../../shared/l10n/orex_l10n.dart';

/// Saved theme definitions are lightweight (name, colors, private mascot
/// path). Exported JSON embeds the actual mascot bytes and is self-contained.
/// No image or preset asset I/O happens in load(), avoiding widget-test stalls.
class ThemeController extends ChangeNotifier {
  ThemeController._(
    this._mode,
    this._glassEnabled,
    this._launcherIconFollowsTheme,
    this._hideAddresses,
    this._selectedId,
    List<SimpleThemeProfile> themes,
  ) : _themes = themes;

  static const _modeKey = 'orex_ray_theme_mode';
  static const _hideAddressesKey = 'orex_ray_hide_addresses_v1';
  static const _glassKey = 'orex_ray_glass_enabled';
  static const _launcherIconKey = 'orex_ray_launcher_icon_follows_theme';
  static const _themesKey = 'orex_ray_simple_themes_v1';
  static const _selectedKey = 'orex_ray_simple_selected_theme_v1';
  static const maxMascotBytes = 6 * 1024 * 1024;
  static const maxThemeJsonBytes = 9 * 1024 * 1024;

  ThemeMode _mode;
  ThemeMode get mode => _mode;
  bool _hideAddresses;
  bool get hideAddresses => _hideAddresses;
  bool _glassEnabled;
  bool get glassEnabled => _glassEnabled;
  bool _launcherIconFollowsTheme;
  bool get launcherIconFollowsTheme => _launcherIconFollowsTheme;
  String? _selectedId;
  int _selectionRequest = 0;
  bool _disposed = false;
  String? get selectedId => _selectedId;
  final List<SimpleThemeProfile> _themes;
  List<SimpleThemeProfile> get themes => List.unmodifiable(_themes);
  List<SimpleThemeProfile> get customThemes =>
      List.unmodifiable(_themes.where((t) => !t.builtin));

  SimpleThemeProfile? get selectedTheme {
    for (final item in _themes) {
      if (item.id == _selectedId) {
        return item;
      }
    }
    return null;
  }

  // Unsaved theme editor state. Remains active across screen navigation,
  // but is never written to SharedPreferences until Save is pressed.
  SimpleThemeProfile? _draft;
  Uint8List? _draftMascotBytes;
  bool _draftMascotReset = false;
  String? get editingThemeId => _draft?.id;
  SimpleThemeProfile? get editingTheme => _draft == null ? null : selectedTheme;
  SimpleThemeProfile? get activeTheme => _draft ?? selectedTheme;
  Map<String, Color> get colors => activeTheme?.colors ?? const {};
  String get mascotPath =>
      _draftMascotReset ? '' : (activeTheme?.mascotPath ?? '');
  Uint8List? get mascotBytes => _draftMascotBytes;
  bool get draftMascotReset => _draftMascotReset;
  bool get effectiveGlassEnabled =>
      _glassEnabled && (activeTheme?.glassEnabled ?? true);

  void startEditing(String id) {
    final target = _themes.where((t) => t.id == id && !t.builtin).firstOrNull;
    if (target == null || id != _selectedId) {
      throw FormatException('Select your own theme to edit'.tr);
    }
    if (_draft?.id == id) return;
    ++_selectionRequest;
    _draft = target;
    _draftMascotBytes = null;
    _draftMascotReset = false;
    notifyListeners();
  }

  void updateEditing({
    String? name,
    Map<String, Color>? colors,
    bool? light,
    bool? glassEnabled,
    double? opacity,
    double? blur,
    double? glow,
    Uint8List? mascotBytes,
    bool resetMascot = false,
  }) {
    final current = _draft;
    if (current == null) return;
    _draft = current.copyWith(
      name: name,
      colors: colors ?? current.colors,
      light: light,
      glassEnabled: glassEnabled,
      glassOpacity: opacity,
      glassBlur: blur,
      glassGlow: glow,
    );
    if (mascotBytes != null) {
      _draftMascotBytes = mascotBytes;
      _draftMascotReset = false;
    } else if (resetMascot) {
      _draftMascotBytes = null;
      _draftMascotReset = true;
    }
    notifyListeners();
  }

  void cancelEditing() {
    if (_draft == null) return;
    _draft = null;
    _draftMascotBytes = null;
    _draftMascotReset = false;
    notifyListeners();
  }

  static Future<ThemeController> load() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = switch (prefs.getString(_modeKey)) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    final profiles = <SimpleThemeProfile>[];
    final raw = prefs.getString(_themesKey);
    if (raw != null) {
      try {
        final data = jsonDecode(raw);
        if (data is List) {
          for (final entry in data) {
            try {
              if (entry is Map) {
                profiles.add(SimpleThemeProfile.fromStoredJson(
                  Map<String, dynamic>.from(entry),
                ));
              }
            } on Object {
              // Ignore a broken entry without discarding other saved themes.
            }
          }
        }
      } on Object {
        // A damaged preference must not prevent app startup.
      }
    }
    // Upgrade previously selected built-in presets without loading megabytes
    // of Base64 mascot JSON during application startup. Custom copies are
    // deliberately untouched; their palettes belong to their owners.
    for (var i = 0; i < profiles.length; i++) {
      final profile = profiles[i];
      // Older editor versions stored every untouched classic color and a
      // 22% halo on newly created themes. Upgrade only untouched classic
      // copies; deliberate user palettes and glass settings stay unchanged.
      final classicPalette = OrexPalette.resolve(Brightness.dark, const {});
      if (!profile.builtin &&
          !profile.light &&
          profile.mascotPath.isEmpty &&
          profile.glassOpacity == SimpleThemeProfile.defaultGlassOpacity &&
          profile.glassBlur == SimpleThemeProfile.defaultGlassBlur &&
          profile.glassGlow == 0.22 &&
          profile.colors.entries.every(
            (entry) =>
                classicPalette.role(entry.key).toARGB32() ==
                entry.value.toARGB32(),
          )) {
        profiles[i] = profile.copyWith(
          colors: const {},
          glassGlow: SimpleThemeProfile.defaultGlassGlow,
        );
        continue;
      }
    }
    final selected = prefs.getString(_selectedKey);
    return ThemeController._(
      mode,
      prefs.getBool(_glassKey) ?? true,
      prefs.getBool(_launcherIconKey) ?? false,
      prefs.getBool(_hideAddressesKey) ?? false,
      profiles.any((item) => item.id == selected) ? selected : null,
      profiles,
    );
  }

  String _nextId() =>
      'user_${DateTime.now().microsecondsSinceEpoch}_${_themes.length}';

  Future<void> _saveThemes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _themesKey,
      jsonEncode(_themes.map((item) => item.toStoredJson()).toList()),
    );
    if (_selectedId == null) {
      await prefs.remove(_selectedKey);
    } else {
      await prefs.setString(_selectedKey, _selectedId!);
    }
    if (!_disposed) notifyListeners();
  }

  Future<SimpleThemeProfile> createTheme(String name) async {
    if (name.trim().isEmpty) {
      throw FormatException('Enter a theme name'.tr);
    }
    ++_selectionRequest;
    final source = selectedTheme;
    final theme = SimpleThemeProfile(
      id: _nextId(),
      name: name.trim(),
      colors: source?.colors ?? const {},
      mascotPath: source?.mascotPath ?? '',
      builtin: false,
      light: source?.light ?? false,
      glassEnabled: source?.glassEnabled ?? true,
      glassOpacity:
          source?.glassOpacity ?? SimpleThemeProfile.defaultGlassOpacity,
      glassBlur: source?.glassBlur ?? SimpleThemeProfile.defaultGlassBlur,
      glassGlow: source?.glassGlow ?? SimpleThemeProfile.defaultGlassGlow,
    );
    _themes.add(theme);
    _selectedId = theme.id;
    await _saveThemes();
    return theme;
  }

  Future<void> selectTheme(String? id) async {
    if (id != null && !_themes.any((item) => item.id == id)) {
      throw FormatException('Theme not found'.tr);
    }
    final builtin =
        _themes.where((theme) => theme.id == id && theme.builtin).firstOrNull;
    final preset = OrexBuiltinPreset.values
        .where((item) => item.storageId == builtin?.id)
        .firstOrNull;
    if (preset != null) {
      await selectBuiltin(preset.id);
      return;
    }
    ++_selectionRequest;
    if (_selectedId == id) return;
    cancelEditing();
    _selectedId = id;
    await _saveThemes();
  }

  /// Refreshes only the selected built-in at startup. Other presets load
  /// on selection, without background writes to user preferences.
  Future<void> ensureDefaultBuiltin() async {
    final selected = selectedTheme;
    if (selected == null) {
      await selectBuiltin(OrexBuiltinPreset.defaultId);
    } else if (selected.builtin) {
      final preset = OrexBuiltinPreset.values
          .where((item) => item.storageId == selected.id)
          .firstOrNull;
      if (preset != null) await selectBuiltin(preset.id);
    }
  }

  bool _isCurrentSelection(int request) =>
      !_disposed && request == _selectionRequest;

  static Future<bool> _matchesMascot(String path, String? expected) async {
    if (expected == null) return path.isEmpty;
    if (path.isEmpty) return false;
    try {
      final file = File(path);
      if (await file.length() > maxMascotBytes) return false;
      final digest =
          await sha256.bind(file.openRead(0, maxMascotBytes + 1)).first;
      return digest.toString() == expected;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> selectBuiltin(String id) async {
    final preset =
        OrexBuiltinPreset.values.where((p) => p.id == id).firstOrNull;
    if (preset == null) throw FormatException('Built-in theme not found'.tr);
    if (_disposed) return;
    final request = ++_selectionRequest;
    final stored =
        _themes.where((item) => item.id == preset.storageId).firstOrNull;
    final metadata = await preset.loadRevision();
    if (!_isCurrentSelection(request)) return;
    final previousPath = stored?.mascotPath ?? '';
    final canReuseMascot =
        await _matchesMascot(previousPath, metadata.mascotHash);
    if (!_isCurrentSelection(request)) return;
    if (stored != null &&
        stored.presetRevision == metadata.revision &&
        canReuseMascot) {
      if (_selectedId != stored.id) {
        cancelEditing();
        if (!_isCurrentSelection(request)) return;
        _selectedId = stored.id;
        await _saveThemes();
      }
      return;
    }
    final contents = await rootBundle.loadString(preset.assetPath);
    if (utf8.encode(contents).length > maxThemeJsonBytes) {
      throw FormatException('The built-in theme is too large'.tr);
    }
    final revision =
        sha256.convert(utf8.encode(contents.replaceAll('\r\n', '\n')));
    if (revision.toString() != metadata.revision) {
      throw const FormatException('Built-in preset revision mismatch');
    }
    final data = jsonDecode(contents);
    if (data is! Map ||
        data['format'] != 'orexray-theme' ||
        data['version'] != 1 ||
        data['name'] is! String ||
        (data['name'] as String).trim().isEmpty) {
      throw FormatException('Invalid built-in theme format'.tr);
    }
    final colors = SimpleThemeProfile.parseColors(data['colors']);
    final (opacity, blur, glow) = SimpleThemeProfile.parseGlass(data['glass']);
    // The mascot is optional: presets without one fall back to the default
    // squirrel, exactly like a user theme with the mascot reset.
    final encoded = data['mascot'];
    Uint8List? mascotBytes;
    if (encoded != null) {
      if (encoded is! String ||
          !encoded.startsWith('data:image/') ||
          !encoded.contains(';base64,')) {
        throw FormatException('Invalid built-in theme mascot data'.tr);
      }
      final parts = encoded.split(';base64,');
      if (parts.length != 2 ||
          parts.last.length > maxMascotBytes * 4 ~/ 3 + 8) {
        throw FormatException('Invalid mascot data'.tr);
      }
      mascotBytes = base64Decode(parts.last);
      final mime = _mimeType(mascotBytes);
      if (parts.first != 'data:$mime') {
        throw FormatException('Invalid mascot type'.tr);
      }
    }
    if ((mascotBytes == null ? null : sha256.convert(mascotBytes).toString()) !=
        metadata.mascotHash) {
      throw const FormatException('Built-in mascot checksum mismatch');
    }
    if (!_isCurrentSelection(request)) return;
    final path = mascotBytes == null
        ? ''
        : canReuseMascot
            ? previousPath
            : await _storeMascot(mascotBytes);
    if (!_isCurrentSelection(request)) return;
    final entry = SimpleThemeProfile(
      id: preset.storageId,
      name: (data['name'] as String).trim(),
      colors: colors,
      mascotPath: path,
      builtin: true,
      presetRevision: metadata.revision,
      light: data['light'] == true,
      glassEnabled: (data['glass'] is Map)
          ? (data['glass'] as Map)['enabled'] != false
          : true,
      glassOpacity: opacity,
      glassBlur: blur,
      glassGlow: glow,
    );
    final existingIndex = _themes.indexWhere((theme) => theme.id == entry.id);
    cancelEditing();
    if (!_isCurrentSelection(request)) return;
    if (existingIndex >= 0) {
      _themes[existingIndex] = entry;
    } else {
      _themes.add(entry);
    }
    _selectedId = entry.id;
    await _saveThemes();
  }

  Future<void> renameTheme(String id, String name) async {
    if (_themes.any((t) => t.id == id && t.builtin)) {
      throw FormatException('A built-in theme can only be copied'.tr);
    }
    if (name.trim().isEmpty) {
      throw FormatException('Enter a theme name'.tr);
    }
    _updateTheme(id, (item) => item.copyWith(name: name.trim()));
    await _saveThemes();
  }

  Future<void> deleteTheme(String id) async {
    if (_themes.any((t) => t.id == id && t.builtin)) {
      throw FormatException('A built-in theme cannot be deleted'.tr);
    }
    _themes.removeWhere((item) => item.id == id);
    if (_selectedId == id) {
      ++_selectionRequest;
      _selectedId = null;
    }
    await _saveThemes();
  }

  void _updateTheme(
    String id,
    SimpleThemeProfile Function(SimpleThemeProfile) update,
  ) {
    final index = _themes.indexWhere((item) => item.id == id);
    if (index < 0) {
      throw FormatException('Create a theme first'.tr);
    }
    if (_themes[index].builtin) {
      throw FormatException('Create a copy of the built-in theme first'.tr);
    }
    _themes[index] = update(_themes[index]);
  }

  /// One atomic preference update from the editor, after validating fields.
  Future<void> updateThemeDesign(
    String id, {
    required String name,
    required Map<String, Color> colors,
    required bool light,
    bool glassEnabled = true,
    required double opacity,
    required double blur,
    required double glow,
  }) async {
    if (name.trim().isEmpty || name.trim().length > 80) {
      throw FormatException('The theme name must be up to 80 characters'.tr);
    }
    for (final role in colors.keys) {
      if (!OrexPalette.roles.containsKey(role)) {
        throw FormatException('Unknown theme color'.tr);
      }
    }
    SimpleThemeProfile.validateGlass(opacity, blur, glow);
    _updateTheme(
        id,
        (theme) => theme.copyWith(
              name: name.trim(),
              colors: Map.of(colors),
              light: light,
              glassEnabled: glassEnabled,
              glassOpacity: opacity,
              glassBlur: blur,
              glassGlow: glow,
            ));
    await _saveThemes();
  }

  Future<String> exportBuiltinJson(String presetId) async {
    final preset =
        OrexBuiltinPreset.values.where((p) => p.id == presetId).firstOrNull;
    if (preset == null) throw FormatException('Built-in theme not found'.tr);
    return rootBundle.loadString(preset.assetPath);
  }

  Future<void> setColor(String role, Color color) async {
    if (!OrexPalette.roles.containsKey(role)) {
      throw ArgumentError.value(role, 'role', 'Unknown color role');
    }
    final current = selectedTheme;
    if (current == null) {
      throw FormatException('Create a theme first'.tr);
    }
    _updateTheme(
        current.id,
        (item) => item.copyWith(
              colors: {...item.colors, role: color},
            ));
    await _saveThemes();
  }

  Future<void> resetColor(String role) async {
    final current = selectedTheme;
    if (current == null) {
      return;
    }
    final next = Map<String, Color>.from(current.colors)..remove(role);
    _updateTheme(current.id, (item) => item.copyWith(colors: next));
    await _saveThemes();
  }

  /// Preview changes without I/O during slider drag; save once on drag end.
  void previewGlass({
    double? opacity,
    double? blur,
    double? glow,
  }) {
    final current = selectedTheme;
    if (current == null) {
      return;
    }
    final nextOpacity = opacity ?? current.glassOpacity;
    final nextBlur = blur ?? current.glassBlur;
    final nextGlow = glow ?? current.glassGlow;
    SimpleThemeProfile.validateGlass(nextOpacity, nextBlur, nextGlow);
    _updateTheme(
        current.id,
        (item) => item.copyWith(
              glassOpacity: nextOpacity,
              glassBlur: nextBlur,
              glassGlow: nextGlow,
            ));
    notifyListeners();
  }

  Future<void> saveGlass() => _saveThemes();

  static String _mimeType(Uint8List bytes) {
    if (bytes.length > maxMascotBytes || bytes.length < 4) {
      throw FormatException('The image must be up to 6 MB'.tr);
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a) {
      return 'image/png';
    }
    if (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
      return 'image/jpeg';
    }
    if (bytes.length >= 12 &&
        ascii.decode(bytes.sublist(0, 4)) == 'RIFF' &&
        ascii.decode(bytes.sublist(8, 12)) == 'WEBP') {
      return 'image/webp';
    }
    throw FormatException('PNG, JPEG and WebP are supported'.tr);
  }

  Future<void> setMascot(Uint8List bytes) async {
    final current = selectedTheme;
    if (current == null) {
      throw FormatException('Create a theme first'.tr);
    }
    final path = await _storeMascot(bytes);
    _updateTheme(current.id, (item) => item.copyWith(mascotPath: path));
    await _saveThemes();
  }

  Future<String> _storeMascot(Uint8List bytes) async {
    final mime = _mimeType(bytes);
    final dir = await getApplicationSupportDirectory();
    final extension = mime == 'image/png'
        ? 'png'
        : mime == 'image/jpeg'
            ? 'jpg'
            : 'webp';
    final path = '${dir.path}${Platform.pathSeparator}'
        'orexray_theme_${DateTime.now().microsecondsSinceEpoch}.$extension';
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  Future<void> resetMascot() async {
    final current = selectedTheme;
    if (current == null) {
      return;
    }
    _updateTheme(current.id, (item) => item.copyWith(mascotPath: ''));
    await _saveThemes();
  }

  /// Portable, self-contained theme JSON. The local private file path is never
  /// exposed; the image is embedded in the exported document.
  Future<String> exportThemeJson(String id) async {
    final theme = _themes.where((item) => item.id == id).firstOrNull;
    if (theme == null) {
      throw FormatException('Theme not found'.tr);
    }
    String? mascot;
    if (theme.mascotPath.isNotEmpty) {
      final bytes = await File(theme.mascotPath).readAsBytes();
      final mime = _mimeType(bytes);
      mascot = 'data:$mime;base64,${base64Encode(bytes)}';
    }
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'orexray-theme',
      'version': 1,
      'name': theme.name,
      'colors': theme.toStoredJson()['colors'],
      'light': theme.light,
      'glass': theme.glassJson,
      'mascot': mascot,
    });
  }

  Future<SimpleThemeProfile> importThemeJson(String text) async {
    if (utf8.encode(text).length > maxThemeJsonBytes) {
      throw FormatException('The theme file is too large'.tr);
    }
    final raw = jsonDecode(text);
    if (raw is! Map ||
        raw['format'] != 'orexray-theme' ||
        raw['version'] != 1) {
      throw FormatException('This is not an OrexRay JSON theme'.tr);
    }
    final name = raw['name'];
    if (name is! String || name.trim().isEmpty || name.length > 80) {
      throw FormatException('Invalid theme name'.tr);
    }
    final colors = SimpleThemeProfile.parseColors(raw['colors']);
    final (opacity, blur, glow) = SimpleThemeProfile.parseGlass(raw['glass']);
    String path = '';
    final mascot = raw['mascot'];
    if (mascot != null) {
      if (mascot is! String ||
          !mascot.startsWith('data:image/') ||
          !mascot.contains(';base64,')) {
        throw FormatException('Invalid theme image'.tr);
      }
      final parts = mascot.split(';base64,');
      if (parts.length != 2 ||
          parts.last.length > (maxMascotBytes * 4 ~/ 3 + 8)) {
        throw FormatException('Image too large'.tr);
      }
      final bytes = base64Decode(parts.last);
      final mime = _mimeType(bytes);
      if (parts.first != 'data:$mime') {
        throw FormatException('Image type does not match its content'.tr);
      }
      path = await _storeMascot(bytes);
    }
    final imported = SimpleThemeProfile(
      id: _nextId(),
      name: name.trim(),
      colors: colors,
      mascotPath: path,
      light: raw['light'] == true,
      glassEnabled: (raw['glass'] is Map)
          ? (raw['glass'] as Map)['enabled'] != false
          : true,
      glassOpacity: opacity,
      glassBlur: blur,
      glassGlow: glow,
    );
    _themes.add(imported);
    ++_selectionRequest;
    _selectedId = imported.id;
    await _saveThemes();
    return imported;
  }

  Future<void> setHideAddresses(bool enabled) async {
    if (_hideAddresses == enabled) return;
    _hideAddresses = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_hideAddressesKey, _hideAddresses);
  }

  Future<void> setGlassEnabled(bool enabled) async {
    if (_glassEnabled == enabled) {
      return;
    }
    _glassEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_glassKey, enabled);
  }

  Future<void> setLauncherIconFollowsTheme(bool enabled) async {
    if (_launcherIconFollowsTheme == enabled) return;
    _launcherIconFollowsTheme = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_launcherIconKey, _launcherIconFollowsTheme);
  }

  Future<void> setMode(ThemeMode mode) async {
    if (_mode == mode) {
      return;
    }
    _mode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modeKey, mode.name);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
