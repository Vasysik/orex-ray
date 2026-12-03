import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_version.dart';
import '../../core/diagnostics/tunnel_diagnostics.dart';
import '../../core/settings/connection_settings_controller.dart';
import '../../core/tunnel/tunnel_models.dart';
import '../../shared/theme/glass.dart';
import '../../shared/theme/orex_theme.dart';
import '../../shared/theme/orex_palette.dart';
import '../../shared/widgets/orex_adaptive_header.dart';
import '../../shared/widgets/orex_confirm_dialog.dart';
import '../../shared/widgets/orex_notice.dart';
import '../../shared/widgets/orex_dropdown.dart';
import '../../shared/widgets/settings_section.dart';
import '../home/tunnel_controller.dart';
import '../../shared/l10n/orex_l10n.dart';

class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({
    super.key,
    required this.tunnel,
    required this.settings,
    required this.appVersion,
  });

  final TunnelController tunnel;
  final ConnectionSettingsController settings;
  final OrexAppVersion appVersion;

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  TunnelDiagnostics? _diagnostics;
  Object? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    // A diagnostics refresh is an explicit user request, so it is also a
    // valid event-driven opportunity to refresh the active exit location.
    unawaited(widget.tunnel.refreshEgressIdentity());
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final value = await widget.tunnel.collectDiagnostics();
      if (!mounted) return;
      setState(() => _diagnostics = value);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _report(TunnelDiagnostics value) {
    final ports =
        value.ports.entries.map((e) => '${e.key} ${e.value}').join(' · ');
    final lines = <String>[
      'OrexRay diagnostics',
      'OrexRay: ${widget.appVersion.version}+${widget.appVersion.buildNumber}',
      'Platform: ${value.platform}',
      'Xray: ${value.xrayVersion}',
      'Mode: ${value.mode.storageValue}',
      'Target: ${value.targetName}',
      'State: ${value.xrayState}',
      'PID: ${value.pid ?? '—'}',
      'Ports: ${ports.isEmpty ? '—' : ports}',
      'System proxy: ${value.systemProxyStatus}',
      'Outbound interface: ${value.outboundInterface ?? '—'}',
      'TUN route: ${value.routeSummary}',
      'Watchdog: ${value.restartSummary}',
      'Last exit code: ${value.lastExitCode ?? '—'}',
      'Last error: ${value.lastError ?? '—'}',
      '',
      'Last ${value.logs.length} log lines:',
      ...value.logs,
    ];
    return DiagnosticSanitizer.sanitize(lines.join('\n'));
  }

  Future<void> _copy() async {
    final value = _diagnostics;
    if (value == null) return;
    await Clipboard.setData(ClipboardData(text: _report(value)));
    if (!mounted) return;
    OrexNotice.show(
      context,
      SnackBar(content: Text('Diagnostic report copied'.tr)),
    );
  }

  Future<void> _setLogLevel(String value) async {
    if (value == 'info' || value == 'debug') {
      final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => OrexConfirmDialog(
              icon: Icons.visibility_outlined,
              title: 'Verbose network logs'.tr,
              content: Text(
                'At "Information" and "Debug" levels Xray may log destination addresses and other network diagnostics. Use these modes only temporarily while troubleshooting.'.tr,
              ),
              confirmLabel: 'Enable'.tr,
            ),
          ) ??
          false;
      if (!confirmed) return;
    }
    await widget.settings.setLogLevel(value);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final value = _diagnostics;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _DiagnosticsHeader(
          loading: _loading,
          canCopy: value != null,
          onRefresh: _refresh,
          onCopy: _copy,
        ),
        const SizedBox(height: 20),
        if (!kReleaseMode) ...[
          _StatisticsControls(settings: widget.settings),
          const SizedBox(height: 16),
        ],
        SettingsSection(
          title: 'Log'.tr,
          subtitle: 'Xray level and OrexRay service events.'.tr,
          children: [
            ListTile(
              leading:
                  Icon(Icons.terminal_rounded, color: OrexPalette.of(context).accent),
              title: Text('Log level'.tr),
              subtitle: Text(_logLevelTitle(widget.settings.logLevel)),
              trailing: OrexDropdown<String>(
                value: widget.settings.logLevel,
                items: [
                  DropdownMenuItem(value: 'error', child: Text('Errors'.tr)),
                  DropdownMenuItem(
                    value: 'warning',
                    child: Text('Warnings'.tr),
                  ),
                  DropdownMenuItem(value: 'info', child: Text('Information'.tr)),
                  DropdownMenuItem(value: 'debug', child: Text('Debug'.tr)),
                ],
                onChanged: (next) {
                  if (next != null) _setLogLevel(next);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_error != null)
          GlassPanel(
            borderRadius: 20,
            tint: OrexColors.danger,
            opacity: 0.14,
            padding: const EdgeInsets.all(16),
            child: Text('Failed to collect diagnostics: {}'.trf([_error])),
          )
        else if (value == null)
          const Center(child: CircularProgressIndicator())
        else ...[
          SettingsSection(
            title: 'Status'.tr,
            subtitle: 'Current runtime picture without connection secrets.'.tr,
            children: [
              _DiagnosticRow(
                label: 'OrexRay',
                value: widget.appVersion.settingsSubtitle,
              ),
              _DiagnosticRow(label: 'Xray', value: value.xrayVersion),
              _DiagnosticRow(label: 'Mode'.tr, value: value.mode.title),
              _DiagnosticRow(label: 'Profile'.tr, value: value.targetName),
              _DiagnosticRow(label: 'Xray status'.tr, value: value.xrayState),
              _DiagnosticRow(label: 'PID', value: value.pid?.toString() ?? '—'),
              _DiagnosticRow(
                label: 'Ports'.tr,
                value: value.ports.entries
                    .map((e) => '${e.key} ${e.value}')
                    .join(' · '),
              ),
              _DiagnosticRow(
                label: 'System proxy'.tr,
                value: value.systemProxyStatus,
              ),
              _DiagnosticRow(
                label: 'Physical interface'.tr,
                value: value.outboundInterface ?? '—',
              ),
              _DiagnosticRow(label: 'TUN route'.tr, value: value.routeSummary),
              _DiagnosticRow(label: 'Watchdog', value: value.restartSummary),
              _DiagnosticRow(
                label: 'Last exit code'.tr,
                value: value.lastExitCode?.toString() ?? '—',
              ),
              _DiagnosticRow(
                label: 'Last error'.tr,
                value: value.lastError ?? '—',
              ),
              if (Platform.isWindows && value.mode == ConnectionMode.vpnTun)
                ListTile(
                  leading: Icon(Icons.info_outline_rounded),
                  title: Text('Windows network icon'.tr),
                  subtitle: Text(
                    'NCSI may show "No internet access" specifically for the virtual TUN adapter. The "TUN route" check above shows the actual best Windows route.'.tr,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          GlassPanel(
            borderRadius: 22,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Last {} log lines'.trf([value.logs.length]),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                SelectableText(
                  value.logs.isEmpty
                      ? 'The log is empty so far.'.tr
                      : value.logs.join('\n'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        height: 1.35,
                      ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _StatisticsControls extends StatelessWidget {
  const _StatisticsControls({required this.settings});

  final ConnectionSettingsController settings;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => SettingsSection(
        title: 'Statistics'.tr,
        subtitle: 'Infrequent updates wake the CPU less.'.tr,
        children: [
          _IntervalSlider(
            title: 'Interface interval'.tr,
            options: ConnectionSettingsController.statsIntervalOptions,
            seconds: settings.statsIntervalSeconds,
            onChanged: settings.setStatsIntervalSeconds,
          ),
          if (Platform.isAndroid) ...[
            const Divider(height: 1),
            _IntervalSlider(
              title: 'Notification interval'.tr,
              options: ConnectionSettingsController.notificationStatsIntervalOptions,
              seconds: settings.notificationStatsIntervalSeconds,
              onChanged: settings.setNotificationStatsIntervalSeconds,
            ),
          ],
          const Divider(height: 1),
          _IntervalSlider(
            title: 'Ping interval'.tr,
            options: ConnectionSettingsController.pingIntervalOptions,
            seconds: settings.pingIntervalSeconds,
            onChanged: settings.setPingIntervalSeconds,
          ),
          if (Platform.isAndroid) ...[
            const Divider(height: 1),
            SwitchListTile(
              secondary: const Icon(Icons.notifications_active_outlined),
              title: Text('Speed in notification'.tr),
              value: settings.showNotificationSpeed,
              onChanged: settings.setShowNotificationSpeed,
            ),
            const Divider(height: 1),
            SwitchListTile(
              secondary: const Icon(Icons.network_ping_rounded),
              title: Text('Ping in notification'.tr),
              value: settings.showNotificationPing,
              onChanged: settings.setShowNotificationPing,
            ),
          ],
        ],
      ),
    );
  }
}

class _IntervalSlider extends StatefulWidget {
  const _IntervalSlider({
    required this.title,
    required this.options,
    required this.seconds,
    required this.onChanged,
  });

  final String title;
  final List<int> options;
  final int seconds;
  final ValueChanged<int> onChanged;

  @override
  State<_IntervalSlider> createState() => _IntervalSliderState();
}

class _IntervalSliderState extends State<_IntervalSlider> {
  int? _previewIndex;

  String _label(int index) {
    final seconds = widget.options[index];
    return seconds >= 60 ? '${seconds ~/ 60} min'.tr : '$seconds s'.tr;
  }

  @override
  Widget build(BuildContext context) {
    final index = _previewIndex ?? widget.options.indexOf(widget.seconds);
    final label = _label(index);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${widget.title} · $label'),
          Semantics(
            label: widget.title,
            child: Slider(
              value: index.toDouble(),
              max: (widget.options.length - 1).toDouble(),
              divisions: widget.options.length - 1,
              label: label,
              semanticFormatterCallback: (value) => _label(value.round()),
              onChanged: (value) =>
                  setState(() => _previewIndex = value.round()),
              onChangeEnd: (value) {
                widget.onChanged(widget.options[value.round()]);
                setState(() => _previewIndex = null);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DiagnosticsHeader extends StatelessWidget {
  const _DiagnosticsHeader({
    required this.loading,
    required this.canCopy,
    required this.onRefresh,
    required this.onCopy,
  });

  final bool loading;
  final bool canCopy;
  final VoidCallback onRefresh;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return OrexAdaptiveHeader(
      title: 'Diagnostics'.tr,
      subtitle: 'Xray status, watchdog, routes and safe log'.tr,
      icon: Icons.monitor_heart_outlined,
      actions: [
        OrexHeaderAction(
          tooltip: 'Refresh diagnostics'.tr,
          label: 'Update'.tr,
          icon: Icons.refresh_rounded,
          busy: loading,
          onPressed: loading ? null : onRefresh,
        ),
        OrexHeaderAction(
          tooltip: 'Copy report'.tr,
          label: 'Copy report'.tr,
          icon: Icons.copy_rounded,
          onPressed: canCopy ? onCopy : null,
        ),
      ],
    );
  }
}

class _DiagnosticRow extends StatelessWidget {
  const _DiagnosticRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      title: Text(label),
      subtitle: SelectableText(value.isEmpty ? '—' : value),
    );
  }
}

String _logLevelTitle(String value) => switch (value) {
      'warning' => 'Warnings'.tr,
      'info' => 'Information'.tr,
      'debug' => 'Debug'.tr,
      _ => 'Errors only'.tr,
    };
