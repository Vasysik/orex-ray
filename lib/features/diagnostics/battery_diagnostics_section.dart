import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_version.dart';
import '../../shared/l10n/orex_l10n.dart';
import '../../shared/widgets/orex_notice.dart';
import '../../shared/widgets/settings_section.dart';

class BatteryDiagnosticsSection extends StatefulWidget {
  const BatteryDiagnosticsSection({super.key, required this.appVersion});

  final OrexAppVersion appVersion;

  @override
  State<BatteryDiagnosticsSection> createState() =>
      _BatteryDiagnosticsSectionState();
}

class _BatteryDiagnosticsSectionState extends State<BatteryDiagnosticsSection> {
  static const _channel = MethodChannel('ru.orex.ray/tunnel');
  static const _durations = [1, 5, 15, 30, 60];

  int _durationIndex = 1;
  bool _busy = false;
  Timer? _timer;
  _BatterySnapshot? _start;
  _BatterySnapshot? _end;

  Future<void> _capture() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final values = await _channel.invokeMapMethod<String, Object?>(
        'batteryDiagnosticsSnapshot',
      );
      if (!mounted) return;
      final sample = _BatterySnapshot.parse(values);
      if (_start == null || _end != null) {
        setState(() {
          _start = sample;
          _end = null;
        });
        _timer = Timer(
          Duration(minutes: _durations[_durationIndex]),
          _capture,
        );
      } else {
        _timer?.cancel();
        _timer = null;
        setState(() => _end = sample);
      }
    } on Exception {
      if (!mounted) return;
      OrexNotice.show(
        context,
        SnackBar(content: Text('Battery snapshot unavailable'.tr)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _report(_BatterySnapshot start, _BatterySnapshot end) {
    String format(double? start, double? end, String unit) {
      if (start == null || end == null) return '—';
      return '${start.toStringAsFixed(1)} → ${end.toStringAsFixed(1)} $unit';
    }

    final charge = start.chargeMicroAh;
    final endCharge = end.chargeMicroAh;
    final unplugged = start.plugged == false && end.plugged == false;
    final power = switch ((start.plugged, end.plugged)) {
      (false, false) => 'Battery power at both snapshots'.tr,
      (null, _) || (_, null) => 'Power source unavailable'.tr,
      _ => 'External power at one or both snapshots'.tr,
    };
    final elapsed = (end.elapsedMs - start.elapsedMs) / 1000;
    final cpu = (end.processCpuMs - start.processCpuMs) / 1000;
    return [
      widget.appVersion.diagnosticLabel,
      'Elapsed: {} s'.trf([elapsed.toStringAsFixed(1)]),
      power,
      'Battery level: {}'.trf([format(start.level, end.level, '%')]),
      'Battery temperature: {}'.trf([
        format(start.temperature, end.temperature, '°C'),
      ]),
      'Device charge decrease: {}'.trf([
        unplugged && charge != null && endCharge != null
            ? '${charge - endCharge} µAh'
            : '—',
      ]),
      'App process CPU time: {} s'.trf([cpu.toStringAsFixed(2)]),
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final start = _start;
    final end = _end;
    final running = start != null && end == null;
    final report = start == null || end == null ? null : _report(start, end);
    final duration = 'Measurement limit: {} min'.trf([
      _durations[_durationIndex].toString(),
    ]);
    return SettingsSection(
      title: 'Battery measurement'.tr,
      subtitle: 'Keep the power source unchanged during the measurement.'.tr,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(duration),
              Slider(
                value: _durationIndex.toDouble(),
                max: (_durations.length - 1).toDouble(),
                divisions: _durations.length - 1,
                semanticFormatterCallback: (value) =>
                    'Measurement limit: {} min'.trf([
                  _durations[value.round()].toString(),
                ]),
                onChanged: running || _busy
                    ? null
                    : (value) => setState(() => _durationIndex = value.round()),
              ),
              if (running) Text('Measurement in progress'.tr),
              FilledButton(
                onPressed: _busy ? null : _capture,
                child: Text(
                  running ? 'Stop measurement'.tr : 'Start measurement'.tr,
                ),
              ),
              if (report != null) ...[
                const SizedBox(height: 12),
                SelectableText(report),
                TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: report));
                    if (!context.mounted) return;
                    OrexNotice.show(
                      context,
                      SnackBar(content: Text('Diagnostic report copied'.tr)),
                    );
                  },
                  child: Text('Copy report'.tr),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _BatterySnapshot {
  const _BatterySnapshot({
    required this.elapsedMs,
    required this.processCpuMs,
    this.level,
    this.chargeMicroAh,
    this.plugged,
    this.temperature,
  });

  factory _BatterySnapshot.parse(Map<String, Object?>? values) {
    final elapsed = values?['elapsedMs'];
    final cpu = values?['processCpuMs'];
    if (elapsed is! int || cpu is! int) {
      throw const FormatException('Missing diagnostic timestamps');
    }
    final temperatureDeciC = values?['temperatureDeciC'] as int?;
    return _BatterySnapshot(
      elapsedMs: elapsed,
      processCpuMs: cpu,
      level: (values?['levelPercent'] as num?)?.toDouble(),
      chargeMicroAh: values?['chargeMicroAh'] as int?,
      plugged: values?['plugged'] as bool?,
      temperature: temperatureDeciC == null ? null : temperatureDeciC / 10,
    );
  }

  final int elapsedMs;
  final int processCpuMs;
  final double? level;
  final int? chargeMicroAh;
  final bool? plugged;
  final double? temperature;
}
