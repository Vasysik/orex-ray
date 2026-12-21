import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orex_ray/shared/theme/orex_palette.dart';
import 'package:orex_ray/shared/theme/orex_theme.dart';

void main() {
  test('checkbox outlines and checks remain visible on custom surfaces', () {
    double contrast(Color ink, Color surface) {
      final fg = Color.alphaBlend(ink, surface).computeLuminance();
      final ratio = (fg + .05) / (surface.computeLuminance() + .05);
      return ratio < 1 ? 1 / ratio : ratio;
    }

    for (final brightness in Brightness.values) {
      final theme = OrexTheme.withColors(brightness, {
        'accent': brightness == Brightness.dark
            ? const Color(0xffcc824a)
            : const Color(0xff084469),
        'border': Colors.transparent,
        'mutedText': const Color(0xff999999),
      });
      final palette = theme.extension<OrexPalette>()!;
      final box = theme.checkboxTheme;
      final side = box.side! as WidgetStateBorderSide;
      final outline = side.resolve({})!;
      expect(contrast(outline.color, palette.surface), greaterThanOrEqualTo(3));
      const selected = {WidgetState.selected};
      final fill = box.fillColor!.resolve(selected)!;
      expect(fill, palette.accent);
      expect(contrast(box.checkColor!.resolve(selected)!, fill),
          greaterThanOrEqualTo(3));
    }
  });

  test('uses the shared Orex Messenger palette for primary tokens', () {
    expect(OrexColors.walnut, const Color(0xFF8B5A2B));
    expect(OrexColors.walnutDeep, const Color(0xFF5E3A1A));
    expect(OrexColors.copper, const Color(0xFFD47939));
    expect(OrexColors.copperBright, const Color(0xFFEE8D3F));
    expect(OrexColors.copperDeep, const Color(0xFF854132));
    expect(OrexColors.cream, const Color(0xFFFCFAFA));
    expect(OrexColors.online, const Color(0xFF8FB36A));
    expect(OrexColors.danger, const Color(0xFFB36A6A));
    expect(OrexColors.dangerStrong, OrexColors.danger);
    expect(OrexColors.copperGradient.colors, [
      OrexColors.copperBright,
      OrexColors.copperDeep,
    ]);
  });
}
