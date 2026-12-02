import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orex_ray/features/apps/apps_screen.dart';
import 'package:orex_ray/shared/l10n/orex_l10n.dart';
import 'package:orex_ray/shared/theme/orex_palette.dart';
import 'package:orex_ray/shared/theme/orex_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Russian app filters fit one row and remain touchable',
      (tester) async {
    SharedPreferences.setMockInitialValues({'orex_ray_language': 'ru'});
    await OrexL10n.load();
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final toggles = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: AppListFilters(
            search: const TextField(),
            showSystemApps: true,
            selectedOnly: false,
            onShowSystemApps: toggles.add,
            onSelectedOnly: toggles.add,
          ),
        ),
      ),
    ));
    final system = find.widgetWithText(FilterChip, 'Системные компоненты');
    final selected = find.widgetWithText(FilterChip, 'Только выбранные');
    expect(tester.getTopLeft(system).dy, tester.getTopLeft(selected).dy);
    expect(tester.getTopLeft(system).dy,
        greaterThan(tester.getBottomLeft(find.byType(TextField)).dy));
    expect(tester.getTopLeft(system).dx, 32);
    expect(tester.getTopRight(selected).dx, 328);
    expect(tester.getSize(system).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(selected).height, greaterThanOrEqualTo(48));
    await tester.tap(system);
    await tester.tap(selected);
    expect(toggles, [false, true]);
  });

  testWidgets('wide app filters stay compact', (tester) async {
    SharedPreferences.setMockInitialValues({'orex_ray_language': 'ru'});
    await OrexL10n.load();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 720,
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: AppListFilters(
              search: const TextField(),
              showSystemApps: true,
              selectedOnly: false,
              onShowSystemApps: (_) {},
              onSelectedOnly: (_) {},
            ),
          ),
        ),
      ),
    ));
    final search = find.byType(TextField);
    final system = find.widgetWithText(FilterChip, 'Системные компоненты');
    final selected = find.widgetWithText(FilterChip, 'Только выбранные');
    expect(tester.getCenter(search).dy, closeTo(tester.getCenter(system).dy, 4));
    expect(tester.getTopLeft(system).dx,
        greaterThan(tester.getTopRight(search).dx));
    expect(tester.getTopRight(selected).dx - tester.getTopLeft(system).dx,
        lessThanOrEqualTo(720 * 0.55));
  });

  testWidgets('app filter labels contrast with dark, light and custom palettes',
      (tester) async {
    for (final (brightness, colors) in [
      (Brightness.dark, <String, Color>{}),
      (Brightness.light, <String, Color>{}),
      (
        Brightness.dark,
        {
          'accent': const Color(0xFFE6A926),
          'surface': const Color(0xFF595544),
          'text': const Color(0xFF696653),
        },
      ),
    ]) {
      final palette = OrexPalette.resolve(brightness, colors);
      await tester.pumpWidget(MaterialApp(
        theme: OrexTheme.withColors(brightness, colors).copyWith(
          extensions: [palette],
        ),
        home: Scaffold(
          body: AppListFilters(
            showSystemApps: true,
            selectedOnly: false,
            onShowSystemApps: (_) {},
            onSelectedOnly: (_) {},
          ),
        ),
      ));
      final chips = tester.widgetList<FilterChip>(find.byType(FilterChip));
      for (final chip in chips) {
        final states = chip.selected ? {WidgetState.selected} : <WidgetState>{};
        final background = chip.color!.resolve(states)!;
        final foreground =
            Color.alphaBlend(chip.labelStyle!.color!, background);
        final l1 = foreground.computeLuminance();
        final l2 = background.computeLuminance();
        final contrast =
            (l1 > l2 ? (l1 + .05) / (l2 + .05) : (l2 + .05) / (l1 + .05));
        expect(contrast, greaterThanOrEqualTo(4.5));
      }
    }
  });
}
