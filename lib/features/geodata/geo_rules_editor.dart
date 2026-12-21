import 'package:flutter/material.dart';

import '../../core/geodata/geo_rule.dart';
import '../../core/geodata/geodata_controller.dart';
import '../../core/settings/connection_settings_controller.dart';
import '../../shared/l10n/orex_l10n.dart';
import '../../shared/theme/orex_palette.dart';
import '../../shared/widgets/orex_confirm_dialog.dart';
import '../../shared/widgets/orex_notice.dart';
import '../../shared/widgets/settings_section.dart';
import '../../shared/widgets/address_privacy.dart';
import 'filter_library.dart';

String _fieldName(GeoField field) => switch (field) {
      GeoField.domain => 'Domains'.tr,
      GeoField.ip => 'IP / CIDR',
      GeoField.protocol => 'Protocol'.tr,
      GeoField.localNetworks => 'Local networks directly'.tr,
    };

String _actionName(GeoAction action) => switch (action) {
      GeoAction.direct => 'Direct'.tr,
      GeoAction.block => 'Block'.tr,
      GeoAction.proxy => 'Via proxy'.tr,
    };

String? _presetName(GeoRule rule) {
  if (rule.name.isNotEmpty) return null;
  if (rule.action == GeoAction.block && rule.values.length == 1) {
    if (rule.values.single == 'bittorrent') return 'Block BitTorrent'.tr;
    if (rule.values.single == 'geosite:category-ads-all') {
      return 'Block ads'.tr;
    }
  }
  return null;
}

class GeoRulesEditor extends StatefulWidget {
  const GeoRulesEditor(
      {super.key, required this.controller, required this.settings});

  final GeoDataController controller;
  final ConnectionSettingsController settings;

  @override
  State<GeoRulesEditor> createState() => _GeoRulesEditorState();
}

class _GeoRulesEditorState extends State<GeoRulesEditor> {
  // Keep the row pitch consistent even when a title wraps above its caption.
  static double _rowHeight(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(16) * 4)
          .clamp(64.0, double.infinity);
  bool _saving = false;

  // The bypass stays in the stored order for compatibility. Only filters
  // have draggable rows, so map their visible indexes to stored positions.
  List<int> _filterSlots(List<GeoRule> rules) => [
        for (final (index, rule) in rules.indexed)
          if (rule.field != GeoField.localNetworks) index,
      ];

