import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/egress/egress_identity.dart';
import '../../core/profiles/profiles_controller.dart';
import '../../core/profiles/proxy_subscription.dart';
import '../../core/profiles/vless_link_parser.dart';
import '../../core/profiles/xray_json_codec.dart';
import '../../core/profiles/xray_json_file.dart';
import '../../core/profiles/xray_json_source.dart';
import '../../core/tunnel/tunnel_models.dart';
import '../../platform/external_url_launcher.dart';
import '../../shared/theme/glass.dart';
import '../../shared/theme/orex_palette.dart';
import '../../shared/widgets/address_privacy.dart';
import '../../shared/widgets/egress_avatar.dart';
import '../../shared/widgets/orex_adaptive_header.dart';
import '../../shared/widgets/orex_choice_sheet.dart';
import '../../shared/widgets/orex_confirm_dialog.dart';
import '../../shared/widgets/orex_notice.dart';
import '../../shared/widgets/responsive_motion.dart';
import '../../shared/widgets/squirrel_mascot.dart';
import '../home/tunnel_controller.dart';
import 'qr_import.dart';
import '../../shared/l10n/orex_l10n.dart';

enum _ProfileCreateAction {
  importLink,
  qrCode,
  subscription,
  importXrayJson,
  newProfile,
  balancer,
}

enum _XrayJsonExportAction { copyLink, copy, saveFile }

class _ProfileSection {
  const _ProfileSection({
    required this.key,
    required this.title,
    required this.profiles,
    this.subscription,
    this.manualGroupName,
  });

  final String key;
  final String title;
  final List<TunnelProfile> profiles;
  final ProxySubscription? subscription;
  final String? manualGroupName;
}

class ProfilesScreen extends StatelessWidget {
  const ProfilesScreen({
    super.key,
    required this.profiles,
    required this.tunnel,
  });

  final ProfilesController profiles;
  final TunnelController tunnel;

  @override
  Widget build(BuildContext context) => _ProfilesBody(owner: this);

  Future<void> _showProfileMenu(BuildContext context) async {
    final action = await showOrexChoiceSheet<_ProfileCreateAction>(
      context,
      options: [
        OrexChoiceSheetOption<_ProfileCreateAction>(
          value: _ProfileCreateAction.importLink,
          icon: Icons.add_link_rounded,
          title: 'Import link'.tr,
          subtitle: 'VLESS, VMess, Trojan, Shadowsocks, SOCKS or HTTP'.tr,
        ),
        OrexChoiceSheetOption<_ProfileCreateAction>(
          value: _ProfileCreateAction.qrCode,
          icon: Icons.qr_code_scanner_rounded,
          title: 'Import via QR'.tr,
          subtitle: 'Camera on Android or a QR image on Windows'.tr,
        ),
        OrexChoiceSheetOption<_ProfileCreateAction>(
          value: _ProfileCreateAction.subscription,
          icon: Icons.sync_rounded,
          title: 'Import subscription'.tr,
          subtitle: 'HTTP/HTTPS URL with a server list'.tr,
        ),
        OrexChoiceSheetOption<_ProfileCreateAction>(
          value: _ProfileCreateAction.importXrayJson,
          icon: Icons.data_object_rounded,
          title: 'Import Xray JSON'.tr,
          subtitle: 'File, raw JSON, [] array or HTTP/HTTPS URL'.tr,
        ),
        OrexChoiceSheetOption<_ProfileCreateAction>(
          value: _ProfileCreateAction.newProfile,
          icon: Icons.add_circle_outline_rounded,
          title: 'New profile'.tr,
          subtitle:
              'Configure VLESS, VMess, Trojan, Shadowsocks, SOCKS or HTTP'.tr,
        ),
        OrexChoiceSheetOption<_ProfileCreateAction>(
          value: _ProfileCreateAction.balancer,
          icon: Icons.hub_rounded,
          title: 'Balancer'.tr,
          subtitle: 'Combine several Xray routes'.tr,
        ),
      ],
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _ProfileCreateAction.importLink:
        await _showImportDialog(context);
        break;
      case _ProfileCreateAction.qrCode:
        await _showImportDialog(context, openQrOnStart: true);
        break;
      case _ProfileCreateAction.subscription:
        await _showSubscriptionDialog(context);
        break;
      case _ProfileCreateAction.importXrayJson:
        await _showXrayJsonImportDialog(context);
        break;
      case _ProfileCreateAction.newProfile:
        await _showCreateProfileDialog(context);
        break;
      case _ProfileCreateAction.balancer:
        await _showBalancerDialog(context);
        break;
    }
  }

  Future<void> _showImportDialog(BuildContext context, {
    bool openQrOnStart = false,
  }) async {
    final profile = await showDialog<TunnelProfile>(
      context: context,
      builder: (context) => _ImportLinkDialog(
        profiles: profiles,
        openQrOnStart: openQrOnStart,
      ),
    );
    if (profile == null || !context.mounted) return;
    OrexNotice.show(
      context,
      SnackBar(content: Text('Profile "{}" imported'.trf([context.privateLabel(profile.name)]))),
    );
  }

  Future<void> _showSubscriptionDialog(BuildContext context) async {
    final result = await showDialog<SubscriptionSyncResult>(
      context: context,
      builder: (context) => _ImportSubscriptionDialog(profiles: profiles),
    );
    if (result == null || !context.mounted) return;
    final parts = <String>[
      if (result.addedCount > 0) '{} added'.trf([result.addedCount]),
      if (result.updatedCount > 0) '{} updated'.trf([result.updatedCount]),
      if (result.removedCount > 0) '{} removed'.trf([result.removedCount]),
      if (result.skippedUnsupported > 0)
        '{} skipped'.trf([result.skippedUnsupported]),
    ];
    OrexNotice.show(
      context,
      SnackBar(
        content: Text(
          parts.isEmpty
              ? 'Subscription "{}" updated'.trf([context.privateLabel(result.subscription.name)])
              : 'Subscription "{}": {}'.trf(
                  [context.privateLabel(result.subscription.name), parts.join(', ')],
                ),
        ),
      ),
    );
  }

  Future<void> _refreshSubscription(
    BuildContext context,
    ProxySubscription subscription,
  ) async {
    try {
      final result = await profiles.refreshSubscription(subscription.id);
      if (!context.mounted) return;
      OrexNotice.show(
        context,
        SnackBar(
          content: Text(
            '"{}" updated: {} servers'.trf([context.privateLabel(result.subscription.name), result.subscription.profileIds.length]),
          ),
        ),
      );
    } on FormatException catch (error) {
      if (!context.mounted) return;
      OrexNotice.show(
        context,
        SnackBar(content: Text(context.privateLabel(error.message.toString()))),
      );
    } catch (error) {
      if (!context.mounted) return;
      OrexNotice.show(
        context,
        SnackBar(content: Text('Failed to update the subscription: {}'.trf([context.privateLabel(error.toString())]))),
      );
    }
  }

  Future<void> _deleteSubscription(
    BuildContext context,
    ProxySubscription subscription,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => OrexConfirmDialog(
        title: 'Delete subscription?'.tr,
        content: Text(
          '"{}" and {} servers of this subscription will be deleted.'.trf([context.privateLabel(subscription.name), subscription.profileIds.length]),
        ),
        confirmLabel: 'Delete'.tr,
        icon: Icons.delete_outline_rounded,
      ),
    );
    if (confirmed == true) await profiles.deleteSubscription(subscription.id);
  }

  Future<void> _showXrayJsonImportDialog(BuildContext context) async {
    final result = await showDialog<XrayJsonImportResult>(
      context: context,
      builder: (context) => _ImportXrayJsonDialog(profiles: profiles),
    );
    if (result == null || !context.mounted) return;
    final parts = <String>[
      if (result.addedCount > 0) '{} added'.trf([result.addedCount]),
      if (result.updatedCount > 0) '{} updated'.trf([result.updatedCount]),
      if (result.skippedUnsupported > 0)
        '{} unsupported skipped'.trf([result.skippedUnsupported]),
    ];
    OrexNotice.show(
      context,
      SnackBar(
        content: Text(
          parts.isEmpty ? 'JSON imported'.tr : 'JSON Xray: ${parts.join(', ')}',
        ),
      ),
    );
  }

  Future<void> _showXrayJsonExportMenu(
    BuildContext context, {
    String? profileId,
    Iterable<String>? profileIds,
    String? suggestedBaseName,
  }) async {
    final selectedIds = profileIds?.toSet();
    if (profileId == null &&
        (selectedIds == null || selectedIds.isEmpty) &&
        profiles.profiles.isEmpty) {
      OrexNotice.show(
        context,
        SnackBar(content: Text('No profiles to export'.tr)),
      );
      return;
    }

    final singleId = profileId ??
        (selectedIds != null && selectedIds.length == 1
            ? selectedIds.single
            : null);
    final exportingMultiple = singleId == null;
    final exportCount = selectedIds?.length ?? profiles.profiles.length;
    final action = await showOrexChoiceSheet<_XrayJsonExportAction>(
      context,
      title: exportingMultiple ? 'Export {} profiles'.trf([exportCount]) : 'Export profile'.tr,
      options: [
        if (singleId != null)
          OrexChoiceSheetOption<_XrayJsonExportAction>(
            value: _XrayJsonExportAction.copyLink,
            icon: Icons.link_rounded,
            title: 'Copy link'.tr,
            subtitle: 'Share a single server via a proxy link'.tr,
          ),
        OrexChoiceSheetOption<_XrayJsonExportAction>(
          value: _XrayJsonExportAction.copy,
          icon: Icons.content_copy_rounded,
          title: selectedIds != null
              ? 'Copy JSON array'.tr
              : exportingMultiple
                  ? 'Copy JSON array'.tr
                  : 'Copy JSON'.tr,
          subtitle: selectedIds != null || exportingMultiple
              ? 'Selected profiles as an array of full Xray configs'.tr
              : 'Full Xray config of the profile to clipboard'.tr,
        ),
        OrexChoiceSheetOption<_XrayJsonExportAction>(
          value: _XrayJsonExportAction.saveFile,
          icon: Icons.save_alt_rounded,
          title: 'Save .json'.tr,
          subtitle: 'Choose a file via the system dialog'.tr,
        ),
      ],
    );
    if (action == null || !context.mounted) return;

    try {
      final payload = action == _XrayJsonExportAction.copyLink
          ? ''
          : selectedIds == null
              ? profiles.exportXrayJson(profileId: profileId)
              : profiles.exportSelectedXrayJson(selectedIds);
      switch (action) {
        case _XrayJsonExportAction.copyLink:
          final link = profiles.exportProfileLink(singleId!);
          await Clipboard.setData(ClipboardData(text: link));
          if (!context.mounted) return;
          OrexNotice.show(
            context,
            SnackBar(content: Text('Profile link copied'.tr)),
          );
          break;
        case _XrayJsonExportAction.copy:
          await Clipboard.setData(ClipboardData(text: payload));
          if (!context.mounted) return;
          OrexNotice.show(
            context,
            SnackBar(
              content: Text(
                exportingMultiple
                    ? 'Xray JSON array copied'.tr
                    : 'Xray JSON copied'.tr,
              ),
            ),
          );
          break;
        case _XrayJsonExportAction.saveFile:
          final baseName = _safeFileName(
            suggestedBaseName ?? 'orexray-selected-$exportCount',
          );
          final saved = await const XrayJsonFileExporter().save(
            content: payload,
            suggestedName: '$baseName.json',
          );
          if (!context.mounted || !saved) return;
          OrexNotice.show(
            context,
            SnackBar(content: Text('Xray JSON exported'.tr)),
          );
          break;
      }
    } catch (error) {
      if (!context.mounted) return;
      OrexNotice.show(
        context,
        SnackBar(content: Text('Failed to export the profile: {}'.trf([context.privateLabel(error.toString())]))),
      );
    }
  }

  String _safeFileName(String value) {
    final sanitized = value
        .trim()
        .replaceAll(RegExp(r'[\/:*?"<>|]+'), '-')
        .replaceAll(RegExp(r'\s+'), ' ');
    return sanitized.isEmpty ? 'orexray-xray' : sanitized;
  }

  Future<void> _showCreateProfileDialog(BuildContext context) async {
    final seed = TunnelProfile(
      id: 'profile-${DateTime.now().microsecondsSinceEpoch}',
      name: '',
      address: '',
      port: 443,
      userId: '',
    );
    final created = await showDialog<TunnelProfile>(
      context: context,
      builder: (context) => _EditProfileDialog(
        profile: seed,
        title: 'New profile'.tr,
        allowProtocolSelection: true,
      ),
    );
    if (created == null) return;
    await profiles.createProfile(created);
  }

  Future<void> _showEditProfileDialog(
    BuildContext context,
    TunnelProfile profile,
  ) async {
    final updated = await showDialog<TunnelProfile>(
      context: context,
      builder: (context) => _EditProfileDialog(profile: profile),
    );
    if (updated == null) return;
    await profiles.updateProfile(updated);
  }

  Future<void> _showBalancerDialog(
    BuildContext context, {
    BalancerProfile? existing,
  }) async {
    if (existing == null && profiles.profiles.isEmpty) {
      OrexNotice.show(
        context,
        SnackBar(
          content: Text('A balancer needs at least one profile'.tr),
        ),
      );
      return;
    }
    final value = await showDialog<_BalancerDraft>(
      context: context,
      builder: (context) => _BalancerDialog(
        profiles: profiles.profiles,
        groups: profiles.profileGroups,
        probeUrl: tunnel.latencyProbeUrl,
        existing: existing,
      ),
    );
    if (value == null) return;
    try {
      await profiles.saveBalancer(
        id: existing?.id,
        name: value.name,
        memberIds: value.memberIds,
        memberGroupKeys: value.memberGroupKeys,
        strategy: value.strategy,
        probeUrl: tunnel.latencyProbeUrl,
        probeIntervalSeconds: value.probeIntervalSeconds,
        fallbackTarget: value.fallbackTarget,
      );
    } on FormatException catch (error) {
      if (!context.mounted) return;
      OrexNotice.show(
        context,
        SnackBar(content: Text(context.privateLabel(error.message.toString()))),
      );
    }
  }

  Future<void> _deleteTarget(
    BuildContext context,
    String id,
    String name,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => OrexConfirmDialog(
        title: 'Delete?'.tr,
        content: Text('"{}" will be removed from this device.'.trf([context.privateLabel(name)])),
        confirmLabel: 'Delete'.tr,
        icon: Icons.delete_outline_rounded,
      ),
    );
    if (confirmed == true) await profiles.delete(id);
  }
}

