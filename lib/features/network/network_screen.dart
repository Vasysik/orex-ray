import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../core/geodata/geo_rule.dart';
import '../../core/geodata/geodata_controller.dart';
import '../../core/settings/connection_settings_controller.dart';
import '../../shared/theme/orex_palette.dart';
import '../../shared/widgets/address_privacy.dart';
import '../../shared/widgets/orex_edit_dialog.dart';
import '../../shared/widgets/orex_radio_group.dart';
import '../../shared/widgets/settings_section.dart';
import '../../shared/l10n/orex_l10n.dart';
import '../geodata/geo_rules_editor.dart';

class NetworkScreen extends StatelessWidget {
  const NetworkScreen({super.key, required this.settings, required this.geoData});

  final ConnectionSettingsController settings;
  final GeoDataController geoData;

  String get _rangeSummary {
    if (settings.rulesDamaged) {
      return 'Check your saved routing rules before connecting.'.tr;
    }
    final rule = settings.orderedRules
        .singleWhere((rule) => rule.field == GeoField.localNetworks);
    final label = listEquals(rule.entries, GeoRule.privateNetworks)
        ? 'Default ranges'.tr
        : rule.applyWithoutGeoData
            ? 'Custom ranges'.tr
            : 'Custom ranges with GeoData only'.tr;
    return '$label · ${rule.entries.length}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SettingsPageHeader(
            title: 'Network'.tr,
            subtitle: 'Xray DNS and routing'.tr,
            icon: Icons.public_rounded,
          ),
          const SizedBox(height: 22),
          SettingsSection(
            title: 'DNS',
            subtitle: 'Applying to the VPN requires reconnecting.'.tr,
            children: [
              OrexRadioGroup<DnsPreset>(
                groupValue: settings.dnsPreset,
                onChanged: (preset) {
                  if (preset != null) settings.setDnsPreset(preset);
                },
                child: Column(
                  children: [
                    for (final preset in DnsPreset.values)
                      RadioListTile<DnsPreset>(
                        value: preset,
                        secondary: Icon(
                          preset == DnsPreset.custom
                              ? Icons.edit_rounded
                              : Icons.dns_rounded,
                          color: OrexPalette.of(context).accent,
                        ),
                        title: Text(preset.title),
                        subtitle: Text(
                          preset == DnsPreset.custom &&
                                  settings.customDns.isNotEmpty
                              ? context.privateAddress(settings.customDns)
                              : context.privateLabel(preset.description),
                        ),
                      ),
                  ],
                ),
              ),
              if (settings.dnsPreset == DnsPreset.custom) ...[
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.edit_note_rounded,
                      color: OrexPalette.of(context).accent),
                  title: Text('DNS addresses'.tr),
                  subtitle: Text(
                    settings.customDns.isEmpty
                        ? 'Not set'.tr
                        : context.privateAddress(settings.customDns),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  mouseCursor: SystemMouseCursors.click,
                  onTap: () => _editCustomDns(context, settings),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          SettingsSection(
            title: 'Routing'.tr,
            children: [
              SwitchListTile(
                secondary: Icon(Icons.home_work_outlined,
                    color: OrexPalette.of(context).accent),
                title: Text('Local networks directly'.tr),
                subtitle:
                    Text('Do not send private IP ranges through Xray'.tr),
                value: settings.bypassPrivateNetworks,
                onChanged: settings.setBypassPrivateNetworks,
              ),
              if (settings.bypassPrivateNetworks) ...[
                const Divider(height: 1),
                Semantics(
                  container: true,
                  child: ListTile(
                    leading: Icon(Icons.lan_outlined,
                        color: OrexPalette.of(context).accent),
                    title: Text('IP ranges'.tr),
                    subtitle: Text(_rangeSummary),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: settings.rulesDamaged
                        ? null
                        : () => editLocalNetworks(context, settings, geoData),
                  ),
                ),
              ],
              const Divider(height: 1),
              SwitchListTile(
                secondary: Icon(Icons.manage_search_rounded,
                    color: OrexPalette.of(context).accent),
                title: Text('Protocol sniffing'.tr),
                subtitle: Text(
                    'Detect HTTP, TLS and QUIC for correct routing'.tr),
                value: settings.sniffingEnabled,
                onChanged: settings.setSniffingEnabled,
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsSection(
            title: 'Latency check'.tr,
            subtitle: 'Public address for latency measurement'.tr,
            children: [
              OrexRadioGroup<LatencyProbePreset>(
                groupValue: settings.latencyProbePreset,
                onChanged: (preset) {
                  if (preset != null) {
                    _selectLatencyProbePreset(context, settings, preset);
                  }
                },
                child: Column(
                  children: [
                    for (final preset in LatencyProbePreset.values)
                      RadioListTile<LatencyProbePreset>(
                        value: preset,
                        secondary: Icon(Icons.speed_rounded,
                          color: OrexPalette.of(context).accent,
                        ),
                        title: Text(preset.title),
                        subtitle: Text(
                          preset == LatencyProbePreset.custom &&
                                  settings.customLatencyProbeUrl.isNotEmpty
                              ? context.privateAddress(settings.customLatencyProbeUrl)
                              : context.privateLabel(preset.description),
                        ),
                      ),
                  ],
                ),
              ),
              if (settings.latencyProbePreset == LatencyProbePreset.custom)
                const Divider(height: 1),
              if (settings.latencyProbePreset == LatencyProbePreset.custom)
                ListTile(
                  leading: Icon(Icons.link_rounded,
                    color: OrexPalette.of(context).accent,
                  ),
                  title: Text('Change URL'.tr),
                  subtitle: Text(context.privateAddress(settings.customLatencyProbeUrl)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  mouseCursor: SystemMouseCursors.click,
                  onTap: () => _editCustomLatencyProbeUrl(context, settings),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _selectLatencyProbePreset(
  BuildContext context,
  ConnectionSettingsController settings,
  LatencyProbePreset preset,
) async {
  if (preset == LatencyProbePreset.custom &&
      settings.customLatencyProbeUrl.isEmpty) {
    await _editCustomLatencyProbeUrl(context, settings);
    return;
  }
  await settings.setLatencyProbePreset(preset);
}

Future<void> _editCustomLatencyProbeUrl(
  BuildContext context,
  ConnectionSettingsController settings,
) {
  return showOrexEditDialog(
    context,
    title: 'Latency check URL'.tr,
    initialValue: settings.customLatencyProbeUrl,
    keyboardType: TextInputType.url,
    textInputAction: TextInputAction.done,
    labelText: 'https://example.com/health',
    helperText: 'Public HTTP(S) address only'.tr,
    validator: ConnectionSettingsController.validateLatencyProbeUrl,
    onSave: settings.setCustomLatencyProbeUrl,
  );
}

Future<void> _editCustomDns(
  BuildContext context,
  ConnectionSettingsController settings,
) {
  return showOrexEditDialog(
    context,
    title: 'Custom DNS'.tr,
    initialValue: settings.customDns,
    maxLines: 3,
    hintText: '9.9.9.9, 149.112.112.112',
    helperText: 'Separate addresses with spaces or commas'.tr,
    onSave: (value) async {
      await settings.setCustomDns(value);
      await settings.setDnsPreset(DnsPreset.custom);
    },
  );
}
