import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/apps/app_routing_controller.dart';
import '../../shared/theme/glass.dart';
import '../../shared/theme/orex_theme.dart';
import '../../shared/theme/orex_palette.dart';
import '../../shared/widgets/orex_radio_group.dart';
import '../../shared/widgets/settings_section.dart';
import '../../shared/l10n/orex_l10n.dart';

class AppsScreen extends StatefulWidget {
  const AppsScreen({super.key, required this.controller});

  final AppRoutingController controller;

  @override
  State<AppsScreen> createState() => _AppsScreenState();
}

class _AppsScreenState extends State<AppsScreen> {
  String _query = '';
  bool _selectedOnly = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        if (!widget.controller.supported) return const _UnsupportedAppsScreen();

        final query = _query.trim().toLowerCase();
        final selectedPackages = widget.controller.selectedPackages;
        final apps = widget.controller.apps.where((app) {
          final selected = selectedPackages.contains(app.packageName);
          if (_selectedOnly && !selected) return false;
          if (!widget.controller.showSystemApps &&
              app.isSystemComponent &&
              !selected) {
            return false;
          }
          if (query.isEmpty) return true;
          return app.label.toLowerCase().contains(query) ||
              app.packageName.toLowerCase().contains(query);
        }).toList(growable: false);

        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  SettingsPageHeader(
                    title: 'Apps'.tr,
                    subtitle:
                        'Split tunneling: exclusions or selected apps only'.tr,
                    icon: Icons.apps_rounded,
                  ),
                  const SizedBox(height: 22),
                  SettingsSection(
                    title: 'Mode'.tr,
                    subtitle: 'Applies on the next Android VPN start.'.tr,
                    children: [
                      OrexRadioGroup<AppRoutingMode>(
                        groupValue: widget.controller.mode,
                        onChanged: (mode) {
                          if (mode != null) {
                            unawaited(widget.controller.setMode(mode));
                          }
                        },
                        child: Column(
                          children: [
                            for (final mode in AppRoutingMode.values)
                              RadioListTile<AppRoutingMode>(
                                value: mode,
                                secondary: Icon(
                                  _modeIcon(mode),
                                  color: OrexPalette.of(context).accent,
                                ),
                                title: Text(mode.title),
                                subtitle: Text(mode.description),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  GlassPanel(
                    borderRadius: 20,
                    padding: const EdgeInsets.all(12),
                    child: AppListFilters(
                      search: TextField(
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText: 'Search for an app or package'.tr,
                          suffixIcon: IconButton(
                            tooltip: 'Refresh the list'.tr,
                            onPressed: widget.controller.loading
                                ? null
                                : () => unawaited(
                                      widget.controller.loadApps(force: true),
                                    ),
                            icon: widget.controller.loading
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.refresh_rounded),
                          ),
                        ),
                        onChanged: (value) => setState(() => _query = value),
                      ),
                      showSystemApps: widget.controller.showSystemApps,
                      selectedOnly: _selectedOnly,
                      onShowSystemApps: (value) => unawaited(
                        widget.controller.setShowSystemApps(value),
                      ),
                      onSelectedOnly: (value) =>
                          setState(() => _selectedOnly = value),
                    ),
                  ),
                  if (widget.controller.error != null) ...[
                    const SizedBox(height: 12),
                    GlassPanel(
                      borderRadius: 18,
                      tint: OrexColors.danger,
                      opacity: 0.14,
                      padding: const EdgeInsets.all(14),
                      child: Text(widget.controller.error!),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    '{} selected · {} shown · {} total'.trf([widget.controller.selectedPackages.length, apps.length, widget.controller.apps.length]),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                ]),
              ),
            ),
            if (widget.controller.loading && widget.controller.apps.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (apps.isEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
                sliver: SliverToBoxAdapter(
                  child: GlassPanel(
                    borderRadius: 20,
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('No apps found'.tr)),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final app = apps[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: GlassPanel(
                          borderRadius: 16,
                          padding: EdgeInsets.zero,
                          child: CheckboxListTile(
                            value: widget.controller.selectedPackages
                                .contains(app.packageName),
                            onChanged: (_) => unawaited(
                              widget.controller.togglePackage(app.packageName),
                            ),
                            secondary: _AppIcon(
                              app: app,
                              controller: widget.controller,
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    app.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (app.isSystemComponent)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      start: 8,
                                    ),
                                    child: Tooltip(
                                      message: 'System component'.tr,
                                      child: Icon(
                                        Icons.settings_rounded,
                                        size: 16,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Text(
                              app.packageName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      );
                    },
                    childCount: apps.length,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class AppListFilters extends StatelessWidget {
  const AppListFilters({
    super.key,
    required this.showSystemApps,
    required this.selectedOnly,
    required this.onShowSystemApps,
    required this.onSelectedOnly,
    this.search,
  });

  final bool showSystemApps;
  final bool selectedOnly;
  final ValueChanged<bool> onShowSystemApps;
  final ValueChanged<bool> onSelectedOnly;
  final Widget? search;

  @override
  Widget build(BuildContext context) {
    final palette = OrexPalette.of(context);
    final surface = Color.alphaBlend(
      palette.surface,
      palette.background.withValues(alpha: 1),
    );
    Widget chip(String label, bool selected, ValueChanged<bool> onSelected) {
      final background = selected
          ? Color.alphaBlend(palette.accent.withValues(alpha: 0.18), surface)
          : surface;
      return FilterChip(
        label: Text(label, textAlign: TextAlign.center),
        selected: selected,
        onSelected: onSelected,
        showCheckmark: false,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: const VisualDensity(horizontal: -2),
        padding: EdgeInsets.zero,
        labelPadding: const EdgeInsets.symmetric(horizontal: 9),
        color: WidgetStatePropertyAll(background),
        surfaceTintColor: Colors.transparent,
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(
            color: selected ||
                    states.contains(WidgetState.focused) ||
                    states.contains(WidgetState.hovered)
                ? palette.accent
                : palette.border,
          ),
        ),
        labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: _readableText(palette.text, background),
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
      );
    }

    final system =
        chip('System components'.tr, showSystemApps, onShowSystemApps);
    final selected = chip('Selected only'.tr, selectedOnly, onSelectedOnly);
    Widget filters({required bool expand}) {
      final fit = expand ? FlexFit.tight : FlexFit.loose;
      return Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(flex: 6, fit: fit, child: system),
          const SizedBox(width: 8),
          Flexible(flex: 5, fit: fit, child: selected),
        ],
      );
    }

    final searchField = search;
    if (searchField == null) return filters(expand: true);
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final inlineWidth = 560 + 300 * (scale - 1).clamp(0, double.infinity);
        final inline = constraints.maxWidth >= inlineWidth;
        return Flex(
          direction: inline ? Axis.horizontal : Axis.vertical,
          children: [
            Flexible(
              flex: inline ? 1 : 0,
              fit: inline ? FlexFit.tight : FlexFit.loose,
              child: searchField,
            ),
            SizedBox(width: inline ? 12 : 0, height: inline ? 0 : 10),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: inline ? constraints.maxWidth * 0.55 : double.infinity,
              ),
              child: filters(expand: !inline),
            ),
          ],
        );
      },
    );
  }

  static Color _readableText(Color preferred, Color background) {
    final luminance = background.computeLuminance();
    final textLuminance =
        Color.alphaBlend(preferred, background).computeLuminance();
    final contrast = textLuminance > luminance
        ? (textLuminance + 0.05) / (luminance + 0.05)
        : (luminance + 0.05) / (textLuminance + 0.05);
    if (contrast >= 4.5) return preferred;
    return luminance > 0.179 ? Colors.black : Colors.white;
  }
}

class _AppIcon extends StatefulWidget {
  const _AppIcon({required this.app, required this.controller});

  final AndroidAppInfo app;
  final AppRoutingController controller;

  @override
  State<_AppIcon> createState() => _AppIconState();
}

class _AppIconState extends State<_AppIcon> {
  late ValueListenable<Uint8List?> _icon;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant _AppIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.app.packageName != widget.app.packageName ||
        oldWidget.controller != widget.controller) {
      _bind();
    }
  }

  void _bind() {
    _icon = widget.controller.iconListenableFor(widget.app.packageName);
    unawaited(widget.controller.loadIcon(widget.app.packageName));
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      height: 44,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: ValueListenableBuilder<Uint8List?>(
          valueListenable: _icon,
          builder: (context, bytes, _) {
            if (bytes == null) {
              return Icon(
                Icons.android_rounded,
                color: OrexPalette.of(context).accent,
              );
            }
            return ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                cacheWidth: 96,
                cacheHeight: 96,
                errorBuilder: (_, __, ___) => Icon(
                  Icons.android_rounded,
                  color: OrexPalette.of(context).accent,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _UnsupportedAppsScreen extends StatelessWidget {
  const _UnsupportedAppsScreen();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SettingsPageHeader(
          title: 'Apps'.tr,
          subtitle: 'Per-app split tunneling is available on Android'.tr,
          icon: Icons.apps_rounded,
        ),
        SizedBox(height: 22),
        GlassPanel(
          borderRadius: 22,
          padding: EdgeInsets.all(24),
          child: Text(
            'On Windows, per-process routing will require a separate Windows-native backend. This page currently manages the Android VPN.'.tr,
          ),
        ),
      ],
    );
  }
}

IconData _modeIcon(AppRoutingMode mode) => switch (mode) {
      AppRoutingMode.all => Icons.all_inclusive_rounded,
      AppRoutingMode.excludeSelected => Icons.remove_circle_outline_rounded,
      AppRoutingMode.onlySelected => Icons.filter_alt_rounded,
    };