class _ProfilesBody extends StatefulWidget {
  const _ProfilesBody({required this.owner});

  final ProfilesScreen owner;

  @override
  State<_ProfilesBody> createState() => _ProfilesBodyState();
}

enum _ProfileSelectionScope { servers, subscriptions }

class _ProfilesBodyState extends State<_ProfilesBody> {
  final Set<String> _selectedProfileIds = <String>{};
  final Set<String> _expandedSectionKeys = <String>{};
  final Set<String> _collapsedSectionKeys = <String>{};
  _ProfileSelectionScope? _selectionScope;
  String? _draggingProfileId;

  ProfilesController get profiles => widget.owner.profiles;
  TunnelController get tunnel => widget.owner.tunnel;
  bool get _selectionMode =>
      _selectionScope != null && _selectedProfileIds.isNotEmpty;
  bool get _selectingServers =>
      _selectionScope == _ProfileSelectionScope.servers;
  bool get _selectingSubscriptions =>
      _selectionScope == _ProfileSelectionScope.subscriptions;

  Set<String> get _manualProfileIds => {
        for (final profile in profiles.profiles)
          if (!profiles.isSubscriptionProfile(profile.id)) profile.id,
      };

  List<ProxySubscription> get _selectedSubscriptions => profiles.subscriptions
      .where(
        (subscription) => subscription.profileIds.isNotEmpty &&
            subscription.profileIds.every(_selectedProfileIds.contains),
      )
      .toList(growable: false);

  void _toggleSelection(String id) {
    if (!_selectingServers || profiles.isSubscriptionProfile(id)) return;
    setState(() {
      if (!_selectedProfileIds.add(id)) {
        _selectedProfileIds.remove(id);
      }
      if (_selectedProfileIds.isEmpty) _selectionScope = null;
    });
  }

  void _enterSelection(String id) {
    if (profiles.isSubscriptionProfile(id)) return;
    if (_selectionScope != null && !_selectingServers) return;
    if (_selectedProfileIds.contains(id)) return;
    setState(() {
      _selectionScope = _ProfileSelectionScope.servers;
      _selectedProfileIds.add(id);
    });
  }

  void _clearSelection() {
    if (_selectionScope == null && _selectedProfileIds.isEmpty) return;
    setState(() {
      _selectionScope = null;
      _selectedProfileIds.clear();
    });
  }

  void _selectAll() {
    final scope = _selectionScope;
    if (scope == null) return;
    setState(() {
      _selectedProfileIds.clear();
      switch (scope) {
        case _ProfileSelectionScope.servers:
          _selectedProfileIds.addAll(_manualProfileIds);
          break;
        case _ProfileSelectionScope.subscriptions:
          for (final subscription in profiles.subscriptions) {
            _selectedProfileIds.addAll(subscription.profileIds);
          }
          break;
      }
      if (_selectedProfileIds.isEmpty) _selectionScope = null;
    });
  }

  Future<void> _deleteSelected(BuildContext context) async {
    final ids = Set<String>.from(_selectedProfileIds);
    final scope = _selectionScope;
    if (ids.isEmpty || scope == null) return;

    if (scope == _ProfileSelectionScope.subscriptions) {
      final selectedSubscriptions = _selectedSubscriptions;
      if (selectedSubscriptions.isEmpty) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => OrexConfirmDialog(
          title: selectedSubscriptions.length == 1
              ? 'Delete subscription?'.tr
              : 'Delete {} subscriptions?'.trf([selectedSubscriptions.length]),
          content: Text(
            'Subscriptions and all their servers will be removed from the device.'.tr,
          ),
          confirmLabel: 'Delete'.tr,
          icon: Icons.delete_outline_rounded,
        ),
      );
      if (confirmed != true || !mounted) return;
      for (final subscription in selectedSubscriptions) {
        await profiles.deleteSubscription(subscription.id);
        if (!mounted) return;
      }
      _clearSelection();
      return;
    }