  Future<void> _save(List<GeoRule> next) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.settings.saveOrderedRules(next);
    } catch (error) {
      if (mounted) {
        OrexNotice.show(context,
            SnackBar(content: Text('Could not save routing rules'.tr)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit([int? index]) async {
    final rules = widget.settings.editableRules.toList();
    final slot = index == null ? null : _filterSlots(rules)[index];
    final result = await showDialog<GeoRule>(
      context: context,
      builder: (_) => _RuleDialog(
        initial: slot == null ? null : rules[slot],
        rules: rules,
        controller: widget.controller,
        sniffing: widget.settings.sniffingEnabled,
      ),
    );
    if (!mounted || result == null) return;
    if (slot == null) {
      // Keep the built-in private-network bypass ahead of proxy rules.
      final local = rules.indexWhere((r) => r.field == GeoField.localNetworks);
      if (result.action != GeoAction.proxy && local == rules.length - 1) {
        rules.insert(local, result);
      } else {
        rules.add(result);
      }
    } else {
      rules[slot] = result;
    }
    await _save(rules);
  }

  Future<void> _toggle(int index, bool value) async {
    final rules = widget.settings.editableRules.toList();
    final slot = _filterSlots(rules)[index];
    rules[slot] = rules[slot].withEnabled(value);
    await _save(rules);
  }

  Future<void> _change(int index, int delta) async {
    final rules = widget.settings.editableRules.toList();
    final slots = _filterSlots(rules);
    if (delta == 0) {
      final rule = rules.removeAt(slots[index]);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => OrexConfirmDialog(
          title: 'Delete rule?'.tr,
          content: Text(_summary(context, rule),
              maxLines: 5, overflow: TextOverflow.ellipsis),
          confirmLabel: 'Delete'.tr,
        ),
      );
      if (!mounted || confirmed != true) return;
    } else {
      final filters = [for (final slot in slots) rules[slot]];
      final moved = filters.removeAt(index);
      filters.insert(index + delta, moved);
      for (final (i, slot) in slots.indexed) {
        rules[slot] = filters[i];
      }
    }
    await _save(rules);
  }

  String _title(BuildContext context, GeoRule rule) {
    if (rule.name.isNotEmpty) return context.privateLabel(rule.name);
    return _presetName(rule) ??
        [_actionName(rule.action), _fieldName(rule.field)].join(' · ');
  }

  String _summary(BuildContext context, GeoRule rule) {
    final values = rule.editorEntries.take(4).join(' · ');
    final shown = rule.field == GeoField.protocol
        ? values
        : context.privateAddress(values);
    return rule.name.isEmpty ? shown : '${_actionName(rule.action)} · $shown';
  }

  Widget _row(BuildContext context, int index, List<GeoRule> rules) {
    final rule = rules[index];
    final title = _title(context, rule);
    final desktop = switch (Theme.of(context).platform) {
      TargetPlatform.windows ||
      TargetPlatform.linux ||
      TargetPlatform.macOS =>
        true,
      _ => false,
    };
    final icon = Icon(
      switch (rule.action) {
        GeoAction.block => Icons.block_rounded,
        GeoAction.direct => Icons.call_split_rounded,
        GeoAction.proxy => Icons.shield_rounded,
      },
      color: OrexPalette.of(context).accent,
    );
    final tile = ListTile(
      key: desktop ? ObjectKey(rule) : null,
      minTileHeight: _rowHeight(context),
      minVerticalPadding: 3,
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
      leading: desktop
          ? ReorderableDragStartListener(
              enabled: !_saving,
              index: index,
              child: MouseRegion(cursor: SystemMouseCursors.grab, child: icon),
            )
          : icon,
      title: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(height: 1.2)),
          if (_presetName(rule) == null)
            Text(_summary(context, rule),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.2)),
        ],
      ),
      onTap: _saving ? null : () => _edit(index),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Semantics(
          label: title,
          child: Switch(
            key: ValueKey('filter-toggle-$index'),
            value: rule.enabled,
            onChanged: _saving ? null : (value) => _toggle(index, value),
          ),
        ),
        PopupMenuButton<int>(
          enabled: !_saving,
          onSelected: (delta) =>
              delta == 2 ? _edit(index) : _change(index, delta),
          itemBuilder: (_) => [
            PopupMenuItem(value: 2, child: Text('Edit'.tr)),
            if (index > 0) PopupMenuItem(value: -1, child: Text('Move up'.tr)),
            if (index < rules.length - 1)
              PopupMenuItem(value: 1, child: Text('Move down'.tr)),
            PopupMenuItem(value: 0, child: Text('Delete'.tr)),
          ],
        ),
      ]),
    );
    if (desktop) return tile;
    return ReorderableDelayedDragStartListener(
      key: ObjectKey(rule),
      enabled: !_saving,
      index: index,
      child: tile,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final ordered = settings.editableRules;
    final rules = [for (final slot in _filterSlots(ordered)) ordered[slot]];
    final enabled = settings.geoRoutingEnabled;
    return SettingsSection(
      title: 'Routing by GeoData'.tr,
      subtitle: 'Rules apply top to bottom on the next connection.'.tr,
      children: [
        SwitchListTile(
          secondary: Icon(Icons.alt_route_rounded,
              color: OrexPalette.of(context).accent),
          title: Text('Use GeoData in routes'.tr),
          subtitle: Text('The first matching rule wins.'.tr),
          value: enabled,
          onChanged: settings.setGeoRoutingEnabled,
        ),
        if (settings.rulesDamaged)
          ListTile(
            leading: const Icon(Icons.warning_amber_rounded),
            title: Text('Check your saved routing rules before connecting.'.tr),
            trailing: TextButton(
                onPressed: _saving ? null : () => _save(ordered),
                child: Text('Save'.tr)),
          ),
        if (enabled) ...[
          const Divider(height: 1),
          if (rules.isNotEmpty)
            ReorderableListView.builder(
              shrinkWrap: true,
              primary: false,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: rules.length,
              itemBuilder: (context, index) => _row(context, index, rules),
              onReorderItem: (from, to) {
                if (from != to && !_saving) _change(from, to - from);
              },
            ),
          if (!settings.sniffingEnabled &&
              rules.any((r) => r.field == GeoField.protocol && r.enabled))
            ListTile(
                leading: const Icon(Icons.warning_amber_rounded),
                title: Text('Enable protocol sniffing in Network.'.tr)),
          if (rules.isNotEmpty) const Divider(height: 1),
          Semantics(
            container: true,
            child: ListTile(
              minTileHeight: _rowHeight(context),
              leading: Icon(Icons.add_rounded,
                  color: OrexPalette.of(context).accent),
              title: Text('Add rule'.tr),
              onTap: _saving ? null : () => _edit(),
            ),
          ),
        ],
      ],
    );
  }
}

