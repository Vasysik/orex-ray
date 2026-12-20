import 'package:flutter/material.dart';

import 'orex_theme.dart';
import '../../shared/l10n/orex_l10n.dart';

/// Only seven independent colors. No theme packs or configurable gradients.
class OrexPalette extends ThemeExtension<OrexPalette> {
  const OrexPalette({
    required this.accent,
    required this.secondary,
    required this.background,
    required this.surface,
    required this.text,
    required this.mutedText,
    required this.border,
    required this.success,
    required this.danger,
  });

  /// Labels are resolved per access so a language switch applies immediately.
  static Map<String, String> get roles => <String, String>{
    'accent': 'Accent'.tr,
    'secondary': 'Secondary color'.tr,
    'background': 'Background'.tr,
    'surface': 'Panels'.tr,
    'text': 'Primary text'.tr,
    'mutedText': 'Secondary text'.tr,
    'border': 'Borders'.tr,
    'success': 'Successful connection'.tr,
    'danger': 'Error / warning'.tr,
  };

  final Color accent;
  final Color secondary;
  final Color background;
  final Color surface;
  final Color text;
  final Color mutedText;
  final Color border;
  final Color success;
  final Color danger;

  static OrexPalette resolve(
    Brightness brightness,
    Map<String, Color> overrides,
  ) {
    final dark = brightness == Brightness.dark;
    Color get(String key, Color fallback) => overrides[key] ?? fallback;
    return OrexPalette(
      accent: get('accent', OrexColors.copper),
      secondary: get('secondary', OrexColors.ochre),
      background: get('background', dark ? OrexColors.darkBg : OrexColors.lightBg),
      surface: get('surface', dark ? OrexColors.darkSurface : OrexColors.lightSurface),
      text: get('text', dark ? OrexColors.darkText : OrexColors.lightText),
      mutedText: get('mutedText', dark ? OrexColors.darkTextSoft : OrexColors.lightTextSoft),
      border: get('border', (dark ? OrexColors.ochreLight : OrexColors.copperBright)
          .withValues(alpha: dark ? 0.18 : 0.28)),
      success: get('success', OrexColors.online),
      danger: get('danger', OrexColors.danger),
    );
  }

  Color role(String key) => switch (key) {
        'accent' => accent,
        'secondary' => secondary,
        'background' => background,
        'surface' => surface,
        'text' => text,
        'mutedText' => mutedText,
        'border' => border,
        'success' => success,
        'danger' => danger,
        _ => throw ArgumentError.value(key, 'key', 'Unknown color role'),
      };

  static Color readableText(Color preferred, Color background) {
    final luminance = background.computeLuminance();
    final fallback = luminance > 0.179 ? Colors.black : Colors.white;
    // Keep the status hue where possible, including on tinted surfaces.
    for (var step = 0; step < 10; step++) {
      final color = step == 0
          ? preferred
          : Color.lerp(preferred, fallback, step / 10)!;
      final text = Color.alphaBlend(color, background).computeLuminance();
      final ratio = (text + 0.05) / (luminance + 0.05);
      if (ratio >= 4.5 || ratio <= 1 / 4.5) return color;
    }
    return fallback;
  }

  static OrexPalette of(BuildContext context) =>
      Theme.of(context).extension<OrexPalette>() ??
      resolve(Theme.of(context).brightness, const {});

  @override
  OrexPalette copyWith({
    Color? accent,
    Color? secondary,
    Color? background,
    Color? surface,
    Color? text,
    Color? mutedText,
    Color? border,
    Color? success,
    Color? danger,
  }) => OrexPalette(
        accent: accent ?? this.accent,
        secondary: secondary ?? this.secondary,
        background: background ?? this.background,
        surface: surface ?? this.surface,
        text: text ?? this.text,
        mutedText: mutedText ?? this.mutedText,
        border: border ?? this.border,
        success: success ?? this.success,
        danger: danger ?? this.danger,
      );

  @override
  OrexPalette lerp(ThemeExtension<OrexPalette>? other, double t) {
    if (other is! OrexPalette) {
      return this;
    }
    return t < 0.5 ? this : other;
  }
}