    final manualIds = ids.where((id) => !profiles.isSubscriptionProfile(id)).toSet();
    if (manualIds.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => OrexConfirmDialog(
        title: 'Delete {} profiles?'.trf([manualIds.length]),
        content: Text(
          'The selected servers will be removed from this device.'.tr,
        ),
        confirmLabel: 'Delete'.tr,
        icon: Icons.delete_outline_rounded,
      ),
    );
    if (confirmed != true || !mounted) return;
    await profiles.deleteProfiles(manualIds);
    if (!mounted) return;
    _clearSelection();
  }

  Future<void> _exportSelected(BuildContext context) async {
    final ids = Set<String>.from(_selectedProfileIds);
    final scope = _selectionScope;
    if (ids.isEmpty || scope == null) return;
    if (scope == _ProfileSelectionScope.subscriptions) {
      final selectedSubscriptions = _selectedSubscriptions;
      if (selectedSubscriptions.isEmpty) return;
      const copyUrls = '__copy_subscription_urls__';
      const exportServers = '__export_subscription_servers__';
      final action = await showOrexChoiceSheet<String>(
        context,
        title: selectedSubscriptions.length == 1
            ? 'Export subscription'.tr
            : 'Export subscriptions'.tr,
        options: [
          OrexChoiceSheetOption<String>(
            value: copyUrls,
            icon: Icons.link_rounded,
            title: 'Copy original link'.tr,
            subtitle: 'For multiple subscriptions — one link per line'.tr,
          ),
          OrexChoiceSheetOption<String>(
            value: exportServers,
            icon: Icons.data_object_rounded,
            title: 'Export servers as Xray JSON'.tr,
          ),
        ],
      );
      if (action == null || !context.mounted) return;
      if (action == copyUrls) {
        await Clipboard.setData(
          ClipboardData(
            text: selectedSubscriptions.map((item) => item.url).join('\n'),
          ),
        );
        if (!context.mounted) return;
        OrexNotice.show(
          context,
          SnackBar(
            content: Text(
              selectedSubscriptions.length == 1
                  ? 'Subscription link copied'.tr
                  : 'Subscription links copied'.tr,
            ),
          ),
        );
        return;
      }
      final profileIds = <String>{
        for (final subscription in selectedSubscriptions) ...subscription.profileIds,
      };
      if (profileIds.isEmpty) return;
      await widget.owner._showXrayJsonExportMenu(
        context,
        profileIds: profileIds,
        suggestedBaseName: selectedSubscriptions.length == 1
            ? selectedSubscriptions.single.name
            : 'orexray-subscriptions-${selectedSubscriptions.length}',
      );
      return;
    }

    await widget.owner._showXrayJsonExportMenu(
      context,
      profileIds: ids,
      suggestedBaseName: 'orexray-selected-${ids.length}',
    );
  }

  Future<void> _pingSelected() async {
    if (_selectedProfileIds.isEmpty || tunnel.refreshingLatency) {
      return;
    }
    await tunnel.refreshProfileLatencies(
      Set<String>.from(_selectedProfileIds),
    );
  }

  List<_ProfileSection> _buildProfileSections(
    List<TunnelProfile> currentProfiles, {
    required bool subscriptions,
  }) {
    final byId = <String, TunnelProfile>{
      for (final profile in currentProfiles) profile.id: profile,
    };
    final sections = <_ProfileSection>[];
    for (final group in profiles.profileGroups) {
      if (group.isSubscription != subscriptions) continue;
      final items = <TunnelProfile>[
        for (final id in group.profileIds)
          if (byId[id] case final profile?) profile,
      ];
      if (items.isEmpty) continue;
      sections.add(
        _ProfileSection(
          key: group.key,
          title: group.title,
          profiles: List.unmodifiable(items),
          subscription: group.subscription,
          manualGroupName: group.isManualGroup ? group.title : null,
        ),
      );
    }
    return sections;
  }

  int _selectedCountForSection(_ProfileSection section) => section.profiles
      .where((profile) => _selectedProfileIds.contains(profile.id))
      .length;

  _ProfileSelectionScope _scopeForSection(_ProfileSection section) =>
      section.subscription == null
          ? _ProfileSelectionScope.servers
          : _ProfileSelectionScope.subscriptions;

  void _toggleSectionSelection(_ProfileSection section) {
    final scope = _scopeForSection(section);
    if (_selectionScope != null && _selectionScope != scope) return;
    final ids = section.profiles.map((profile) => profile.id).toSet();
    setState(() {
      _selectionScope ??= scope;
      final fullySelected = ids.every(_selectedProfileIds.contains);
      if (fullySelected) {
        _selectedProfileIds.removeAll(ids);
      } else {
        _selectedProfileIds.addAll(ids);
      }
      if (_selectedProfileIds.isEmpty) _selectionScope = null;
    });
  }

  void _enterSectionSelection(_ProfileSection section) {
    final scope = _scopeForSection(section);
    if (_selectionScope != null && _selectionScope != scope) return;
    setState(() {
      _selectionScope = scope;
      _selectedProfileIds.addAll(
        section.profiles.map((profile) => profile.id),
      );
    });
  }

  bool _sectionExpanded(_ProfileSection section, String? activeId) {
    if (_expandedSectionKeys.contains(section.key)) return true;
    if (_collapsedSectionKeys.contains(section.key)) return false;
    if (section.subscription != null) {
      return activeId != null &&
          section.profiles.any((profile) => profile.id == activeId);
    }
    return true;
  }

  void _toggleSection(_ProfileSection section, String? activeId) {
    final expanded = _sectionExpanded(section, activeId);
    setState(() {
      if (expanded) {
        _expandedSectionKeys.remove(section.key);
        _collapsedSectionKeys.add(section.key);
      } else {
        _collapsedSectionKeys.remove(section.key);
        _expandedSectionKeys.add(section.key);
      }
    });
  }

  Future<String?> _requestGroupName(
    BuildContext context, {
    String initialValue = '',
    String? title,
  }) async {
    final controller = TextEditingController(text: initialValue);
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title ?? 'New group'.tr),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 80,
            decoration: InputDecoration(hintText: 'For example, Work'.tr),
            onSubmitted: (value) {
              final normalized = value.trim();
              if (normalized.isNotEmpty) {
                Navigator.of(dialogContext).pop(normalized);
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text('Cancel'.tr),
            ),
            FilledButton(
              onPressed: () {
                final normalized = controller.text.trim();
                if (normalized.isNotEmpty) {
                  Navigator.of(dialogContext).pop(normalized);
                }
              },
              child: Text('Save'.tr),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _assignToGroup(
    BuildContext context,
    Iterable<String> profileIds,
  ) async {
    final ids = profileIds.toSet();
    final manualIds = ids
        .where((id) => !profiles.isSubscriptionProfile(id))
        .toSet();
    if (manualIds.isEmpty) {
      OrexNotice.show(
        context,
        SnackBar(
          content: Text('Subscription servers are auto-grouped'.tr),
        ),
      );
      return;
    }

    const createGroup = '__create_group__';
    const clearGroup = '__clear_group__';
    final action = await showOrexChoiceSheet<String>(
      context,
      title: 'Move to group'.tr,
      options: [
        OrexChoiceSheetOption<String>(
          value: clearGroup,
          icon: Icons.folder_off_outlined,
          title: 'Servers'.tr,
        ),
        for (final name in profiles.manualGroupNames)
          OrexChoiceSheetOption<String>(
            value: name,
            icon: Icons.folder_outlined,
            title: context.privateLabel(name),
          ),
        OrexChoiceSheetOption<String>(
          value: createGroup,
          icon: Icons.create_new_folder_outlined,
          title: 'New group'.tr,
        ),
      ],
    );
    if (action == null || !context.mounted) return;

    String? targetGroup;
    if (action == createGroup) {
      targetGroup = await _requestGroupName(context);
      if (targetGroup == null || !context.mounted) return;
    } else if (action != clearGroup) {
      targetGroup = action;
    }

    final changed = await profiles.setProfilesGroup(manualIds, targetGroup);
    if (!context.mounted) return;
    if (ids.length != manualIds.length) {
      OrexNotice.show(
        context,
        SnackBar(
          content: Text(
            'Moved {}; subscription servers were left in their groups'.trf([changed]),
          ),
        ),
      );
    }
  }

  Future<void> _renameManualGroup(BuildContext context, String name) async {
    final next = await _requestGroupName(
      context,
      initialValue: name,
      title: 'Rename group'.tr,
    );
    if (next == null || next == name || !mounted) return;
    await profiles.renameProfileGroup(name, next);
  }

  Future<void> _deleteManualGroup(BuildContext context, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => OrexConfirmDialog(
        title: 'Ungroup?'.tr,
        content: Text('Profiles from the "{}" group will remain in the "Servers" section.'.trf([context.privateLabel(name)])),
        confirmLabel: 'Ungroup'.tr,
        icon: Icons.folder_off_outlined,
      ),
    );
    if (confirmed != true) return;
    await profiles.deleteProfileGroup(name);
  }

  Future<void> _openSubscriptionUrl(
    BuildContext context,
    String url,
  ) async {
    try {
      await ExternalUrlLauncher.open(url);
    } on Object catch (error) {
      if (!context.mounted) return;
      OrexNotice.show(
        context,
        SnackBar(content: Text('Failed to open the link: {}'.trf([context.privateLabel(error.toString())]))),
      );
    }
  }

  Future<void> _copySubscriptionUrl(
    BuildContext context,
    ProxySubscription subscription,
  ) async {
    await Clipboard.setData(ClipboardData(text: subscription.url));
    if (!context.mounted) return;
    OrexNotice.show(
      context,
      SnackBar(content: Text('Subscription link copied'.tr)),
    );
  }

  Future<void> _exportSubscriptionServers(
    BuildContext context,
    ProxySubscription subscription,
  ) async {
    if (subscription.profileIds.isEmpty) return;
    await widget.owner._showXrayJsonExportMenu(
      context,
      profileIds: subscription.profileIds.toSet(),
      suggestedBaseName: subscription.name,
    );
  }

  Future<void> _selectFromProfiles(String id) async {
    if (!tunnel.canChangeTarget) return;
    await tunnel.selectTarget(id);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([profiles, tunnel.egressChanges]),
      builder: (context, _) {
        final currentProfiles = profiles.profiles;
        // Names are display labels, not identifiers. Mark collisions without
        // renaming imported or subscription-managed server profiles.
        final nameCounts = <String, int>{};
        for (final item in currentProfiles) {
          final name = item.name.trim().toLowerCase();
          nameCounts[name] = (nameCounts[name] ?? 0) + 1;
        }
        final validIds = currentProfiles.map((profile) => profile.id).toSet();
        _selectedProfileIds.removeWhere((id) => !validIds.contains(id));
        if (_selectedProfileIds.isEmpty) _selectionScope = null;
        final activeTarget = profiles.selectedTarget;
        final manualSections = _buildProfileSections(
          currentProfiles,
          subscriptions: false,
        );
        final subscriptionSections = _buildProfileSections(
          currentProfiles,
          subscriptions: true,
        );
        final subscriptionSectionsById = <String, _ProfileSection>{
          for (final section in subscriptionSections)
            if (section.subscription case final subscription?)
              subscription.id: section,
        };
        final manualProfileCount = manualSections.fold<int>(
          0,
          (count, section) => count + section.profiles.length,
        );
        final manualSelectedCount = manualSections.fold<int>(
          0,
          (count, section) => count + _selectedCountForSection(section),
        );
        final hasManualGroups =
            manualSections.any((section) => section.manualGroupName != null);
        final groupedManualView = manualSections.length > 1 || hasManualGroups;
        final selectedSubscriptions = _selectedSubscriptions;
        final selectedSubscriptionCount = selectedSubscriptions.length;
        final canGroupSelected = _selectingServers && _selectedProfileIds.isNotEmpty;

        Widget buildProfileCard(
          TunnelProfile profile,
          int localIndex,
          _ProfileSection section, {
          bool allowReorder = true,
          bool nested = false,
        }) {
          final serverSelectionEnabled =
              section.subscription == null && _selectingServers;
          final card = _ProfileCard(
            profile: profile,
            duplicateName: (nameCounts[profile.name.trim().toLowerCase()] ?? 0) > 1,
            identity: tunnel.egressIdentityFor(profile.id),
            selected: activeTarget?.id == profile.id,
            multiSelected: serverSelectionEnabled &&
                _selectedProfileIds.contains(profile.id),
            selectionMode: serverSelectionEnabled,
            dragging: _draggingProfileId == profile.id,
            onSelect: () {
              if (_selectingServers && section.subscription == null) {
                _toggleSelection(profile.id);
              } else if (!_selectionMode) {
                unawaited(_selectFromProfiles(profile.id));
              }
            },
            onLongPress: _selectionScope == null && section.subscription == null
                ? () => _enterSelection(profile.id)
                : null,
            latencyMs: profile.latencyMs,
            onRefreshPing: tunnel.canRefreshTargetLatency(profile.id)
                ? () => tunnel.refreshProfileLatency(profile.id)
                : null,
            onEdit: () => widget.owner._showEditProfileDialog(context, profile),
            onExport: () => widget.owner._showXrayJsonExportMenu(
              context,
              profileId: profile.id,
              suggestedBaseName: profile.name,
            ),
            onDelete: () => widget.owner._deleteTarget(
              context,
              profile.id,
              profile.name,
            ),
            onGroup: section.subscription == null
                ? () => _assignToGroup(context, {profile.id})
                : null,
          );
          return Padding(
            key: ValueKey(profile.id),
            padding: EdgeInsets.only(bottom: nested ? 4 : 7),
            child: _selectingServers && allowReorder
                ? ReorderableDelayedDragStartListener(
                    index: localIndex,
                    child: card,
                  )
                : card,
          );
        }

        Widget buildManualGroupHeader(_ProfileSection section) {
          final selectedCount = _selectedCountForSection(section);
          return _ProfileGroupHeader(
            title: context.privateLabel(section.title),
            count: section.profiles.length,
            selectedCount: selectedCount,
            selectionMode: _selectingServers,
            expanded: _sectionExpanded(section, activeTarget?.id),
            onToggle: () => _selectingServers
                ? _toggleSectionSelection(section)
                : _toggleSection(section, activeTarget?.id),
            onLongPress: _selectionScope == null
                ? () => _enterSectionSelection(section)
                : null,
            onExpandToggle: () => _toggleSection(section, activeTarget?.id),
            onRename: section.manualGroupName == null
                ? null
                : () => _renameManualGroup(
                      context,
                      section.manualGroupName!,
                    ),
            onDelete: section.manualGroupName == null
                ? null
                : () => _deleteManualGroup(
                      context,
                      section.manualGroupName!,
                    ),
          );
        }


        final slivers = <Widget>[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            sliver: SliverToBoxAdapter(
              child: AnimatedBuilder(
                animation: tunnel.profileUiChanges,
                builder: (context, _) => _ProfilesHeader(
                  refreshingLatency: tunnel.refreshingLatency,
                  canRefreshLatency: currentProfiles.isNotEmpty,
                  selectionMode: _selectionMode,
                  selectionScope: _selectionScope,
                  allSelected: switch (_selectionScope) {
                    _ProfileSelectionScope.servers => manualProfileCount > 0 &&
                        manualSelectedCount == manualProfileCount,
                    _ProfileSelectionScope.subscriptions =>
                      profiles.subscriptions.isNotEmpty &&
                          selectedSubscriptionCount == profiles.subscriptions.length,
                    null => false,
                  },
                  onOpenProfileMenu: () => widget.owner._showProfileMenu(context),
                  onRefreshLatency: tunnel.refreshAllLatencies,
                  onCloseSelection: _clearSelection,
                  onSelectAll: _selectAll,
                  onPingSelected: _pingSelected,
                  onExportSelected: () => _exportSelected(context),
                  onDeleteSelected: () => _deleteSelected(context),
                  onGroupSelected: () =>
                      _assignToGroup(context, _selectedProfileIds),
                  canGroupSelected: canGroupSelected,
                ),
              ),
            ),
          ),
          if (profiles.subscriptions.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
              sliver: SliverToBoxAdapter(
                child: _SectionTitle(
                  title: 'Subscriptions'.tr,
                  count: profiles.subscriptions.length,
                  selectedCount:
                      _selectingSubscriptions ? selectedSubscriptionCount : null,
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverReorderableList(
                itemCount: profiles.subscriptions.length,
                itemBuilder: (context, index) {
                  final subscription = profiles.subscriptions[index];
                  final section = subscriptionSectionsById[subscription.id];
                  final selectedCount = section == null
                      ? 0
                      : _selectedCountForSection(section);
                  final fullySelected = section != null &&
                      section.profiles.isNotEmpty &&
                      selectedCount == section.profiles.length;
                  final expanded = section != null &&
                      _sectionExpanded(section, activeTarget?.id);
                  final card = _SubscriptionCard(
                    subscription: subscription,
                    refreshing: profiles.subscriptionRefreshing(subscription.id),
                    expanded: expanded,
                    selectedCount: selectedCount,
                    selectionMode: _selectingSubscriptions,
                    onToggle: section == null
                        ? null
                        : () => _selectingSubscriptions
                            ? _toggleSectionSelection(section)
                            : _toggleSection(section, activeTarget?.id),
                    onLongPress: section == null || _selectionScope != null
                        ? null
                        : () => _enterSectionSelection(section),
                    onExpandToggle: section == null
                        ? null
                        : () => _toggleSection(section, activeTarget?.id),
                    onRefresh: () => widget.owner._refreshSubscription(
                      context,
                      subscription,
                    ),
                    onDelete: () => widget.owner._deleteSubscription(
                      context,
                      subscription,
                    ),
                    onCopyUrl: () => _copySubscriptionUrl(
                      context,
                      subscription,
                    ),
                    onExportServers: () => _exportSubscriptionServers(
                      context,
                      subscription,
                    ),
                    onOpenSupport: subscription.supportUrl.isEmpty
                        ? null
                        : () => _openSubscriptionUrl(
                              context,
                              subscription.supportUrl,
                            ),
                    onOpenWebPage: subscription.webPageUrl.isEmpty
                        ? null
                        : () => _openSubscriptionUrl(
                              context,
                              subscription.webPageUrl,
                            ),
                  );
                  final header = _selectingSubscriptions &&
                          fullySelected &&
                          profiles.subscriptions.length > 1
                      ? ReorderableDelayedDragStartListener(
                          index: index,
                          child: card,
                        )
                      : card;
                  return Column(
                    key: ValueKey('subscription-section-${subscription.id}'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      if (expanded)
                        _NestedGroupChildren(
                          child: Column(
                            children: [
                              for (var profileIndex = 0;
                                  profileIndex < section.profiles.length;
                                  profileIndex++)
                                buildProfileCard(
                                  section.profiles[profileIndex],
                                  profileIndex,
                                  section,
                                  allowReorder: false,
                                  nested: true,
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 4),
                    ],
                  );
                },
                onReorderItem: (oldIndex, newIndex) {
                  if (newIndex == oldIndex) return;
                  unawaited(
                    profiles.reorderSubscriptions(oldIndex, newIndex),
                  );
                },
                proxyDecorator: (child, index, animation) => AnimatedBuilder(
                  animation: animation,
                  child: child,
                  builder: (context, child) {
                    final scale = Tween<double>(begin: 1, end: 1.012).evaluate(
                      CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                        reverseCurve: Curves.easeInCubic,
                      ),
                    );
                    return Transform.scale(scale: scale, child: child);
                  },
                ),
              ),
            ),
          ],
          if (manualProfileCount > 0) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
              sliver: SliverToBoxAdapter(
                child: _SectionTitle(
                  title: 'Servers'.tr,
                  count: manualProfileCount,
                  selectedCount:
                      _selectingServers ? manualSelectedCount : null,
                ),
              ),
            ),
            if (groupedManualView)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverReorderableList(
                  itemCount: manualSections.length,
                  itemBuilder: (context, groupIndex) {
                    final section = manualSections[groupIndex];
                    final selectedCount = _selectedCountForSection(section);
                    final fullySelected = selectedCount == section.profiles.length;
                    final expanded = _sectionExpanded(section, activeTarget?.id);
                    final groupHeader = buildManualGroupHeader(section);
                    final draggableHeader = _selectingServers &&
                            fullySelected &&
                            manualSections.length > 1
                        ? ReorderableDelayedDragStartListener(
                            index: groupIndex,
                            child: groupHeader,
                          )
                        : groupHeader;
                    return Column(
                      key: ValueKey('manual-section-${section.key}'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        draggableHeader,
                        if (expanded)
                          _NestedGroupChildren(
                            child: ReorderableListView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              buildDefaultDragHandles: false,
                              itemCount: section.profiles.length,
                              itemBuilder: (context, index) => buildProfileCard(
                                section.profiles[index],
                                index,
                                section,
                                nested: true,
                              ),
                              onReorderStart: (index) {
                                if (!mounted ||
                                    index < 0 ||
                                    index >= section.profiles.length) {
                                  return;
                                }
                                setState(
                                  () => _draggingProfileId =
                                      section.profiles[index].id,
                                );
                              },
                              onReorderEnd: (_) {
                                if (mounted && _draggingProfileId != null) {
                                  setState(() => _draggingProfileId = null);
                                }
                              },
                              proxyDecorator: (child, index, animation) =>
                                  AnimatedBuilder(
                                animation: animation,
                                child: child,
                                builder: (context, child) {
                                  final scale = Tween<double>(
                                    begin: 1,
                                    end: 1.015,
                                  ).evaluate(
                                    CurvedAnimation(
                                      parent: animation,
                                      curve: Curves.easeOutCubic,
                                      reverseCurve: Curves.easeInCubic,
                                    ),
                                  );
                                  return Transform.scale(
                                    scale: scale,
                                    child: child,
                                  );
                                },
                              ),
                              onReorderItem: (oldIndex, newIndex) {
                                if (newIndex == oldIndex) return;
                                unawaited(
                                  profiles.reorderProfilesInScope(
                                    section.profiles
                                        .map((profile) => profile.id)
                                        .toList(growable: false),
                                    oldIndex,
                                    newIndex,
                                  ),
                                );
                              },
                            ),
                          ),
                        const SizedBox(height: 4),
                      ],
                    );
                  },
                  onReorderItem: (oldIndex, newIndex) {
                    if (newIndex == oldIndex) return;
                    unawaited(
                      profiles.reorderProfileGroups(
                        manualSections.map((item) => item.key).toList(),
                        oldIndex,
                        newIndex,
                      ),
                    );
                  },
                  proxyDecorator: (child, index, animation) => AnimatedBuilder(
                    animation: animation,
                    child: child,
                    builder: (context, child) {
                      final scale = Tween<double>(begin: 1, end: 1.012).evaluate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                          reverseCurve: Curves.easeInCubic,
                        ),
                      );
                      return Transform.scale(scale: scale, child: child);
                    },
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverReorderableList(
                  itemCount: manualSections.single.profiles.length,
                  itemBuilder: (context, index) => buildProfileCard(
                    manualSections.single.profiles[index],
                    index,
                    manualSections.single,
                  ),
                  onReorderStart: (index) {
                    if (!mounted ||
                        index < 0 ||
                        index >= manualSections.single.profiles.length) {
                      return;
                    }
                    setState(
                      () => _draggingProfileId =
                          manualSections.single.profiles[index].id,
                    );
                  },
                  onReorderEnd: (_) {
                    if (mounted && _draggingProfileId != null) {
                      setState(() => _draggingProfileId = null);
                    }
                  },
                  proxyDecorator: (child, index, animation) => AnimatedBuilder(
                    animation: animation,
                    child: child,
                    builder: (context, child) {
                      final scale = Tween<double>(begin: 1, end: 1.015).evaluate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                          reverseCurve: Curves.easeInCubic,
                        ),
                      );
                      return Transform.scale(scale: scale, child: child);
                    },
                  ),
                  onReorderItem: (oldIndex, newIndex) {
                    unawaited(
                      profiles.reorderProfilesInScope(
                        manualSections.single.profiles
                            .map((profile) => profile.id)
                            .toList(growable: false),
                        oldIndex,
                        newIndex,
                      ),
                    );
                  },
                ),
              ),
          ],
          if (profiles.balancers.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SectionTitle(
                      title: 'Balancers'.tr,
                      count: profiles.balancers.length,
                    ),
                    const SizedBox(height: 10),
                    for (final balancer in profiles.balancers)
                      Padding(
                        key: ValueKey(balancer.id),
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _BalancerCard(
                          balancer: balancer,
                          identity: tunnel.egressIdentityFor(balancer.id),
                          members: profiles.effectiveBalancerMembers(balancer),
                          selected: activeTarget?.id == balancer.id,
                          activeMemberName: activeTarget?.id == balancer.id
                              ? tunnel.activeBalancerMemberName(
                                  profiles.targetById(balancer.id),
                                )
                              : null,
                          latencyMs: profiles.targetById(balancer.id)?.latencyMs,
                          onRefreshPing:
                              tunnel.canRefreshTargetLatency(balancer.id)
                                  ? () => tunnel.refreshTargetLatency(balancer.id)
                                  : null,
                          onSelect: () => _selectFromProfiles(balancer.id),
                          onEdit: () => widget.owner._showBalancerDialog(
                            context,
                            existing: balancer,
                          ),
                          onDelete: () => widget.owner._deleteTarget(
                            context,
                            balancer.id,
                            balancer.name,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (currentProfiles.isEmpty &&
              profiles.subscriptions.isEmpty &&
              profiles.balancers.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              sliver: SliverToBoxAdapter(
                child: _EmptyProfiles(
                  onImport: () => widget.owner._showProfileMenu(context),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
        ];

        return CustomScrollView(slivers: slivers);
      },
    );
  }
}

class _ProfilesHeader extends StatelessWidget {
  const _ProfilesHeader({
    required this.refreshingLatency,
    required this.canRefreshLatency,
    required this.selectionMode,
    required this.selectionScope,
    required this.allSelected,
    required this.onOpenProfileMenu,
    required this.onRefreshLatency,
    required this.onCloseSelection,
    required this.onSelectAll,
    required this.onPingSelected,
    required this.onExportSelected,
    required this.onDeleteSelected,
    required this.onGroupSelected,
    required this.canGroupSelected,
  });

  final bool refreshingLatency;
  final bool canRefreshLatency;
  final bool selectionMode;
  final _ProfileSelectionScope? selectionScope;
  final bool allSelected;
  final VoidCallback onOpenProfileMenu;
  final Future<void> Function() onRefreshLatency;
  final VoidCallback onCloseSelection;
  final VoidCallback onSelectAll;
  final Future<void> Function() onPingSelected;
  final VoidCallback onExportSelected;
  final VoidCallback onDeleteSelected;
  final VoidCallback onGroupSelected;
  final bool canGroupSelected;

  @override
  Widget build(BuildContext context) {
    final serverSelection = selectionScope == _ProfileSelectionScope.servers;
    final actions = <OrexHeaderAction>[];
    if (!selectionMode) {
      actions.addAll([
        OrexHeaderAction(
          tooltip: 'Add profile'.tr,
          label: 'Profile'.tr,
          icon: Icons.add_rounded,
          trailingIcon: Icons.keyboard_arrow_down_rounded,
          onPressed: onOpenProfileMenu,
        ),
        OrexHeaderAction(
          tooltip: 'Check ping'.tr,
          label: 'Check ping'.tr,
          icon: Icons.network_ping_rounded,
          onPressed: refreshingLatency || !canRefreshLatency
              ? null : () => onRefreshLatency(),
        ),
      ]);
    } else {
      actions.add(OrexHeaderAction(
        tooltip: 'Ping'.tr,
        label: 'Ping'.tr,
        icon: Icons.network_ping_rounded,
        onPressed: refreshingLatency ? null : () => onPingSelected(),
      ));
      actions.add(OrexHeaderAction(
        tooltip: 'Export'.tr,
        label: 'Export'.tr,
        icon: Icons.ios_share_rounded,
        onPressed: onExportSelected,
      ));
      if (serverSelection) {
        actions.add(OrexHeaderAction(
          tooltip: 'Group'.tr,
          label: 'Group'.tr,
          icon: Icons.folder_outlined,
          onPressed: canGroupSelected ? onGroupSelected : null,
        ));
      }
      actions.addAll([
        OrexHeaderAction(
          tooltip: selectionScope == _ProfileSelectionScope.subscriptions
              ? 'Delete subscriptions'.tr : 'Delete'.tr,
          label: selectionScope == _ProfileSelectionScope.subscriptions
              ? 'Delete'.tr : 'Delete'.tr,
          icon: Icons.delete_outline_rounded,
          color: OrexPalette.of(context).danger,
          onPressed: onDeleteSelected,
        ),
        OrexHeaderAction(
          tooltip: 'Select all'.tr,
          label: 'Select all'.tr,
          icon: Icons.select_all_rounded,
          onPressed: allSelected ? null : onSelectAll,
        ),
        OrexHeaderAction(
          tooltip: 'Done'.tr,
          label: 'Done'.tr,
          icon: Icons.check_rounded,
          onPressed: onCloseSelection,
        ),
      ]);
    }
    return OrexAdaptiveHeader(
      title: 'Profiles'.tr,
      subtitle: 'Servers, ping and Xray balancers'.tr,
      icon: Icons.dns_rounded,
      actions: actions,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.count,
    this.selectedCount,
  });

  final String title;
  final int count;
  final int? selectedCount;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final primary = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title.toUpperCase(),
          style: textTheme.bodySmall?.copyWith(
            color: OrexPalette.of(context).accent,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(width: 8),
        Text('$count', style: textTheme.bodySmall),
      ],
    );
    final selected = selectedCount;
    return Padding(
      // Match SettingsSection titles: page padding (20) + section label inset (8).
      padding: const EdgeInsets.only(left: 8),
      child: AnimatedSize(
        duration: OrexMotion.duration(context, OrexMotion.compact),
        curve: OrexMotion.curve,
        alignment: Alignment.topLeft,
        child: Wrap(
          spacing: 14,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            primary,
            if (selected != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'SELECTED'.tr,
                    style: textTheme.bodySmall?.copyWith(
                      color: OrexPalette.of(context).accent,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('$selected', style: textTheme.bodySmall),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _NestedGroupChildren extends StatelessWidget {
  const _NestedGroupChildren({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(left: 10),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: OrexPalette.of(context).accent.withValues(alpha: 0.34),
            width: 2,
          ),
        ),
      ),
      child: child,
    );
  }
}

class _NestedGroupChild extends StatelessWidget {
  const _NestedGroupChild({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _NestedGroupChildren(child: child);
  }
}

class _ProfileGroupHeader extends StatelessWidget {
  const _ProfileGroupHeader({
    required this.title,
    required this.count,
    required this.selectedCount,
    required this.selectionMode,
    required this.expanded,
    required this.onToggle,
    required this.onExpandToggle,
    required this.onLongPress,
    this.onRename,
    this.onDelete,
  });

  final String title;
  final int count;
  final int selectedCount;
  final bool selectionMode;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onExpandToggle;
  final VoidCallback? onLongPress;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final partiallySelected = selectedCount > 0 && selectedCount < count;
    final fullySelected = count > 0 && selectedCount == count;
    return Padding(
      padding: EdgeInsets.only(bottom: expanded ? 4 : 10),
      child: GlassPanel(
        borderRadius: 18,
        blur: 14,
        tint: selectedCount > 0 ? OrexPalette.of(context).accent : null,
        opacity: selectedCount > 0 ? 0.24 : 0.34,
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          mouseCursor: SystemMouseCursors.click,
          onTap: onToggle,
          onLongPress: onLongPress,
          leading: Icon(Icons.folder_outlined,
            color: OrexPalette.of(context).accent,
          ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text('{} servers'.trf([count])),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selectionMode)
                Checkbox(
                  tristate: true,
                  value: partiallySelected ? null : fullySelected,
                  onChanged: (_) => onToggle(),
                )
              else if (onRename != null || onDelete != null)
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'rename') onRename?.call();
                    if (value == 'delete') onDelete?.call();
                  },
                  itemBuilder: (context) => [
                    if (onRename != null)
                      PopupMenuItem(
                        value: 'rename',
                        child: Text('Rename'.tr),
                      ),
                    if (onDelete != null)
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Ungroup'.tr),
                      ),
                  ],
                ),
              IconButton(
                tooltip: expanded ? 'Collapse'.tr : 'Expand'.tr,
                onPressed: onExpandToggle,
                icon: Icon(
                  expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyProfiles extends StatelessWidget {
  const _EmptyProfiles({required this.onImport});

  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      borderRadius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 44),
      child: Column(
        children: [
          const SquirrelMascot(size: 104),
          const SizedBox(height: 22),
          Text('No server yet'.tr,
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            'Import a link, a subscription, or Xray JSON with one or more profiles.'.tr,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: onImport,
            icon: const Icon(Icons.add_link_rounded),
            label: Text('Import a profile'.tr),
          ),
        ],
      ),
    );
  }
}

class _ImportSubscriptionDialog extends StatefulWidget {
  const _ImportSubscriptionDialog({required this.profiles});

  final ProfilesController profiles;

  @override
  State<_ImportSubscriptionDialog> createState() =>
      _ImportSubscriptionDialogState();
}

class _ImportSubscriptionDialogState extends State<_ImportSubscriptionDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'Paste the subscription URL'.tr);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.profiles.importSubscription(value);
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message.toString());
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Failed to add the subscription: {}'.trf([error]));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Import subscription'.tr),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Standard HTTP/HTTPS subscriptions are supported: link list, Base64 list and Xray JSON.'.tr,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _controller,
              enabled: !_loading,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: 'Subscription URL'.tr,
                errorText: _error,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(),
          child: Text('Cancel'.tr),
        ),
        FilledButton(
          onPressed: _loading ? null : _submit,
          child: _loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text('Import'.tr),
        ),
      ],
    );
  }
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({
    required this.subscription,
    required this.refreshing,
    required this.expanded,
    required this.selectedCount,
    required this.selectionMode,
    required this.onToggle,
    required this.onExpandToggle,
    required this.onLongPress,
    required this.onRefresh,
    required this.onDelete,
    required this.onCopyUrl,
    required this.onExportServers,
    required this.onOpenSupport,
    required this.onOpenWebPage,
  });

  final ProxySubscription subscription;
  final bool refreshing;
  final bool expanded;
  final int selectedCount;
  final bool selectionMode;
  final VoidCallback? onToggle;
  final VoidCallback? onExpandToggle;
  final VoidCallback? onLongPress;
  final VoidCallback onRefresh;
  final VoidCallback onDelete;
  final VoidCallback onCopyUrl;
  final VoidCallback onExportServers;
  final VoidCallback? onOpenSupport;
  final VoidCallback? onOpenWebPage;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(subscription.url);
    final host = uri?.host ?? subscription.url;
    final count = subscription.profileIds.length;
    final partiallySelected = selectedCount > 0 && selectedCount < count;
    final fullySelected = count > 0 && selectedCount == count;
    final userInfo = subscription.parsedUserInfo;
    final rawNotices = context.hideAddresses
        ? const <String>[]
        : subscription.notices.take(3).toList(growable: false);
    final announcement = context.hideAddresses ? '' : subscription.announce;
    final normalizedName = subscription.name.trim().toLowerCase();
    final normalizedHost = host.trim().toLowerCase();
    final summaryItems = <String>[
      '{} servers'.trf([count]),
      if (!context.hideAddresses && normalizedHost.isNotEmpty && normalizedHost != normalizedName) host,
      if (subscription.lastUpdatedEpochMs case final updated?)
        _relativeSubscriptionUpdate(updated),
    ];
    final hasUsageMetadata = userInfo != null &&
        (userInfo.totalBytes != null || userInfo.expiresAt != null);

    return Padding(
      padding: EdgeInsets.only(bottom: expanded ? 4 : 10),
      child: GlassPanel(
        borderRadius: 18,
        blur: 16,
        tint: selectedCount > 0 ? OrexPalette.of(context).accent : null,
        opacity: selectedCount > 0 ? 0.24 : 0.42,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          mouseCursor: onToggle == null
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
          onTap: onToggle,
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                leading: Icon(Icons.cloud_sync_outlined,
                  color: OrexPalette.of(context).accent,
                ),
                title: Text(
                  context.privateLabel(subscription.name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: _DotSeparatedText(
                  items: summaryItems,
                  maxLines: 2,
                  style: null,
                ),
                trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selectionMode)
                    Checkbox(
                      tristate: true,
                      value: partiallySelected ? null : fullySelected,
                      onChanged: onToggle == null ? null : (_) => onToggle!(),
                    )
                  else ...[
                    IconButton(
                      tooltip: 'Update subscription'.tr,
                      onPressed:
                          refreshing ? null : onRefresh,
                      icon: refreshing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Subscription actions'.tr,
                      enabled: !refreshing,
                      onSelected: (value) {
                        if (value == 'copy-url') onCopyUrl();
                        if (value == 'export-json') onExportServers();
                        if (value == 'web-page') onOpenWebPage?.call();
                        if (value == 'support') onOpenSupport?.call();
                        if (value == 'delete') onDelete();
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: 'copy-url',
                          child: Text('Copy original link'.tr),
                        ),
                        PopupMenuItem(
                          value: 'export-json',
                          child: Text('Export servers as Xray JSON'.tr),
                        ),
                        if (onOpenWebPage != null)
                          PopupMenuItem(
                            value: 'web-page',
                            child: Text('Account'.tr),
                          ),
                        if (onOpenSupport != null)
                          PopupMenuItem(
                            value: 'support',
                            child: Text('Support'.tr),
                          ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete subscription'.tr),
                        ),
                      ],
                    ),
                  ],
                  IconButton(
                    tooltip: expanded ? 'Collapse'.tr : 'Expand'.tr,
                    onPressed: onExpandToggle,
                    icon: Icon(
                      expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                    ),
                  ),
                ],
              ),
            ),
            if (rawNotices.isNotEmpty || announcement.isNotEmpty)
              const Divider(height: 1, indent: 16, endIndent: 16),
            if (rawNotices.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: _DotSeparatedText(
                  items: rawNotices,
                  maxLines: 2,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (announcement.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  announcement,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: OrexPalette.of(context).accent,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            if (hasUsageMetadata) ...[
              const Divider(height: 1, indent: 16, endIndent: 16),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: _SubscriptionMetadataPanel(
                  userInfo: userInfo,
                  onOpenSupport: onOpenSupport,
                  onOpenWebPage: onOpenWebPage,
                ),
              ),
            ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DotSeparatedText extends StatelessWidget {
  const _DotSeparatedText({
    required this.items,
    required this.style,
    this.maxLines = 2,
  });

  final List<String> items;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final cleanItems = items
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
    if (cleanItems.isEmpty) return const SizedBox.shrink();

    final effectiveStyle = style ?? DefaultTextStyle.of(context).style;
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(String value) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: effectiveStyle),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      return painter.width;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth) {
          return Text(cleanItems.join(' · '), style: effectiveStyle);
        }
        final lines = <List<String>>[];
        var current = <String>[];
        var consumed = 0;
        for (final item in cleanItems) {
          final candidate = [...current, item];
          if (current.isNotEmpty &&
              widthOf(candidate.join(' · ')) > constraints.maxWidth) {
            lines.add(current);
            if (lines.length >= maxLines) break;
            current = <String>[item];
          } else {
            current = candidate;
          }
          consumed += 1;
        }
        if (lines.length < maxLines && current.isNotEmpty) {
          lines.add(current);
        }
        final displayed = lines.fold<int>(0, (sum, line) => sum + line.length);
        final truncated =
            displayed < cleanItems.length || consumed < cleanItems.length;

        return AnimatedSize(
          duration: OrexMotion.duration(context, OrexMotion.compact),
          curve: OrexMotion.curve,
          alignment: Alignment.topLeft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < lines.length; index++)
                Text(
                  '${lines[index].join(' · ')}${truncated && index == lines.length - 1 ? ' …' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: effectiveStyle,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SubscriptionMetadataPanel extends StatelessWidget {
  const _SubscriptionMetadataPanel({
    required this.userInfo,
    required this.onOpenSupport,
    required this.onOpenWebPage,
  });

  final SubscriptionUserInfo? userInfo;
  final VoidCallback? onOpenSupport;
  final VoidCallback? onOpenWebPage;

  @override
  Widget build(BuildContext context) {
    final info = userInfo;
    final total = info?.totalBytes;
    final expiry = info?.expiresAt;
    final usageFraction = info?.usageFraction;
    final remaining = info?.remainingBytes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (info != null && total != null) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  'Used {} / {}'.trf([_formatSubscriptionBytes(info.usedBytes), _formatSubscriptionBytes(total)]),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (remaining != null)
                Text(
                  '{} left'.trf([_formatSubscriptionBytes(remaining)]),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: OrexPalette.of(context).accent,
                        fontWeight: FontWeight.w600,
                      ),
                ),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              minHeight: 6,
              value: usageFraction,
              backgroundColor:
                  Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.10),
              color: OrexPalette.of(context).accent,
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (expiry != null) ...[
          Text(
            _formatSubscriptionExpiry(expiry),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
        ],
        if (onOpenWebPage != null || onOpenSupport != null) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onOpenWebPage != null)
                OutlinedButton.icon(
                  onPressed: onOpenWebPage,
                  icon: const Icon(Icons.account_circle_outlined, size: 18),
                  label: Text('Account'.tr),
                ),
              if (onOpenSupport != null)
                OutlinedButton.icon(
                  onPressed: onOpenSupport,
                  icon: const Icon(Icons.support_agent_rounded, size: 18),
                  label: Text('Support'.tr),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

String _formatSubscriptionBytes(int bytes) {
  final units = <String>['B'.tr, 'KB'.tr, 'MB'.tr, 'GB'.tr, 'TB'.tr];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  final digits = unit <= 1 || value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String _formatSubscriptionExpiry(DateTime expiry) {
  final now = DateTime.now();
  final difference = expiry.difference(now);
  if (difference <= Duration.zero) return 'Expired'.tr;
  final days = (difference.inSeconds / Duration.secondsPerDay).ceil();
  final l10n = OrexL10n.instance;
  return 'Until {} · {}'.trf([
    l10n.dayMonth(expiry),
    l10n.plural(days, 'day'),
  ]);
}

String _relativeSubscriptionUpdate(int epochMs) {
  final elapsed = DateTime.now().difference(
    DateTime.fromMillisecondsSinceEpoch(epochMs),
  );
  final l10n = OrexL10n.instance;
  if (elapsed.isNegative || elapsed.inMinutes < 1) return 'updated just now'.tr;
  if (elapsed.inHours < 1) {
    return 'updated {} ago'.trf([l10n.plural(elapsed.inMinutes, 'minute')]);
  }
  if (elapsed.inDays < 1) {
    return 'updated {} ago'.trf([l10n.plural(elapsed.inHours, 'hour')]);
  }
  return 'updated {} ago'.trf([l10n.plural(elapsed.inDays, 'day')]);
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.profile,
    required this.duplicateName,
    required this.identity,
    required this.selected,
    required this.multiSelected,
    required this.selectionMode,
    required this.dragging,
    required this.onSelect,
    required this.onLongPress,
    required this.latencyMs,
    required this.onRefreshPing,
    required this.onEdit,
    required this.onExport,
    required this.onDelete,
    this.onGroup,
  });

  final TunnelProfile profile;
  final bool duplicateName;
  final EgressIdentity? identity;
  final bool selected;
  final bool multiSelected;
  final bool selectionMode;
  final bool dragging;
  final VoidCallback onSelect;
  final VoidCallback? onLongPress;
  final int? latencyMs;
  final VoidCallback? onRefreshPing;
  final VoidCallback onEdit;
  final VoidCallback onExport;
  final VoidCallback onDelete;
  final VoidCallback? onGroup;

  @override
  Widget build(BuildContext context) {
    const avatarSize = 40.0;
    const titleGap = 12.0;
    final card = RepaintBoundary(
      child: GlassPanel(
        borderRadius: 18,
        blur: dragging ? 0 : 18,
        tint: multiSelected ? OrexPalette.of(context).accent : null,
        opacity: dragging
            ? 0.88
            : multiSelected
                ? 0.24
                : 0.50,
        child: ListTile(
          contentPadding: const EdgeInsetsDirectional.only(start: 14, end: 6),
          horizontalTitleGap: titleGap,
          minVerticalPadding: 6,
          mouseCursor: SystemMouseCursors.click,
          onTap: onSelect,
          onLongPress: onLongPress,
          leading: EgressAvatar(
            identity: identity,
            size: avatarSize,
            selected: selected,
          ),
          title: LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
              final showId =
                  duplicateName && constraints.maxWidth >= 108 * scale;
              return Row(
                children: [
                  Expanded(
                    child: Text(
                      context.privateLabel(profile.name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (showId) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Profile ID: {}'.trf([profile.id]),
                      child: Text(
                        '#${profile.id.length > 8 ? profile.id.substring(0, 8).toUpperCase() : profile.id.toUpperCase()}',
                        key: ValueKey('duplicate-profile-id-${profile.id}'),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: OrexPalette.of(context).mutedText,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          subtitle: LayoutBuilder(builder: _subtitle),
          trailing: LayoutBuilder(
            builder: (context, constraints) {
              // Reserve the avatar, both ListTile gaps and the menu target.
              final available = constraints.maxWidth -
                  avatarSize -
                  2 * titleGap -
                  kMinInteractiveDimension;
              final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
              final showPing = available >= (duplicateName ? 182 : 108) * scale;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showPing)
                    _PingBadge(
                      latencyMs: latencyMs,
                      onTap: onRefreshPing,
                      expandTarget: true,
                    ),
                  _menu(),
                ],
              );
            },
          ),
        ),
      ),
    );
    return card;
  }

  Widget _subtitle(BuildContext context, BoxConstraints constraints) {
    final protocol = '${profile.protocol} · ${profile.transportLabel}';
    final style = Theme.of(context).textTheme.bodySmall;
    var label = protocol;
    if (!context.hideAddresses) {
      final full = '${profile.endpoint} · $protocol';
      final width = TextPainter.computeWidth(
        text: TextSpan(
            text: full, style: DefaultTextStyle.of(context).style.merge(style)),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      );
      if (width <= constraints.maxWidth) label = full;
    }
    return Text(
      label,
      textDirection: TextDirection.ltr,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }

  Widget _menu() => selectionMode
      ? Checkbox(
          value: multiSelected,
          onChanged: (_) => onSelect(),
        )
      : PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'edit') onEdit();
            if (value == 'ping') onRefreshPing?.call();
            if (value == 'export') onExport();
            if (value == 'group') onGroup?.call();
            if (value == 'delete') onDelete();
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'edit',
              child: Text('Edit'.tr),
            ),
            PopupMenuItem(
              value: 'ping',
              enabled: onRefreshPing != null,
              child: Text('Check ping'.tr),
            ),
            PopupMenuItem(
              value: 'export',
              child: Text('Export Xray JSON'.tr),
            ),
            if (onGroup != null)
              PopupMenuItem(
                value: 'group',
                child: Text('Group…'.tr),
              ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'delete',
              child: Text('Delete'.tr),
            ),
          ],
        );
}

class _PingBadge extends StatelessWidget {
  const _PingBadge({
    required this.latencyMs,
    required this.onTap,
    this.expandTarget = false,
  });

  final int? latencyMs;
  final VoidCallback? onTap;
  final bool expandTarget;

  @override
  Widget build(BuildContext context) {
    final palette = OrexPalette.of(context);
    final color = switch (latencyMs) {
      null => palette.mutedText,
      < 100 => palette.success,
      < 1000 => palette.accent,
      _ => palette.danger,
    };
    final tint = color.withValues(alpha: 0.12);
    final background = Color.alphaBlend(tint, palette.surface);
    final style = DefaultTextStyle.of(context).style.copyWith(
      color: OrexPalette.readableText(color, background),
      fontSize: 12,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    const padding = EdgeInsets.symmetric(horizontal: 9, vertical: 4);
    final minWidth = (latencyMs ?? 0) < 10
        ? padding.horizontal +
            TextPainter.computeWidth(
              text: TextSpan(text: '{} ms'.trf([88]), style: style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            )
        : 0.0;
    final badge = Container(
      constraints: BoxConstraints(minWidth: minWidth),
      padding: padding,
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        latencyMs == null ? '- ms'.tr : '{} ms'.trf([latencyMs]),
        textAlign: TextAlign.center,
        maxLines: 1,
        style: style,
      ),
    );
    // Material adds hit padding outside the visible ink and focus outline.
    final target = TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        textStyle: style,
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        visualDensity: VisualDensity.standard,
        tapTargetSize: expandTarget
            ? MaterialTapTargetSize.padded
            : MaterialTapTargetSize.shrinkWrap,
        shape: const StadiumBorder(),
      ),
      child: badge,
    );
    if (onTap == null) {
      // A disabled button lets the parent ListTile switch the active VPN.
      // Consume the tap without advertising a focusable action.
      return MouseRegion(
        cursor: SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () {},
          child: target,
        ),
      );
    }
    return target;
  }
}

