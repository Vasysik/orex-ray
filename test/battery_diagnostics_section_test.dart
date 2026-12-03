import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orex_ray/core/app_version.dart';
import 'package:orex_ray/features/diagnostics/battery_diagnostics_section.dart';
import 'package:orex_ray/shared/l10n/orex_l10n.dart';

void main() {
  const channel = MethodChannel('ru.orex.ray/tunnel');

  for (final pluggedAtEnd in [false, true]) {
    testWidgets('measures battery with external power at end: $pluggedAtEnd',
        (tester) async {
      var captures = 0;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'batteryDiagnosticsSnapshot');
        final start = ++captures == 1;
        return {
          'elapsedMs': start ? 10000 : 13000,
          'processCpuMs': start ? 1000 : 1250,
          'levelPercent': start ? 58.0 : 57.0,
          'chargeMicroAh': start ? 3000000 : 2998000,
          'plugged': !start && pluggedAtEnd,
          'temperatureDeciC': 320,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: BatteryDiagnosticsSection(appVersion: OrexAppVersion.fallback),
        ),
      ));
      expect(captures, 0);
      await tester
          .tap(find.widgetWithText(FilledButton, 'Start measurement'.tr));
      await tester.pumpAndSettle();
      expect(captures, 1);
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
      await tester.pump(const Duration(seconds: 3));
      expect(captures, 1);

      if (pluggedAtEnd) {
        await tester.pump(const Duration(minutes: 5));
      } else {
        await tester
            .tap(find.widgetWithText(FilledButton, 'Stop measurement'.tr));
      }
      await tester.pumpAndSettle();
      expect(captures, 2);
      final report = tester.widget<SelectableText>(find.byType(SelectableText));
      expect(report.data, contains('Elapsed: {} s'.trf(['3.0'])));
      expect(report.data, contains('App process CPU time: {} s'.trf(['0.25'])));
      expect(
        report.data,
        contains('Device charge decrease: {}'.trf([
          pluggedAtEnd ? '—' : '2000 µAh',
        ])),
      );
    });
  }
}
