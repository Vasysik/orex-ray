import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as images;
import 'package:orex_ray/shared/theme/orex_builtin_presets.dart';
import 'package:orex_ray/shared/theme/orex_theme.dart';
import 'package:orex_ray/shared/theme/orex_palette.dart';
import 'package:orex_ray/shared/theme/simple_theme_profile.dart';
import 'package:orex_ray/shared/theme/theme_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('theme-based launcher icon is opt-in and persists', () async {
    SharedPreferences.setMockInitialValues({});
    final original = await ThemeController.load();
    addTearDown(original.dispose);
    expect(original.launcherIconFollowsTheme, isFalse);
    await original.setLauncherIconFollowsTheme(true);

    final enabled = await ThemeController.load();
    addTearDown(enabled.dispose);
    expect(enabled.launcherIconFollowsTheme, isTrue);
    await enabled.setLauncherIconFollowsTheme(false);

    final disabled = await ThemeController.load();
    addTearDown(disabled.dispose);
    expect(disabled.launcherIconFollowsTheme, isFalse);
  });

  test('classic Orex retains exact original Material styling', () {
    final base = OrexTheme.dark;
    final classic = OrexTheme.withColors(Brightness.dark, const {});
    expect(classic.colorScheme, base.colorScheme);
    expect(classic.filledButtonTheme.style?.backgroundColor?.resolve({}),
        base.filledButtonTheme.style?.backgroundColor?.resolve({}));
    expect(classic.iconTheme.color, base.iconTheme.color);
  });

  test('built-in preset JSONs are valid, mascot is optional', () async {
    for (final preset in OrexBuiltinPreset.values) {
      final contents = await rootBundle.loadString(preset.assetPath);
      final parsed = jsonDecode(contents) as Map<String, dynamic>;
      expect(parsed['format'], 'orexray-theme');
      expect(parsed['description'], isA<String>());
      expect((parsed['description'] as String).trim(), isNotEmpty);
      final preview = await preset.loadPreview();
      expect(preview, isNotNull);
      expect(preview!.name, parsed['name']);
      expect(preview.description, parsed['description']);
      expect(preview.accent,
          SimpleThemeProfile.parseColors(parsed['colors'])['accent']);
      // Presets without a mascot (classic) fall back to the default
      // squirrel; presets with one embed the image bytes.
      final mascot = parsed['mascot'];
      if (mascot == null) {
        expect(preview.mascotBytes, isNull);
      } else {
        expect(preview.mascotBytes, isNotEmpty);
        expect(mascot as String, startsWith('data:image/'));
        expect(base64Decode(mascot.split(';base64,').last), isNotEmpty);
      }
      expect(parsed['colors'], isA<Map>());
    }
  });

  test('create, select, edit and reload themes without loading image assets',
      () async {
    SharedPreferences.setMockInitialValues({});
    final controller = await ThemeController.load();
    addTearDown(controller.dispose);
    expect(controller.selectedTheme, isNull);
    expect(controller.glassEnabled, isTrue);

    final created = await controller.createTheme('Первая тема');
    await controller.setColor('accent', const Color(0xFF33CC77));
    await controller.setColor('background', const Color(0xFF131313));
    controller.previewGlass(opacity: 0.35, blur: 12, glow: 0.8);
    await controller.saveGlass();
    await controller.renameTheme(created.id, 'Зелёная');
    final reloaded = await ThemeController.load();
    addTearDown(reloaded.dispose);
    expect(reloaded.selectedTheme?.name, 'Зелёная');
    expect(reloaded.colors['accent'], const Color(0xFF33CC77));
    expect(reloaded.colors['background'], const Color(0xFF131313));
    expect(reloaded.selectedTheme?.glassOpacity, 0.35);
    expect(reloaded.selectedTheme?.glassBlur, 12);
    expect(reloaded.selectedTheme?.glassGlow, 0.8);

    await reloaded.resetColor('accent');
    expect(reloaded.colors.containsKey('accent'), isFalse);
    await reloaded.selectTheme(null);
    expect(reloaded.selectedTheme, isNull);
    expect(reloaded.colors, isEmpty);
    expect(reloaded.mascotPath, isEmpty);
  });

  test('copying classic Orex starts with the same palette and no panel halo',
      () async {
    SharedPreferences.setMockInitialValues({});
    final controller = await ThemeController.load();
    addTearDown(controller.dispose);
    final copy = await controller.createTheme('Классический — копия');
    expect(copy.colors, isEmpty);
    expect(copy.mascotPath, isEmpty);
    expect(copy.light, isFalse);
    expect(copy.glassGlow, 0);
    expect(copy.glassOpacity, SimpleThemeProfile.defaultGlassOpacity);
    expect(copy.glassBlur, SimpleThemeProfile.defaultGlassBlur);
    expect(OrexTheme.withColors(Brightness.dark, copy.colors).colorScheme,
        OrexTheme.dark.colorScheme);
  });

  test('untouched old classic copies drop the accidental 22 percent glow',
      () async {
    final classicPalette = OrexPalette.resolve(Brightness.dark, const {});
    final oldCopy = SimpleThemeProfile(
      id: 'user_old_classic',
      name: 'Classic copy',
      colors: {
        for (final role in OrexPalette.roles.keys)
          role: classicPalette.role(role),
      },
      glassGlow: 0.22,
    );
    SharedPreferences.setMockInitialValues({
      'orex_ray_simple_themes_v1': jsonEncode([oldCopy.toStoredJson()]),
      'orex_ray_simple_selected_theme_v1': oldCopy.id,
    });
    final loaded = await ThemeController.load();
    addTearDown(loaded.dispose);
    expect(loaded.selectedTheme?.colors, isEmpty);
    expect(loaded.selectedTheme?.glassGlow, 0);
  });

  test('signed glass halo survives self-contained JSON', () async {
    SharedPreferences.setMockInitialValues({});
    final controller = await ThemeController.load();
    addTearDown(controller.dispose);
    final copy = await controller.createTheme('Теневой Orex');
    await controller.updateThemeDesign(
      copy.id,
      name: copy.name,
      colors: copy.colors,
      light: copy.light,
      opacity: copy.glassOpacity,
      blur: copy.glassBlur,
      glow: -0.85,
    );
    final json = await controller.exportThemeJson(copy.id);
    expect((jsonDecode(json) as Map)['glass']['glow'], -0.85);
    final imported = await controller.importThemeJson(json);
    expect(imported.glassGlow, -0.85);
    expect(() => SimpleThemeProfile.validateGlass(0.55, 18, -0.86),
        throwsFormatException);
    expect(() => SimpleThemeProfile.validateGlass(0.55, 18, 0.86),
        throwsFormatException);
  });

  test('export/import gives independent themes with JSON palette', () async {
    SharedPreferences.setMockInitialValues({});
    final controller = await ThemeController.load();
    addTearDown(controller.dispose);
    await controller.createTheme('Нуар');
    await controller.setColor('accent', const Color(0xFFD0D0D0));
    final originalId = controller.selectedId;
    final portable = await controller.exportThemeJson(originalId!);
    final decoded = jsonDecode(portable) as Map<String, dynamic>;
    expect(decoded['format'], 'orexray-theme');
    expect(decoded['version'], 1);
    expect(decoded['mascot'], isNull);
    expect((decoded['colors'] as Map)['accent'], '#ffd0d0d0');
    expect((decoded['glass'] as Map)['opacity'],
        SimpleThemeProfile.defaultGlassOpacity);
    expect(portable.contains('mascotPath'), isFalse);

    final imported = await controller.importThemeJson(portable);
    expect(imported.id, isNot(originalId));
    expect(controller.themes, hasLength(2));
    expect(controller.selectedId, imported.id);
    expect(controller.colors['accent'], const Color(0xFFD0D0D0));
    expect(controller.selectedTheme?.glassBlur,
        SimpleThemeProfile.defaultGlassBlur);
    await controller.deleteTheme(originalId);
    expect(controller.themes, hasLength(1));
  });

  test('invalid JSON never changes themes', () async {
    SharedPreferences.setMockInitialValues({});
    final controller = await ThemeController.load();
    addTearDown(controller.dispose);
    await expectLater(
      controller.importThemeJson('{"format":"unknown","version":1}'),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      controller.importThemeJson(jsonEncode({
        'format': 'orexray-theme',
        'version': 1,
        'name': 'Unsafe',
        'colors': {'accent': 'not-a-color'},
        'mascot': null,
      })),
      throwsA(isA<FormatException>()),
    );
    expect(controller.themes, isEmpty);
  });

  test('invalid glass parameters are rejected before importing', () async {
    SharedPreferences.setMockInitialValues({});
    final controller = await ThemeController.load();
    addTearDown(controller.dispose);
    await expectLater(
      controller.importThemeJson(jsonEncode({
        'format': 'orexray-theme',
        'version': 1,
        'name': 'Invalid',
        'colors': <String, String>{},
        'glass': {'opacity': 8, 'blur': 18, 'glow': 0.2},
      })),
      throwsA(isA<FormatException>()),
    );
    expect(controller.themes, isEmpty);
  });

  test('color parser accepts hex and rejects unknown roles', () {
    expect(
      SimpleThemeProfile.parseColors({'text': '#FFFFFF'})['text'],
      const Color(0xFFFFFFFF),
    );
    expect(
      () => SimpleThemeProfile.parseColors({'not_a_role': '#FFAABBCC'}),
      throwsFormatException,
    );
    expect(OrexPalette.roles, contains('border'));
  });

  test('Soft Lime and Noir use calm, dark palette presets', () async {
    final lime = jsonDecode(await rootBundle.loadString(
      'assets/themes/presets/cabbage.json',
    )) as Map<String, dynamic>;
    final noir = jsonDecode(await rootBundle.loadString(
      'assets/themes/presets/noir.json',
    )) as Map<String, dynamic>;
    expect(lime['light'], isFalse);
    expect((lime['colors'] as Map)['background'], '#FF0E140A');
    expect((lime['colors'] as Map)['surface'], '#FF1C2812');
    expect((lime['colors'] as Map)['accent'], '#FFC9E279');
    expect(noir['name'], 'Oreshka Gray theme');
    expect((noir['colors'] as Map)['accent'], '#FFCB8552');
    expect((noir['colors'] as Map)['secondary'], '#FFA46742');
    expect((noir['colors'] as Map)['background'], '#FF202020');
    expect((noir['colors'] as Map)['surface'], '#FF2B2B2B');
    expect((noir['glass'] as Map)['enabled'], isTrue);
    expect((noir['glass'] as Map)['opacity'], 0.64);
    expect((noir['glass'] as Map)['blur'], 18);
    // A self-contained preset must still carry its own mascot bytes.
    expect(lime['mascot'], startsWith('data:image/webp;base64,'));
    expect(noir['mascot'], startsWith('data:image/png;base64,'));
  });

  test('Gray mascot keeps the original squirrel, shell and globe colors',
      () async {
    final originalData =
        await rootBundle.load('assets/images/orexray_logo.png');
    final original = images.decodePng(originalData.buffer.asUint8List(
      originalData.offsetInBytes,
      originalData.lengthInBytes,
    ))!;
    const preset = OrexBuiltinPreset(OrexBuiltinPreset.defaultId);
    final preview = (await preset.loadPreview())!;
    final gray = images.decodePng(preview.mascotBytes!)!;
    expect((gray.width, gray.height), (original.width, original.height));

    (num, num, num, num) rgba(images.Image image, int x, int y) {
      final pixel = image.getPixel(x, y);
      return (pixel.r, pixel.g, pixel.b, pixel.a);
    }

    for (final (x, y) in [
      (0, 0),
      (626, 120),
      (540, 780),
      (710, 1020),
      (840, 680)
    ]) {
      expect(rgba(gray, x, y), rgba(original, x, y), reason: '($x, $y)');
    }
    expect(rgba(gray, 100, 150), (83, 66, 53, 255));
    expect(rgba(gray, 100, 1100), (62, 50, 42, 255));
    expect(rgba(gray, 1150, 1100), (39, 35, 32, 255));
  });

  test('upgrading the selected Gray preset replaces only its cached mascot',
      () async {
    final folder = await _mockThemeStorage();

    final cached = File(
      '${folder.path}${Platform.pathSeparator}orexray_theme_gray_screen_old.png',
    );
    await cached.writeAsBytes([1, 2, 3]);
    const grayId = 'preset_noir';
    final old = SimpleThemeProfile(
      id: grayId,
      name: 'Old Gray',
      builtin: true,
      colors: const {},
      mascotPath: cached.path,
    );
    final copy = SimpleThemeProfile(
      id: 'user_gray',
      name: 'My Gray',
      colors: const {},
      mascotPath: cached.path,
    );
    SharedPreferences.setMockInitialValues({
      'orex_ray_simple_themes_v1':
          jsonEncode([old.toStoredJson(), copy.toStoredJson()]),
      'orex_ray_simple_selected_theme_v1': grayId,
    });
    final theme = await ThemeController.load();
    addTearDown(theme.dispose);
    await theme.ensureDefaultBuiltin();
    final currentPath = theme.selectedTheme!.mascotPath;
    expect(currentPath, isNot(cached.path));
    expect(theme.customThemes.single.mascotPath, cached.path);
    expect(await cached.readAsBytes(), [1, 2, 3]);
    expect(images.decodePng(await File(currentPath).readAsBytes()), isNotNull);
    final reloaded = await ThemeController.load();
    addTearDown(reloaded.dispose);
    await reloaded.ensureDefaultBuiltin();
    expect(reloaded.selectedTheme!.mascotPath, currentPath);
    expect(reloaded.selectedTheme!.presetRevision, isNotNull);
    expect(reloaded.colors['background'], const Color(0xFF202020));
    expect(reloaded.selectedTheme!.glassOpacity, 0.64);

    await File(currentPath).writeAsBytes([1, 2, 3]);
    await reloaded.ensureDefaultBuiltin();
    final repaired = reloaded.selectedTheme!.mascotPath;
    expect(repaired, isNot(currentPath));
    expect(images.decodePng(await File(repaired).readAsBytes()), isNotNull);
    await File(repaired).delete();
    await reloaded.ensureDefaultBuiltin();
    expect(reloaded.selectedTheme!.mascotPath, isNot(repaired));
  });

  test('old built-in colors migrate without modifying user copies', () async {
    await _mockThemeStorage();
    final oldPreset = SimpleThemeProfile(
      id: 'preset_cabbage',
      name: 'Soft Lime',
      builtin: true,
      light: true,
      colors: const {
        'background': Color(0xFFF0F9D1),
        'accent': Color(0xFF83B83D),
      },
    );
    final userCopy = SimpleThemeProfile(
      id: 'user_copy',
      name: 'My Lime',
      light: true,
      colors: const {'background': Color(0xFFF0F9D1)},
    );
    SharedPreferences.setMockInitialValues({
      'orex_ray_simple_themes_v1': jsonEncode([
        oldPreset.toStoredJson(),
        userCopy.toStoredJson(),
      ]),
      'orex_ray_simple_selected_theme_v1': 'preset_cabbage',
    });
    final controller = await ThemeController.load();
    addTearDown(controller.dispose);
    await controller.ensureDefaultBuiltin();
    expect(controller.selectedTheme!.light, isFalse);
    expect(controller.colors['background'], const Color(0xFF0E140A));
    expect(controller.colors['accent'], const Color(0xFFC9E279));
    expect(controller.customThemes.single.colors['background'],
        const Color(0xFFF0F9D1));
  });

  test('finishing a built-in refresh does not replace a later selection',
      () async {
    final writing = Completer<void>();
    final continueWrite = Completer<void>();
    await _mockThemeStorage(beforeReturn: () async {
      writing.complete();
      await continueWrite.future;
    });
    SharedPreferences.setMockInitialValues({});
    final theme = await ThemeController.load();
    addTearDown(theme.dispose);

    final refresh = theme.selectBuiltin(OrexBuiltinPreset.defaultId);
    await writing.future;
    final custom = await theme.createTheme('Keep this selection');
    continueWrite.complete();
    await refresh;

    expect(theme.selectedId, custom.id);
    final restored = await ThemeController.load();
    addTearDown(restored.dispose);
    expect(restored.selectedId, custom.id);
  });

  test('live draft is visible globally, cancel discards it, save persists',
      () async {
    SharedPreferences.setMockInitialValues({});
    final theme = await ThemeController.load();
    addTearDown(theme.dispose);
    final profile = await theme.createTheme('Test Theme');
    expect(theme.selectedTheme!.glassEnabled, isTrue);
    theme.startEditing(profile.id);
    theme.updateEditing(
      name: 'Unsaved',
      colors: const {'accent': Color(0xFF60CDFF)},
      glassEnabled: false,
      glow: -0.45,
    );
    expect(theme.colors['accent'], const Color(0xFF60CDFF));
    expect(theme.effectiveGlassEnabled, isFalse);
    expect(theme.activeTheme?.glassGlow, -0.45);
    expect(theme.editingThemeId, profile.id);
    expect(theme.selectedTheme!.colors, isEmpty);
    expect(theme.selectedTheme!.name, 'Test Theme');
    final otherInstance = await ThemeController.load();
    addTearDown(otherInstance.dispose);
    expect(otherInstance.selectedTheme!.colors, isEmpty);
    expect(otherInstance.selectedTheme!.glassEnabled, isTrue);

    theme.cancelEditing();
    expect(theme.editingThemeId, isNull);
    expect(theme.colors, isEmpty);
    expect(theme.effectiveGlassEnabled, isTrue);
    await theme.updateThemeDesign(
      profile.id,
      name: 'Saved',
      colors: const {'accent': Color(0xFF60CDFF)},
      light: false,
      glassEnabled: false,
      opacity: 0.55,
      blur: 18,
      glow: -0.45,
    );
    final saved = await ThemeController.load();
    addTearDown(saved.dispose);
    expect(saved.selectedTheme!.name, 'Saved');
    expect(saved.selectedTheme!.glassEnabled, isFalse);
    expect(saved.effectiveGlassEnabled, isFalse);
    expect(saved.colors['accent'], const Color(0xFF60CDFF));
    final exported = jsonDecode(await saved.exportThemeJson(profile.id)) as Map;
    expect((exported['glass'] as Map)['enabled'], isFalse);
  });

  test('custom accents reach Material controls but classic stays unchanged',
      () {
    const limeAccent = Color(0xFFAACD81);
    final themed = OrexTheme.withColors(Brightness.dark,
        const {'accent': limeAccent, 'border': Color(0xFF516C45)});
    expect(themed.colorScheme.primary, limeAccent);
    expect(themed.listTileTheme.iconColor, limeAccent);
    expect(themed.chipTheme.selectedColor, limeAccent.withValues(alpha: 0.20));
    expect(themed.colorScheme.outline, const Color(0xFF516C45));

    final classic = OrexTheme.withColors(Brightness.dark, const {});
    expect(classic.colorScheme.primary, OrexColors.copper);
    expect(classic.filledButtonTheme.style?.backgroundColor?.resolve({}),
        OrexTheme.dark.filledButtonTheme.style?.backgroundColor?.resolve({}));
  });
}

Future<Directory> _mockThemeStorage({
  Future<void> Function()? beforeReturn,
}) async {
  final folder = await Directory.systemTemp.createTemp('orex-gray-test');
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(pathChannel, (call) async {
    expect(call.method, 'getApplicationSupportDirectory');
    await beforeReturn?.call();
    return folder.path;
  });
  addTearDown(() async {
    messenger.setMockMethodCallHandler(pathChannel, null);
    await folder.delete(recursive: true);
  });
  return folder;
}