class _BalancerCard extends StatelessWidget {
  const _BalancerCard({
    required this.balancer,
    required this.identity,
    required this.members,
    required this.selected,
    required this.activeMemberName,
    required this.latencyMs,
    required this.onRefreshPing,
    required this.onSelect,
    required this.onEdit,
    required this.onDelete,
  });

  final BalancerProfile balancer;
  final EgressIdentity? identity;
  final List<TunnelProfile> members;
  final bool selected;
  final String? activeMemberName;
  final int? latencyMs;
  final VoidCallback? onRefreshPing;
  final VoidCallback onSelect;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      borderRadius: 22,
      opacity: 0.50,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        mouseCursor: SystemMouseCursors.click,
        onTap: onSelect,
        leading: EgressAvatar(
          identity: identity,
          fallbackIcon: Icons.hub_rounded,
          selected: selected,
        ),
        title: Row(
          children: [
            Expanded(
                child: Text(context.privateLabel(balancer.name),
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
            _PingBadge(
              latencyMs: latencyMs,
              onTap: onRefreshPing,
            ),
          ],
        ),
        subtitle: Text(
          '{} servers{}\n{}'.trf([
            members.length,
            activeMemberName == null ? '' : ' · ${context.privateLabel(activeMemberName!)}',
            members.map((e) => context.privateLabel(e.name)).join(' · '),
          ]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: true,
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'edit') onEdit();
            if (value == 'delete') onDelete();
          },
          itemBuilder: (context) => [
            PopupMenuItem(value: 'edit', child: Text('Edit'.tr)),
            PopupMenuDivider(),
            PopupMenuItem(value: 'delete', child: Text('Delete'.tr)),
          ],
        ),
      ),
    );
  }
}