Future<void> editLocalNetworks(
  BuildContext context,
  ConnectionSettingsController settings,
  GeoDataController controller,
) async {
  final initial = settings.orderedRules
      .singleWhere((rule) => rule.field == GeoField.localNetworks);
  final result = await showDialog<GeoRule>(
    context: context,
    builder: (_) => _RuleDialog(
      initial: initial,
      controller: controller,
      sniffing: settings.sniffingEnabled,
    ),
  );
  if (!context.mounted || result == null) return;
  if (settings.rulesDamaged) {
    OrexNotice.show(
        context,
        SnackBar(
            content:
                Text('Check your saved routing rules before connecting.'.tr)));
    return;
  }
  try {
    await settings.saveOrderedRules([
      for (final rule in settings.editableRules)
        if (rule.field == GeoField.localNetworks) result else rule,
    ]);
  } catch (_) {
    if (context.mounted) {
      OrexNotice.show(
          context, SnackBar(content: Text('Could not save routing rules'.tr)));
    }
  }
}

class _RuleDialog extends StatefulWidget {
  const _RuleDialog(
      {required this.initial,
      required this.controller,
      required this.sniffing,
      this.rules = const []});

  final GeoRule? initial;
  final GeoDataController controller;
  final bool sniffing;
  final List<GeoRule> rules;

  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  late GeoAction _action = widget.initial?.action ?? GeoAction.direct;
  late GeoField _field = widget.initial?.field ?? GeoField.domain;
  late final _input =
      TextEditingController(text: widget.initial?.entries.join('\n'));
  late final _automaticName =
      widget.initial == null ? null : _presetName(widget.initial!);
  late final _name =
      TextEditingController(text: _automaticName ?? widget.initial?.name);
  bool get _local => _field == GeoField.localNetworks;
  final _drafts = <GeoField, String>{};
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    FocusScope.of(context).unfocus();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => FilterLibrary(
        field: _field,
        controller: widget.controller,
        initial: _input.text,
        rules: widget.rules,
      ),
    );
    if (!mounted || result == null) return;
    _input.text = result;
    setState(() => _error = null);
  }

  void _save() {
    try {
      final rule = GeoRule.parse(_field, _action, _input.text.split('\n'),
          // Keep the preset translated on subsequent language changes.
          name: _name.text.trim() == _automaticName ? '' : _name.text,
          enabled: widget.initial?.enabled ?? true,
          applyWithoutGeoData: _local);
      for (final file in rule.externalFiles) {
        if (!widget.controller.assets
            .any((asset) => asset.fileName == file && asset.installed)) {
          setState(() => _error = 'Import {} first'.trf([file]));
          return;
        }
      }
      Navigator.pop(context, rule);
    } on FormatException catch (error) {
      setState(() => _error = 'Check line {}'.trf([error.offset ?? 1]));
    }
  }

  Widget _selectors(BuildContext context, double availableWidth) {
    final theme = Theme.of(context);
    final action = DropdownButtonFormField<GeoAction>(
      initialValue: _action,
      isExpanded: true,
      dropdownColor: theme.colorScheme.surface,
      decoration: InputDecoration(labelText: 'Action'.tr),
      items: [
        for (final option in GeoAction.values)
          DropdownMenuItem(value: option, child: Text(_actionName(option))),
      ],
      onChanged: (value) {
        if (value != null) setState(() => _action = value);
      },
    );
    final field = DropdownButtonFormField<GeoField>(
      initialValue: _field,
      isExpanded: true,
      dropdownColor: theme.colorScheme.surface,
      decoration: InputDecoration(labelText: 'Match type'.tr),
      items: [
        for (final option in [GeoField.domain, GeoField.ip, GeoField.protocol])
          DropdownMenuItem(value: option, child: Text(_fieldName(option))),
      ],
      onChanged: (value) {
        if (value == null || value == _field) return;
        setState(() {
          _drafts[_field] = _input.text;
          _field = value;
          _input.text = _drafts[value] ?? '';
          _error = null;
        });
      },
    );
    final insets = theme.dialogTheme.insetPadding?.horizontal ?? 80;
    final width = (availableWidth - insets - 48).clamp(0, 520);
    if (width < MediaQuery.textScalerOf(context).scale(350)) {
      return Column(children: [action, const SizedBox(height: 12), field]);
    }
    return Row(children: [
      Expanded(child: action),
      const SizedBox(width: 12),
      Expanded(child: field),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
        builder: (context, bounds) => AlertDialog(
              scrollable: true,
              title: Text(_local
                  ? _fieldName(_field)
                  : widget.initial == null
                      ? 'Add rule'.tr
                      : 'Edit rule'.tr),
              content: SizedBox(
                width: 520,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_local) ...[
                      Text('Saved ranges also apply when GeoData is off.'.tr,
                          style: Theme.of(context).textTheme.bodyMedium),
                      const SizedBox(height: 16),
                    ] else ...[
                      TextField(
                        controller: _name,
                        textInputAction: TextInputAction.next,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                            labelText: 'Filter name (optional)'.tr),
                      ),
                      const SizedBox(height: 12),
                      _selectors(context, bounds.maxWidth),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _input,
                      style: Theme.of(context).textTheme.bodyMedium,
                      textDirection: TextDirection.ltr,
                      autocorrect: false,
                      enableSuggestions: false,
                      minLines: 3,
                      maxLines: 7,
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                      decoration: InputDecoration(
                        labelText: _local ? 'IP / CIDR' : 'Filter values'.tr,
                        hintText: switch (_field) {
                          GeoField.domain => 'example.org',
                          GeoField.ip => '192.0.2.0/24',
                          GeoField.localNetworks => '192.168.0.0/16',
                          GeoField.protocol => 'bittorrent',
                        },
                        hintTextDirection: TextDirection.ltr,
                        helperText: 'One value per line. Any match applies.'.tr,
                        helperMaxLines: 3,
                        errorText: _error,
                        errorMaxLines: 3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: _choose,
                        icon: const Icon(Icons.local_library_outlined),
                        label: Text('Filter library'.tr),
                      ),
                    ),
                    if (_local)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          onPressed: () {
                            _input.text = GeoRule.privateNetworks.join('\n');
                            setState(() => _error = null);
                          },
                          icon: const Icon(Icons.restore_rounded),
                          label: Text('Restore default ranges'.tr),
                        ),
                      ),
                    if (_field == GeoField.protocol && !widget.sniffing)
                      Text('Enable protocol sniffing in Network.'.tr),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text('Cancel'.tr)),
                FilledButton(onPressed: _save, child: Text('Save'.tr)),
              ],
            ));
  }
}