Widget _withImportFieldTraversal(
  BuildContext context,
  TextEditingController controller,
  TextField field,
) {
  if (Theme.of(context).platform != TargetPlatform.android) return field;
  return Actions(
    actions: {
      DirectionalCaretMovementIntent: _ImportFieldArrowAction(controller),
    },
    child: field,
  );
}

class _ImportFieldArrowAction
    extends ContextAction<DirectionalCaretMovementIntent> {
  _ImportFieldArrowAction(this.controller);

  final TextEditingController controller;

  @override
  bool get isActionEnabled => callingAction?.isActionEnabled ?? false;

  @override
  Object? invoke(
    DirectionalCaretMovementIntent intent, [
    BuildContext? context,
  ]) {
    final editAction = callingAction;
    if (editAction == null || context == null) return null;
    final before = controller.value;
    final result =
        Actions.of(context).invokeAction(editAction, intent, context);
    // Let Flutter move the caret across wrapped lines before leaving the field.
    if (intent is ExtendSelectionVerticallyToAdjacentLineIntent &&
        intent.collapseSelection &&
        before.selection.isCollapsed &&
        before.composing.isCollapsed &&
        controller.selection == before.selection) {
      FocusManager.instance.primaryFocus?.focusInDirection(
        intent.forward ? TraversalDirection.down : TraversalDirection.up,
      );
    }
    return result;
  }
}

class _ImportLinkDialog extends StatefulWidget {
  const _ImportLinkDialog({
    required this.profiles,
    this.openQrOnStart = false,
  });

  final ProfilesController profiles;
  final bool openQrOnStart;

  @override
  State<_ImportLinkDialog> createState() => _ImportLinkDialogState();
}

class _ImportLinkDialogState extends State<_ImportLinkDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _error;
  bool _importing = false;
  bool _readingQr = false;

  @override
  void initState() {
    super.initState();
    if (widget.openQrOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_readQr());
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _error = 'The clipboard has no text'.tr);
      return;
    }
    setState(() {
      _controller.text = text;
      _controller.selection = TextSelection.collapsed(offset: text.length);
      _error = null;
    });
  }

  Future<void> _readQr() async {
    if (_importing || _readingQr) {
      return;
    }
    setState(() {
      _readingQr = true;
      _error = null;
    });
    try {
      final String? link;
      if (Platform.isAndroid) {
        link = await showDialog<String>(
          context: context,
          builder: (_) => const QrCameraDialog(),
        );
      } else {
        link = await QrLinkImport.pickFromImage();
      }
      if (!mounted || link == null) {
        return;
      }
      if (!QrLinkImport.isSupportedLink(link)) {
        throw FormatException('The QR code does not contain a supported profile link'.tr);
      }
      setState(() {
        _controller.text = link!.trim();
        _controller.selection = TextSelection.collapsed(
          offset: _controller.text.length,
        );
        _error = null;
      });
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } on Object {
      if (mounted) {
        setState(() => _error = 'Failed to recognize the QR code'.tr);
      }
    } finally {
      if (mounted) {
        setState(() => _readingQr = false);
      }
    }
  }

  Future<void> _submit() async {
    if (_importing) return;
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final profile = await widget.profiles.importLink(_controller.text);
      if (mounted) Navigator.of(context).pop(profile);
    } on VlessLinkFormatException catch (error) {
      if (mounted) {
        setState(() {
          _importing = false;
          _error = error.message;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _importing = false;
          _error = 'Failed to import: {}'.trf([error]);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Opening the Android IME here can leave confirmation keys stuck on old devices.
    final focusPaste = !widget.openQrOnStart &&
        Theme.of(context).platform == TargetPlatform.android;
    return AlertDialog(
      title: Text('Import profile'.tr),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _withImportFieldTraversal(
              context,
              _controller,
              TextField(
                controller: _controller,
                minLines: 4,
                maxLines: 8,
                autofocus: !focusPaste,
                enabled: !_importing,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  hintText: 'vless://…, vmess://…, ss://…, socks5://…',
                  errorText: _error,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                autofocus: focusPaste,
                onPressed: _importing || _readingQr ? null : _pasteFromClipboard,
                icon: const Icon(Icons.content_paste_rounded),
                label: Text('Paste from clipboard'.tr),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _importing ? null : () => Navigator.of(context).pop(),
          child: Text('Cancel'.tr),
        ),
        FilledButton(
          onPressed: _importing ? null : _submit,
          child: _importing
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text('Save'.tr),
        ),
      ],
    );
  }
}

class _ImportXrayJsonDialog extends StatefulWidget {
  const _ImportXrayJsonDialog({required this.profiles});

  final ProfilesController profiles;

  @override
  State<_ImportXrayJsonDialog> createState() => _ImportXrayJsonDialogState();
}

class _ImportXrayJsonDialogState extends State<_ImportXrayJsonDialog> {
  final TextEditingController _controller = TextEditingController();
  final XrayJsonSource _source = XrayJsonSource();
  String? _error;
  bool _importing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _error = 'The clipboard has no JSON or URL'.tr);
      return;
    }
    setState(() {
      _controller.text = text;
      _controller.selection = TextSelection.collapsed(offset: text.length);
      _error = null;
    });
  }

  Future<void> _pickFile() async {
    if (_importing) return;
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Xray JSON',
            extensions: ['json'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      setState(() {
        _importing = true;
        _error = null;
      });
      if (await file.length() > XrayJsonCodec.maxPayloadBytes) {
        throw FormatException('Xray JSON is larger than 5 MB'.tr);
      }
      final payload = await file.readAsString();
      await _importPayload(payload, sourceLabel: file.name);
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _submit() async {
    if (_importing) return;
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = 'Paste JSON, a [] array or a URL'.tr);
      return;
    }
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final uri = Uri.tryParse(raw);
      if (uri != null &&
          uri.hasAuthority &&
          (uri.scheme == 'http' || uri.scheme == 'https')) {
        final payload = await _source.loadUrl(raw);
        await _importPayload(payload, sourceLabel: raw);
      } else {
        await _importPayload(raw);
      }
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _importPayload(
    String payload, {
    String sourceLabel = '',
  }) async {
    final result = await widget.profiles.importXrayJson(
      payload,
      sourceLabel: sourceLabel,
    );
    if (mounted) Navigator.of(context).pop(result);
  }

  void _showError(Object error) {
    if (!mounted) return;
    setState(() {
      _importing = false;
      _error = error is FormatException
          ? error.message.toString()
          : 'Failed to import JSON: {}'.trf([error]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final focusPaste = Theme.of(context).platform == TargetPlatform.android;
    return AlertDialog(
      title: Text('Import Xray JSON'.tr),
      scrollable: true,
      content: SizedBox(
        width: 620,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Supports a full Xray config, a single outbound, a [] array of multiple configs and an HTTP/HTTPS link with JSON. For an updatable server list use "Subscription".'.tr,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _withImportFieldTraversal(
              context,
              _controller,
              TextField(
                controller: _controller,
                minLines: 5,
                maxLines: 12,
                autofocus: !focusPaste,
                enabled: !_importing,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  hintText:
                      '{ "outbounds": [...] }\nor https://example.com/config.json'
                          .tr,
                  errorText: _error,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton.icon(
                  onPressed: _importing ? null : _pickFile,
                  icon: const Icon(Icons.file_open_outlined),
                  label: Text('Choose .json'.tr),
                ),
                TextButton.icon(
                  autofocus: focusPaste,
                  onPressed: _importing ? null : _pasteFromClipboard,
                  icon: const Icon(Icons.content_paste_rounded),
                  label: Text('From clipboard'.tr),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _importing ? null : () => Navigator.of(context).pop(),
          child: Text('Cancel'.tr),
        ),
        FilledButton(
          onPressed: _importing ? null : _submit,
          child: _importing
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text('Import'.tr),
        ),
      ],
    );
  }
}

class _EditProfileDialog extends StatefulWidget {
  const _EditProfileDialog({
    required this.profile,
    this.title,
    this.allowProtocolSelection = false,
  });

  final TunnelProfile profile;
  final String? title;
  final bool allowProtocolSelection;

  @override
  State<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends State<_EditProfileDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.profile.name);
  late final TextEditingController _address =
      TextEditingController(text: widget.profile.address);
  late final TextEditingController _port =
      TextEditingController(text: '${widget.profile.port}');
  late final TextEditingController _uuid =
      TextEditingController(text: widget.profile.userId);
  late final TextEditingController _protocolPassword =
      TextEditingController(text: widget.profile.password);
  late final TextEditingController _encryption =
      TextEditingController(text: widget.profile.encryption);
  late final TextEditingController _vmessSecurity =
      TextEditingController(text: widget.profile.vmessSecurity);
  late final TextEditingController _serverName =
      TextEditingController(text: widget.profile.serverName);
  late final TextEditingController _fingerprint =
      TextEditingController(text: widget.profile.fingerprint);
  late final TextEditingController _password =
      TextEditingController(text: widget.profile.realityPassword);
  late final TextEditingController _shortId =
      TextEditingController(text: widget.profile.shortId);
  late final TextEditingController _path =
      TextEditingController(text: widget.profile.path);
  late final TextEditingController _host =
      TextEditingController(text: widget.profile.host);
  late final TextEditingController _serviceName =
      TextEditingController(text: widget.profile.serviceName);
  late final TextEditingController _flow =
      TextEditingController(text: widget.profile.flow);
  late String _security = widget.profile.security;
  late String _transport = widget.profile.transport;
  late OutboundProtocol _protocol = widget.profile.outboundProtocol;
  bool _allowInsecure = false;
  String? _error;

  bool get _usesStreamSettings => switch (_protocol) {
        OutboundProtocol.vless ||
        OutboundProtocol.vmess ||
        OutboundProtocol.trojan ||
        OutboundProtocol.http =>
          true,
        OutboundProtocol.shadowsocks || OutboundProtocol.socks => false,
      };

  bool get _needsUserId =>
      _protocol == OutboundProtocol.vless ||
      _protocol == OutboundProtocol.vmess;
  bool get _canUseOptionalCredentials =>
      _protocol == OutboundProtocol.socks || _protocol == OutboundProtocol.http;
  bool get _needsPassword =>
      _protocol == OutboundProtocol.trojan ||
      _protocol == OutboundProtocol.shadowsocks ||
      _canUseOptionalCredentials;

  int get _defaultPort => switch (_protocol) {
        OutboundProtocol.vless ||
        OutboundProtocol.vmess ||
        OutboundProtocol.trojan =>
          443,
        OutboundProtocol.shadowsocks => 8388,
        OutboundProtocol.socks => 1080,
        OutboundProtocol.http => 80,
      };

  String get _defaultSecurity => switch (_protocol) {
        OutboundProtocol.trojan => 'tls',
        _ => 'none',
      };

  void _changeProtocol(OutboundProtocol value) {
    if (value == _protocol) return;
    setState(() {
      _protocol = value;
      _uuid.clear();
      _protocolPassword.clear();
      _flow.clear();
      _serverName.clear();
      _fingerprint.text = 'chrome';
      _password.clear();
      _shortId.clear();
      _path.clear();
      _host.clear();
      _serviceName.clear();
      _vmessSecurity.text = 'auto';
      _encryption.text =
          value == OutboundProtocol.shadowsocks ? 'aes-256-gcm' : 'none';
      _security = _defaultSecurity;
      _transport = 'raw';
      _allowInsecure = false;
      _error = null;
      _port.text = '$_defaultPort';
    });
  }

  @override
  void initState() {
    super.initState();
    _allowInsecure = widget.profile.allowInsecure;
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _address,
      _port,
      _uuid,
      _protocolPassword,
      _encryption,
      _vmessSecurity,
      _serverName,
      _fingerprint,
      _password,
      _shortId,
      _path,
      _host,
      _serviceName,
      _flow,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final port = int.tryParse(_port.text.trim());
    if (_name.text.trim().isEmpty || _address.text.trim().isEmpty) {
      setState(() => _error = 'Name and address are required'.tr);
      return;
    }
    if (_needsUserId && _uuid.text.trim().isEmpty) {
      setState(() => _error = '{} requires a UUID'.trf([_protocol.title]));
      return;
    }
    if ((_protocol == OutboundProtocol.trojan ||
            _protocol == OutboundProtocol.shadowsocks) &&
        _protocolPassword.text.isEmpty) {
      setState(() => _error = '{} requires a password'.trf([_protocol.title]));
      return;
    }
    if (_canUseOptionalCredentials &&
        (_uuid.text.trim().isEmpty != _protocolPassword.text.isEmpty)) {
      setState(() => _error = 'Provide both username and password'.tr);
      return;
    }
    if (_protocol == OutboundProtocol.shadowsocks &&
        _encryption.text.trim().isEmpty) {
      setState(() => _error = 'Shadowsocks requires an encryption method'.tr);
      return;
    }
    if (_protocol == OutboundProtocol.vmess &&
        !{
          'auto',
          'aes-128-gcm',
          'chacha20-poly1305',
        }.contains(_vmessSecurity.text.trim().toLowerCase())) {
      setState(
        () =>
            _error = 'VMess security: auto, aes-128-gcm or chacha20-poly1305'.tr,
      );
      return;
    }
    if (_usesStreamSettings &&
        _security == 'reality' &&
        _password.text.trim().isEmpty) {
      setState(() => _error = 'REALITY requires a public key'.tr);
      return;
    }
    if (port == null || port < 1 || port > 65535) {
      setState(() => _error = 'Invalid port'.tr);
      return;
    }
    Navigator.pop(
      context,
      widget.profile.copyWith(
        name: _name.text.trim(),
        address: _address.text.trim(),
        port: port,
        userId: _uuid.text.trim(),
        outboundProtocol: _protocol,
        password: _protocolPassword.text,
        encryption: _encryption.text.trim(),
        vmessSecurity: _vmessSecurity.text.trim().isEmpty
            ? 'auto'
            : _vmessSecurity.text.trim().toLowerCase(),
        flow: _flow.text.trim(),
        security: _security,
        transport: _transport,
        serverName: _serverName.text.trim(),
        fingerprint: _fingerprint.text.trim().isEmpty
            ? 'chrome'
            : _fingerprint.text.trim(),
        realityPassword: _password.text.trim(),
        shortId: _shortId.text.trim(),
        path: _path.text.trim(),
        host: _host.text.trim(),
        serviceName: _serviceName.text.trim(),
        allowInsecure: _allowInsecure,
        clearLatency: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title ?? 'Edit profile'.tr),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null) ...[
                Text(_error!, style: TextStyle(color: OrexPalette.of(context).danger)),
                const SizedBox(height: 10),
              ],
              _field(_name, 'Name'.tr),
              if (widget.allowProtocolSelection)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: DropdownButtonFormField<OutboundProtocol>(
                    key: ValueKey(_protocol),
                    initialValue: _protocol,
                    decoration: InputDecoration(labelText: 'Protocol'.tr),
                    items: [
                      for (final protocol in OutboundProtocol.values)
                        DropdownMenuItem(
                          value: protocol,
                          child: Text(protocol.title),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) _changeProtocol(value);
                    },
                  ),
                ),
              Row(children: [
                Expanded(flex: 3, child: _field(_address, 'Address'.tr)),
                const SizedBox(width: 10),
                Expanded(child: _field(_port, 'Port'.tr, number: true)),
              ]),
              if (_needsUserId || _canUseOptionalCredentials)
                _field(
                  _uuid,
                  _needsUserId ? 'UUID' : 'Username (optional)'.tr,
                ),
              if (_needsPassword)
                _field(
                  _protocolPassword,
                  _canUseOptionalCredentials
                      ? 'Password (optional)'.tr
                      : 'Password'.tr,
                ),
              if (_protocol == OutboundProtocol.shadowsocks)
                _field(
                  _encryption,
                  'Encryption method (e.g. aes-256-gcm)'.tr,
                ),
              if (_protocol == OutboundProtocol.vmess)
                _field(
                  _vmessSecurity,
                  'VMess security (auto / aes-128-gcm / chacha20-poly1305)',
                ),
              if (_usesStreamSettings) ...[
                if (_protocol == OutboundProtocol.vless)
                  _field(_flow, 'Flow (e.g. xtls-rprx-vision)'.tr),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _security,
                      decoration: const InputDecoration(labelText: 'Security'),
                      items: const [
                        DropdownMenuItem(value: 'none', child: Text('None')),
                        DropdownMenuItem(value: 'tls', child: Text('TLS')),
                        DropdownMenuItem(
                            value: 'reality', child: Text('REALITY')),
                      ],
                      onChanged: (value) =>
                          setState(() => _security = value ?? 'none'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _transport,
                      decoration: const InputDecoration(labelText: 'Transport'),
                      items: const [
                        DropdownMenuItem(
                            value: 'raw', child: Text('RAW / TCP')),
                        DropdownMenuItem(
                            value: 'websocket', child: Text('WebSocket')),
                        DropdownMenuItem(value: 'grpc', child: Text('gRPC')),
                        DropdownMenuItem(value: 'xhttp', child: Text('XHTTP')),
                        DropdownMenuItem(
                            value: 'httpupgrade', child: Text('HTTPUpgrade')),
                      ],
                      onChanged: (value) =>
                          setState(() => _transport = value ?? 'raw'),
                    ),
                  ),
                ]),
                if (_security == 'tls' || _security == 'reality') ...[
                  _field(_serverName, 'Server Name / SNI'),
                  _field(_fingerprint, 'Fingerprint'),
                ],
                if (_security == 'reality') ...[
                  _field(_password, 'REALITY public key / password'),
                  _field(_shortId, 'Short ID'),
                ],
                if (_transport == 'websocket' ||
                    _transport == 'xhttp' ||
                    _transport == 'httpupgrade') ...[
                  _field(_path, 'Path'),
                  _field(_host, 'Host'),
                ],
                if (_transport == 'grpc')
                  _field(_serviceName, 'gRPC service name'),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'.tr)),
        FilledButton(onPressed: _submit, child: Text('Save'.tr)),
      ],
    );
  }

  Widget _field(TextEditingController controller, String label,
      {bool number = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}

class _BalancerDraft {
  const _BalancerDraft({
    required this.name,
    required this.memberIds,
    required this.memberGroupKeys,
    required this.strategy,
    required this.probeIntervalSeconds,
    required this.fallbackTarget,
  });

  final String name;
  final List<String> memberIds;
  final List<String> memberGroupKeys;
  final BalancerStrategy strategy;
  final int probeIntervalSeconds;
  final String? fallbackTarget;
}

class _BalancerDialog extends StatefulWidget {
  const _BalancerDialog({
    required this.profiles,
    required this.groups,
    required this.probeUrl,
    this.existing,
  });

  final List<TunnelProfile> profiles;
  final List<ProfileGroupInfo> groups;
  final String probeUrl;
  final BalancerProfile? existing;

  @override
  State<_BalancerDialog> createState() => _BalancerDialogState();
}

class _BalancerDialogState extends State<_BalancerDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _interval = TextEditingController(
    text: '${widget.existing?.probeIntervalSeconds ?? 30}',
  );
  late final Set<String> _members =
      widget.existing?.memberIds.toSet() ?? <String>{};
  late final Set<String> _memberGroups =
      widget.existing?.memberGroupKeys.toSet() ?? <String>{};
  late BalancerStrategy _strategy =
      widget.existing?.strategy ?? BalancerStrategy.random;
  final Set<String> _expandedGroups = <String>{};
  String _fallbackValue = 'none';
  String? _error;

  @override
  void initState() {
    super.initState();
    final fallback = widget.existing?.fallbackTarget;
    final knownProfileFallback = fallback != null &&
        fallback.startsWith(BalancerProfile.fallbackProfilePrefix) &&
        widget.profiles.any(
          (profile) => BalancerProfile.fallbackProfile(profile.id) == fallback,
        );
    if (fallback == BalancerProfile.fallbackDirect ||
        fallback == BalancerProfile.fallbackBlock ||
        knownProfileFallback) {
      _fallbackValue = fallback!;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _interval.dispose();
    super.dispose();
  }

  List<ProfileGroupInfo> get _selectableGroups => widget.groups
      .where((group) => group.isManualFolder || group.isSubscription)
      .toList(growable: false);

  bool _canSelectWholeGroup(ProfileGroupInfo group) =>
      group.isManualFolder || group.isSubscription;

  Set<String> get _groupMemberIds => {
        for (final group in _selectableGroups)
          if (_memberGroups.contains(group.key)) ...group.profileIds,
      };

  TunnelProfile? _profileForId(String id) {
    for (final profile in widget.profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  Set<String> get _effectiveMemberIds => <String>{
        ..._members,
        ..._groupMemberIds,
      };

  void _submit() {
    final interval = int.tryParse(_interval.text.trim()) ?? 30;
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Provide the balancer name'.tr);
      return;
    }
    if (_effectiveMemberIds.isEmpty) {
      setState(() => _error = 'Select at least one server or folder'.tr);
      return;
    }
    Navigator.pop(
      context,
      _BalancerDraft(
        name: _name.text.trim(),
        memberIds: _members.toList(growable: false),
        memberGroupKeys: _memberGroups.toList(growable: false),
        strategy: _strategy,
        probeIntervalSeconds: interval,
        fallbackTarget: _fallbackValue == 'none' ? null : _fallbackValue,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null
          ? 'New balancer'.tr
          : 'Edit balancer'.tr),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_error != null) ...[
                Text(_error!, style: TextStyle(color: OrexPalette.of(context).danger)),
                const SizedBox(height: 10),
              ],
              TextField(
                  controller: _name,
                  decoration: InputDecoration(labelText: 'Name'.tr)),
              const SizedBox(height: 12),
              DropdownButtonFormField<BalancerStrategy>(
                initialValue: _strategy,
                decoration: InputDecoration(labelText: 'Strategy'.tr),
                items: [
                  for (final strategy in BalancerStrategy.values)
                    DropdownMenuItem(
                      value: strategy,
                      child: Text(strategy.title),
                    ),
                ],
                onChanged: (value) => setState(
                  () => _strategy = value ?? BalancerStrategy.random,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _fallbackValue,
                decoration: const InputDecoration(labelText: 'Fallback'),
                items: [
                  DropdownMenuItem(
                    value: 'none',
                    child: Text('No fallback'.tr),
                  ),
                  DropdownMenuItem(
                    value: BalancerProfile.fallbackDirect,
                    child: Text('Direct · direct'.tr),
                  ),
                  DropdownMenuItem(
                    value: BalancerProfile.fallbackBlock,
                    child: Text('Block · block'.tr),
                  ),
                  for (final profile in widget.profiles)
                    DropdownMenuItem(
                      value: BalancerProfile.fallbackProfile(profile.id),
                      child: Text('Profile · {}'.trf([context.privateLabel(profile.name)])),
                    ),
                ],
                onChanged: (value) => setState(
                  () => _fallbackValue = value ?? 'none',
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Xray uses fallbackTag when all balancer routes are observed to be unavailable.'.tr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_strategy == BalancerStrategy.leastPing ||
                  _fallbackValue != 'none') ...[
                const SizedBox(height: 12),
                InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Latency check address'.tr,
                  ),
                  child: Text(
                    context.privateAddress(widget.probeUrl),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Uses the shared address from "Network → Latency check".'.tr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _interval,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                      labelText: 'Check interval, seconds'.tr),
                ),
              ],
              const SizedBox(height: 16),
              Text('Routes'.tr, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                'You can select a whole folder or expand it and tick individual servers. A selected folder stays dynamic: new servers in it join the balancer automatically.'.tr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              for (final group in widget.groups) ...[
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    group.isSubscription
                        ? Icons.cloud_sync_outlined
                        : group.isManualFolder
                            ? Icons.folder_outlined
                            : Icons.folder_open_outlined,
                    color: OrexPalette.of(context).accent,
                  ),
                  title: Text(
                    context.privateLabel(group.title),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text('{} servers'.trf([group.profileIds.length])),
                  mouseCursor: SystemMouseCursors.click,
                  onTap: () => setState(() {
                    if (!_expandedGroups.add(group.key)) {
                      _expandedGroups.remove(group.key);
                    }
                  }),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_canSelectWholeGroup(group))
                        Checkbox(
                          value: _memberGroups.contains(group.key),
                          onChanged: (value) {
                            setState(() {
                              if (value == true) {
                                _memberGroups.add(group.key);
                                _members.removeAll(group.profileIds);
                                _expandedGroups.add(group.key);
                              } else {
                                _memberGroups.remove(group.key);
                              }
                            });
                          },
                        ),
                      Icon(
                        _expandedGroups.contains(group.key)
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                      ),
                    ],
                  ),
                ),
                if (_expandedGroups.contains(group.key))
                  for (final id in group.profileIds)
                    if (_profileForId(id) case final profile?)
                      Builder(
                        builder: (context) {
                          final inherited = _memberGroups.contains(group.key);
                          return _NestedGroupChild(
                            child: CheckboxListTile(
                              dense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              value: inherited || _members.contains(profile.id),
                              onChanged: inherited
                                  ? null
                                  : (value) {
                                      setState(() {
                                        if (value == true) {
                                          _members.add(profile.id);
                                        } else {
                                          _members.remove(profile.id);
                                        }
                                      });
                                    },
                              title: Text(
                                context.privateLabel(profile.name),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                inherited
                                    ? 'Enabled via group · {}'.trf([context.privateAddress(profile.endpoint)])
                                    : '${context.privateAddress(profile.endpoint)} · '
                                        '${profile.latencyMs == null ? '- ms'.tr : '{} ms'.trf([profile.latencyMs])}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          );
                        },
                      ),
                if (group != widget.groups.last) const Divider(height: 1),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'.tr)),
        FilledButton(onPressed: _submit, child: Text('Save'.tr)),
      ],
    );
  }
}
