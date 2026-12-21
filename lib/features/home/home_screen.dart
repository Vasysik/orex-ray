import 'package:flutter/material.dart';

import '../../core/egress/egress_identity.dart';
import '../../core/tunnel/tunnel_models.dart';
import '../../shared/theme/connection_visual_status.dart';
import '../../shared/theme/glass.dart';
import '../../shared/theme/orex_theme.dart';
import '../../shared/theme/orex_palette.dart';
import '../../shared/widgets/address_privacy.dart';
import '../../shared/widgets/egress_avatar.dart';
import '../../shared/widgets/orex_modal_sheet_surface.dart';
import '../../shared/widgets/orex_proxy_copy.dart';
import '../../shared/widgets/responsive_breakpoints.dart';
import '../../shared/widgets/responsive_motion.dart';
import '../../shared/widgets/squirrel_mascot.dart';
import '../../shared/widgets/status_pill.dart';
import 'tunnel_controller.dart';
import '../../shared/l10n/orex_l10n.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.tunnel,
    this.onOpenProfiles,
    this.active = true,
  });

  final TunnelController tunnel;
  final VoidCallback? onOpenProfiles;
  final bool active;

  @override
  Widget build(BuildContext context) {
    if (!active) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: tunnel,
      builder: (context, _) {
        final snapshot = tunnel.snapshot;
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= OrexBreakpoints.homeSplitCards;
            final responsiveBody = wide
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Match the connection card's bottom edge to the
                      // second right-hand card, regardless of their content.
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              flex: 5,
                              child: _ConnectionHero(
                                tunnel: tunnel,
                                snapshot: snapshot,
                                onTap: tunnel.toggle,
                                showStatusText: true,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 4,
                              child: _QuickInfo(
                                tunnel: tunnel,
                                snapshot: snapshot,
                                onOpenProfiles: onOpenProfiles,
                                stretchProxyCard: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _TrafficCard(tunnel: tunnel, snapshot: snapshot),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ConnectionHero(
                        tunnel: tunnel,
                        snapshot: snapshot,
                        onTap: tunnel.toggle,
                        showStatusText: false,
                      ),
                      const SizedBox(height: 12),
                      _MobileStatusCard(tunnel: tunnel, snapshot: snapshot),
                      const SizedBox(height: 16),
                      _QuickInfo(
                        tunnel: tunnel,
                        snapshot: snapshot,
                        onOpenProfiles: onOpenProfiles,
                      ),
                    ],
                  );

            return SingleChildScrollView(
              child: AnimatedPadding(
                duration: OrexMotion.duration(context),
                curve: OrexMotion.curve,
                padding: EdgeInsets.all(wide ? 24 : 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Header(
                      tunnel: tunnel,
                      snapshot: snapshot,
                    ),
                    const SizedBox(height: 20),
                    if (snapshot.errorMessage != null) ...[
                      _ErrorCard(message: context.privateLabel(snapshot.errorMessage!)),
                      const SizedBox(height: 16),
                    ],
                    _ModeSelector(tunnel: tunnel),
                    const SizedBox(height: 16),
                    AnimatedSize(
                      duration: OrexMotion.duration(context),
                      curve: OrexMotion.curve,
                      alignment: Alignment.topCenter,
                      child: OrexResponsiveReveal(
                        layoutKey: wide ? 'home-wide' : 'home-compact',
                        alignment: Alignment.topCenter,
                        child: responsiveBody,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.tunnel,
    required this.snapshot,
  });

  final TunnelController tunnel;
  final TunnelSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final brand = Row(
      children: [
        const SquirrelMascot(size: 50, compact: true),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('OrexRay', style: Theme.of(context).textTheme.headlineSmall),
              Text(
                'An Xray client with Orex character'.tr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );

    final pingStatus = snapshot.isConnected
        ? tunnel.effectivePingStatusFor(snapshot.profile)
        : PingStatus.unknown;
    final visualStatus = ConnectionVisualStatus.fromSnapshot(
      snapshot,
      pingStatus,
      palette: OrexPalette.of(context),
    );
    final label = visualStatus.label;

    double textWidth(String value, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      return painter.width;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final titleWidth = textWidth(
          'OrexRay',
          Theme.of(context).textTheme.headlineSmall,
        );
        final subtitleWidth = textWidth(
          'An Xray client with Orex character'.tr,
          Theme.of(context).textTheme.bodySmall,
        );
        final brandTextWidth =
            titleWidth > subtitleWidth ? titleWidth : subtitleWidth;
        final brandNaturalWidth = 50 + 14 + brandTextWidth;
        final pillTextWidth = textWidth(
          label,
          Theme.of(context).textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        );
        // StatusPill: 24 px horizontal padding + 7 px dot + 8 px gap,
        // plus a tiny allowance for the border/rounding. Hide it only when
        // the brand and the actual current label cannot coexist naturally.
        final pillNaturalWidth = 24 + 7 + 8 + pillTextWidth + 2;
        final fitsStatus = constraints.maxWidth >=
            brandNaturalWidth + 16 + pillNaturalWidth;

        final content = fitsStatus
            ? Row(
                children: [
                  Expanded(child: brand),
                  const SizedBox(width: 16),
                  StatusPill(
                    label: label,
                    color: visualStatus.color,
                  ),
                ],
              )
            : brand;
        return AnimatedSize(
          duration: OrexMotion.duration(context, OrexMotion.compact),
          curve: OrexMotion.curve,
          alignment: AlignmentDirectional.centerStart,
          child: OrexResponsiveReveal(
            layoutKey: fitsStatus ? 'header-status' : 'header-brand',
            alignment: AlignmentDirectional.centerStart,
            child: content,
          ),
        );
      },
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      staticBackdrop: Theme.of(context).platform == TargetPlatform.android,
      borderRadius: 20,
      tint: OrexPalette.of(context).danger,
      opacity: 0.14,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, color: OrexPalette.of(context).danger),
          const SizedBox(width: 12),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}

class _ModeSelector extends StatelessWidget {
  const _ModeSelector({required this.tunnel});

  final TunnelController tunnel;

  @override
  Widget build(BuildContext context) {
    final modes = tunnel.supportedModes.toList(growable: false);
    if (modes.length < 2) return const SizedBox.shrink();
    final description = tunnel.mode.description;

    return GlassPanel(
      staticBackdrop: Theme.of(context).platform == TargetPlatform.android,
      borderRadius: 22,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 10),
            child: Row(
              children: [
                Icon(Icons.route_rounded,
                    size: 19, color: OrexPalette.of(context).accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'How to route traffic'.tr,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                if (!tunnel.canChangeMode)
                  Text('Disconnect first'.tr,
                      style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<ConnectionMode>(
              segments: [
                for (final mode in modes)
                  ButtonSegment<ConnectionMode>(
                    value: mode,
                    icon: Icon(
                      _modeIcon(mode),
                      color: tunnel.mode == mode
                          ? OrexPalette.of(context).accent
                          : null,
                      size: 20,
                    ),
                    label: Text(mode.shortTitle),
                    tooltip: mode.description,
                  ),
              ],
              selected: {tunnel.mode},
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                minimumSize: const WidgetStatePropertyAll(Size(0, 42)),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                ),
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  final color = Theme.of(context).colorScheme.onSurface;
                  return states.contains(WidgetState.disabled)
                      ? color.withValues(alpha: 0.48)
                      : color;
                }),
                textStyle: WidgetStateProperty.resolveWith((states) {
                  return Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: states.contains(WidgetState.selected)
                            ? FontWeight.w700
                            : FontWeight.w500,
                      );
                }),
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return OrexPalette.of(context)
                        .accent
                        .withValues(alpha: 0.24);
                  }
                  return Theme.of(context)
                      .colorScheme
                      .surface
                      .withValues(alpha: 0.28);
                }),
                side: WidgetStatePropertyAll(
                  BorderSide(color: Colors.transparent),
                ),
              ),
              onSelectionChanged: tunnel.canChangeMode
                  ? (selection) => tunnel.setMode(selection.first)
                  : null,
              showSelectedIcon: false,
              multiSelectionEnabled: false,
            ),
          ),
          const SizedBox(height: 9),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Tooltip(
              message: description,
              excludeFromSemantics: true,
              child: Text(
                description,
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionHero extends StatelessWidget {
  const _ConnectionHero({
    required this.tunnel,
    required this.snapshot,
    required this.onTap,
    required this.showStatusText,
  });

  final TunnelController tunnel;
  final TunnelSnapshot snapshot;
  final Future<void> Function() onTap;
  final bool showStatusText;

  @override
  Widget build(BuildContext context) {
    final profile = snapshot.profile;
    final active = snapshot.isConnected;
    final hasProfile = profile != null;
    final pingStatus = active
        ? tunnel.effectivePingStatusFor(profile)
        : PingStatus.unknown;
    final routeFailed = ConnectionVisualStatus.isRouteFailed(pingStatus);
    final statusMessage = !showStatusText && active
        ? routeFailed
            ? 'Connection error'.tr
            : pingStatus != PingStatus.success
                ? 'Checking the route…'.tr
                : snapshot.message
        : snapshot.message;
    final showingProfileName = statusMessage == null && hasProfile;
    final secondaryText = statusMessage ??
        (hasProfile
            ? 'Ready to connect {}'.trf([profile.name])
            : 'Add a profile first'.tr);

    return GlassPanel(
      staticBackdrop: Theme.of(context).platform == TargetPlatform.android,
      borderRadius: 28,
      isolateContentRepaints: !showStatusText,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: Column(
        mainAxisAlignment: showStatusText
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          if (showStatusText) ...[
            Text(
              routeFailed
                  ? 'Connection error'.tr
                  : snapshot.status == TunnelStatus.connected &&
                          pingStatus != PingStatus.success
                      ? 'Checking the route…'.tr
                      : _statusTitle(snapshot.status),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
          ],
          Text(
            context.privateLabel(secondaryText),
            maxLines: showingProfileName ? 1 : null,
            overflow: showingProfileName ? TextOverflow.ellipsis : null,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 28),
          _ConnectButton(
            snapshot: snapshot,
            pingStatus: pingStatus,
            enabled: hasProfile || snapshot.isConnected,
            onTap: onTap,
          ),
          const SizedBox(height: 24),
          Text(
            active
                ? _formatDuration(snapshot.stats.duration)
                : hasProfile
                    ? (profile.isBalancer ? profile.endpoint : context.privateAddress(profile.endpoint))
                    : 'The squirrel has no route yet'.tr,
            maxLines: !active && hasProfile ? 1 : null,
            overflow: !active && hasProfile ? TextOverflow.ellipsis : null,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      ),
    );
  }
}

class _ConnectButton extends StatelessWidget {
  const _ConnectButton({
    required this.snapshot,
    required this.pingStatus,
    required this.enabled,
    required this.onTap,
  });

  final TunnelSnapshot snapshot;
  final PingStatus pingStatus;
  final bool enabled;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    final active = snapshot.isConnected;
    final connecting = snapshot.status == TunnelStatus.connecting;
    final disconnecting = snapshot.status == TunnelStatus.disconnecting;
    final busy = connecting || disconnecting;
    final canTap = enabled && !disconnecting;
    final routeFailed = active && ConnectionVisualStatus.isRouteFailed(pingStatus);
    final pingConfirmed = active && pingStatus == PingStatus.success;
    final healthConfirmed = routeFailed || pingConfirmed;
    final palette = OrexPalette.of(context);
    final glowColor = ConnectionVisualStatus.fromSnapshot(
      snapshot,
      pingStatus,
      palette: palette,
    ).color;
    final classic = palette.accent == OrexColors.copper &&
        palette.secondary == OrexColors.ochre;
    final buttonInk = classic ? OrexColors.cream : palette.text;
    return Semantics(
      button: true,
      enabled: canTap,
      label: connecting
          ? 'Cancel OrexRay connection'.tr
          : active
              ? routeFailed
                  ? 'Disconnect OrexRay, route is unresponsive'.tr
                  : 'Disconnect OrexRay'.tr
              : disconnecting
                  ? 'OrexRay is disconnecting'.tr
                  : 'Connect OrexRay'.tr,
      child: MouseRegion(
        cursor: canTap ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: canTap ? () => onTap() : null,
          child: AnimatedOpacity(
          duration: const Duration(milliseconds: 220),
          opacity: enabled ? 1 : 0.45,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            width: 178,
            height: 178,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: Theme.of(context).extension<OrexPalette>() == null ||
                      (OrexPalette.of(context).accent == OrexColors.copper &&
                       OrexPalette.of(context).secondary == OrexColors.ochre)
                  ? OrexColors.copperGradient
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        OrexPalette.of(context).accent,
                        OrexPalette.of(context).secondary,
                      ],
                    ),
              border: Border.all(
                // Timeout deliberately keeps the exact same cream ring and
                // geometry as a healthy connection. Only the ambient glow
                // changes hue, so red reads as a state rather than a second
                // button design.
                color: buttonInk.withValues(
                  alpha: healthConfirmed
                      ? 0.65
                      : active
                          ? 0.48
                          : 0.28,
                ),
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: glowColor.withValues(
                    alpha: routeFailed
                        ? 0.48
                        : pingConfirmed
                            ? 0.32
                            : 0.22,
                  ),
                  blurRadius: routeFailed
                      ? 58
                      : healthConfirmed
                          ? 52
                          : 30,
                  spreadRadius: routeFailed
                      ? 6
                      : healthConfirmed
                          ? 4
                          : 0,
                ),
              ],
            ),
            child: Center(
              child: busy
                  ? SizedBox(
                      width: 42,
                      height: 42,
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        color: buttonInk,
                      ),
                    )
                  : Icon(
                      active
                          ? Icons.power_settings_new_rounded
                          : Icons.power_rounded,
                      color: buttonInk,
                      size: 68,
                    ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}

class _MobileStatusCard extends StatelessWidget {
  const _MobileStatusCard({required this.tunnel, required this.snapshot});

  final TunnelController tunnel;
  final TunnelSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final pingLabel = _pingLabel(tunnel, snapshot.profile);
    return GlassPanel(
      staticBackdrop: Theme.of(context).platform == TargetPlatform.android,
      borderRadius: 24,
      isolateContentRepaints: true,
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _CompactMetric(
                  icon: Icons.south_rounded,
                  label: 'Download'.tr,
                  value: _speed(snapshot.stats.downloadBytesPerSecond),
                ),
              ),
              const SizedBox(height: 48, child: VerticalDivider()),
              Expanded(
                child: _CompactMetric(
                  icon: Icons.north_rounded,
                  label: 'Upload'.tr,
                  value: _speed(snapshot.stats.uploadBytesPerSecond),
                ),
              ),
              const SizedBox(height: 48, child: VerticalDivider()),
              Expanded(
                child: _CompactMetric(
                  icon: Icons.network_ping_rounded,
                  label: 'Ping'.tr,
                  value: pingLabel,
                  busy: tunnel.refreshingLatency,
                  onTap: snapshot.profile == null
                      ? null
                      : tunnel.refreshSelectedLatency,
                ),
              ),
            ],
          ),
          const Divider(height: 26),
          _MobileTrafficRow(
            value: '${_bytes(snapshot.stats.downloadBytes)} ↓ · '
                '${_bytes(snapshot.stats.uploadBytes)} ↑',
          ),
        ],
      ),
    );
  }
}

class _MobileTrafficRow extends StatelessWidget {
  const _MobileTrafficRow({required this.value});

  final String value;

  @override
  Widget build(BuildContext context) {
    final labelStyle = Theme.of(context).textTheme.bodySmall;
    final valueStyle = Theme.of(context).textTheme.titleSmall;
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);

    double measure(String text, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      return painter.width;
    }

    final labelWidth = 24 + 10 + measure('Traffic'.tr, labelStyle);
    final valueWidth = measure(value, valueStyle);
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.data_usage_rounded, color: OrexPalette.of(context).accent),
        const SizedBox(width: 10),
        Text('Traffic'.tr, style: labelStyle),
      ],
    );

    return SizedBox(
      height: 24,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Prefer true card-centered traffic data. If centering would collide
          // with the unchanged left label, fall back to the old right side.
          final centeredLeft = (constraints.maxWidth - valueWidth) / 2;
          // Keep a comfortable visual gap from the unchanged left label.
          // Once a centered value would come closer than this, move the value
          // to the right edge instead of letting the row look cramped.
          const minimumLabelGap = 64.0;
          final canCenter = centeredLeft >= labelWidth + minimumLabelGap;
          final content = canCenter
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: label,
                    ),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: valueStyle,
                    ),
                  ],
                )
              : Row(
                  children: [
                    label,
                    const SizedBox(width: 64),
                    Expanded(
                      child: Text(
                        value,
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: valueStyle,
                      ),
                    ),
                  ],
                );
          return OrexResponsiveReveal(
            layoutKey: canCenter ? 'traffic-centered' : 'traffic-trailing',
            alignment: Alignment.center,
            child: content,
          );
        },
      ),
    );
  }
}

class _CompactMetric extends StatelessWidget {
  const _CompactMetric({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final Future<void> Function()? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Column(
        children: [
          Icon(icon, color: OrexPalette.of(context).accent, size: 20),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      mouseCursor: busy ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onTap: busy ? null : () => onTap!(),
      child: child,
    );
  }
}

class _QuickInfo extends StatelessWidget {
  const _QuickInfo({
    required this.tunnel,
    required this.snapshot,
    required this.onOpenProfiles,
    this.stretchProxyCard = false,
  });

  final TunnelController tunnel;
  final TunnelSnapshot snapshot;
  final VoidCallback? onOpenProfiles;
  final bool stretchProxyCard;

  @override
  Widget build(BuildContext context) {
    final profile = snapshot.profile;
    final pingLabel = _pingLabel(tunnel, profile);
    final activeBalancerMember = tunnel.activeBalancerMemberName(profile);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassPanel(
          staticBackdrop: Theme.of(context).platform == TargetPlatform.android,
          borderRadius: 24,
          isolateContentRepaints: !stretchProxyCard,
          padding: const EdgeInsets.all(20),
          child: profile == null
              ? _NoProfileCard(onOpenProfiles: onOpenProfiles)
              : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      mouseCursor:
                          tunnel.canChangeTarget && tunnel.targets.length > 1
                              ? SystemMouseCursors.click
                              : SystemMouseCursors.basic,
                      onTap:
                          tunnel.canChangeTarget && tunnel.targets.length > 1
                              ? () => _showTargetPicker(context)
                              : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            EgressAvatar(
                              identity: tunnel.egressIdentityFor(profile.id),
                              fallbackIcon: profile.isBalancer
                                  ? Icons.hub_rounded
                                  : Icons.public_rounded,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          context.privateLabel(profile.name),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                      ),
                                      if (tunnel.targets.length > 1)
                                        const Icon(Icons
                                            .keyboard_arrow_down_rounded),
                                    ],
                                  ),
                                  Text(
                                    snapshot.isConnected &&
                                            profile.isBalancer &&
                                            activeBalancerMember != null
                                        ? '${profile.endpoint} · ${context.privateLabel(activeBalancerMember)}'
                                        : (profile.isBalancer ? profile.endpoint : context.privateAddress(profile.endpoint)),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Divider(height: 1),
                  const SizedBox(height: 18),
                  _InfoRow(label: 'Protocol'.tr, value: profile.protocol),
                  const SizedBox(height: 12),
                  _InfoRow(label: 'Transport'.tr, value: profile.transportLabel),
                  const SizedBox(height: 12),
                  _InfoRow(
                    label: 'Latency'.tr,
                    value: pingLabel,
                  ),
                ],
              ),
        ),
        const SizedBox(height: 16),
        if (stretchProxyCard)
          Expanded(
            child: GlassPanel(
              staticBackdrop: Theme.of(context).platform == TargetPlatform.android,
              borderRadius: 24,
              padding: const EdgeInsets.all(20),
              child: _ProxyDetails(tunnel: tunnel),
            ),
          )
        else
          GlassPanel(
            staticBackdrop: Theme.of(context).platform == TargetPlatform.android,
            borderRadius: 24,
            padding: const EdgeInsets.all(20),
            child: _ProxyDetails(tunnel: tunnel),
          ),
      ],
    );
  }

  Future<void> _showTargetPicker(BuildContext context) async {
    final selectedId = snapshot.profile?.id;
    final targetsById = <String, TunnelTarget>{
      for (final target in tunnel.targets) target.id: target,
    };
    final groups = <_QuickTargetGroup>[
      for (final group in tunnel.profileGroups)
        _QuickTargetGroup(
          key: group.key,
          title: group.title,
          icon: group.isSubscription
              ? Icons.cloud_sync_outlined
              : Icons.folder_outlined,
          targets: [
            for (final id in group.profileIds)
              if (targetsById[id] case final target?) target,
          ],
        ),
    ]..removeWhere((group) => group.targets.isEmpty);

    final balancers = tunnel.targets
        .where((target) => target.isBalancer)
        .toList(growable: false);
    if (balancers.isNotEmpty) {
      groups.add(
        _QuickTargetGroup(
          key: 'balancers',
          title: 'Balancers'.tr,
          icon: Icons.hub_rounded,
          targets: balancers,
        ),
      );
    }
    if (groups.isEmpty) return;

    final simpleFlatPicker = groups.length == 1 &&
        groups.single.key == 'manual:ungrouped' &&
        balancers.isEmpty;

    _QuickTargetGroup? selectedGroup;
    for (final group in groups) {
      if (group.targets.any((target) => target.id == selectedId)) {
        selectedGroup = group;
        break;
      }
    }
    final expanded = <String>{selectedGroup?.key ?? groups.first.key};

    final id = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => OrexModalSheetSurface(
          child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
                ),
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                      child: Text(
                        'Quick profile switch'.tr,
                        style: Theme.of(sheetContext)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (simpleFlatPicker) ...[
                      const SizedBox(height: 8),
                      for (final target in groups.single.targets)
                        _QuickTargetTile(
                          target: target,
                          selected: selectedId == target.id,
                          latencyMs: tunnel.effectiveLatencyFor(target),
                          identity: tunnel.egressIdentityFor(target.id),
                          onTap: () => Navigator.of(sheetContext).pop(target.id),
                        ),
                    ] else ...[
                      if (selectedGroup != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                          child: Text(
                            'Current group: {}'.trf([sheetContext.privateLabel(selectedGroup.title)]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(sheetContext).textTheme.bodySmall,
                          ),
                        )
                      else
                        const SizedBox(height: 8),
                      for (final group in groups) ...[
                        ListTile(
                          dense: true,
                          leading: Icon(group.icon, color: OrexPalette.of(context).accent),
                          title: Text(
                            sheetContext.privateLabel(group.title),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            OrexL10n.instance.plural(
                              group.targets.length,
                              'server',
                            ),
                          ),
                          trailing: Icon(
                            expanded.contains(group.key)
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                          ),
                          mouseCursor: SystemMouseCursors.click,
                          onTap: () => setSheetState(() {
                            if (!expanded.add(group.key)) {
                              expanded.remove(group.key);
                            }
                          }),
                        ),
                        if (expanded.contains(group.key))
                          for (final target in group.targets)
                            _QuickTargetTile(
                              target: target,
                              selected: selectedId == target.id,
                              latencyMs: tunnel.effectiveLatencyFor(target),
                              identity: tunnel.egressIdentityFor(target.id),
                              onTap: () =>
                                  Navigator.of(sheetContext).pop(target.id),
                            ),
                        if (group != groups.last) const Divider(height: 1),
                      ],
                    ],
                  ],
                ),
              ),
        ),
      ),
    );
    if (id != null) await tunnel.selectTarget(id);
  }
}

class _QuickTargetGroup {
  const _QuickTargetGroup({
    required this.key,
    required this.title,
    required this.icon,
    required this.targets,
  });

  final String key;
  final String title;
  final IconData icon;
  final List<TunnelTarget> targets;
}

class _QuickTargetTile extends StatelessWidget {
  const _QuickTargetTile({
    required this.target,
    required this.selected,
    required this.latencyMs,
    required this.identity,
    required this.onTap,
  });

  final TunnelTarget target;
  final bool selected;
  final int? latencyMs;
  final EgressIdentity? identity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 20, right: 8),
      leading: EgressAvatar(
        identity: identity,
        fallbackIcon: target.isBalancer ? Icons.hub_rounded : Icons.public_rounded,
        selected: selected,
        size: 38,
      ),
      title: Text(
        context.privateLabel(target.name),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${target.isBalancer ? target.endpoint : context.privateAddress(target.endpoint)} · ${latencyMs == null ? '- ms'.tr : '{} ms'.trf([latencyMs])}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: selected
          ? Icon(Icons.check_circle, color: OrexPalette.of(context).accent)
          : const Icon(Icons.chevron_right),
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
    );
  }
}

class _NoProfileCard extends StatelessWidget {
  const _NoProfileCard({required this.onOpenProfiles});

  final VoidCallback? onOpenProfiles;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SquirrelMascot(size: 70, compact: true),
        const SizedBox(height: 14),
        Text('No active profile'.tr,
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 5),
        Text(
          'Open the "Profiles" tab and import or create a profile'.tr,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (onOpenProfiles != null) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: onOpenProfiles,
            icon: const Icon(Icons.add_rounded),
            label: Text('Add profile'.tr),
          ),
        ],
      ],
    );
  }
}

class _TrafficCard extends StatelessWidget {
  const _TrafficCard({required this.tunnel, required this.snapshot});

  final TunnelController tunnel;
  final TunnelSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final pingLabel = _pingLabel(tunnel, snapshot.profile);
    return GlassPanel(
      staticBackdrop: Theme.of(context).platform == TargetPlatform.android,
      borderRadius: 24,
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Expanded(
            child: _Metric(
              icon: Icons.south_rounded,
              label: 'Download'.tr,
              value: _speed(snapshot.stats.downloadBytesPerSecond),
            ),
          ),
          const SizedBox(height: 54, child: VerticalDivider()),
          Expanded(
            child: _Metric(
              icon: Icons.north_rounded,
              label: 'Upload'.tr,
              value: _speed(snapshot.stats.uploadBytesPerSecond),
            ),
          ),
          const SizedBox(height: 54, child: VerticalDivider()),
          Expanded(
            child: _Metric(
              icon: Icons.data_usage_rounded,
              label: 'Traffic'.tr,
              value: '${_bytes(snapshot.stats.downloadBytes)} ↓ · '
                  '${_bytes(snapshot.stats.uploadBytes)} ↑',
            ),
          ),
          const SizedBox(height: 54, child: VerticalDivider()),
          Expanded(
            child: _Metric(
              icon: Icons.network_ping_rounded,
              label: 'Ping'.tr,
              value: pingLabel,
              busy: tunnel.refreshingLatency,
              onTap: snapshot.profile == null
                  ? null
                  : tunnel.refreshSelectedLatency,
            ),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final Future<void> Function()? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: OrexPalette.of(context).accent),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.bodySmall),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      mouseCursor: busy ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onTap: busy ? null : () => onTap!(),
      child: child,
    );
  }
}

/// Read-only shortcut for local inbound listeners.  The actual ports and
/// exposure policy are still configured on the Connection page.
class _ProxyDetails extends StatelessWidget {
  const _ProxyDetails({required this.tunnel});

  final TunnelController tunnel;

  @override
  Widget build(BuildContext context) {
    final available = tunnel.localProxyExpectedAvailable;
    final status = available
        ? 'Available'.tr
        : tunnel.localProxyDisabledInVpn
            ? 'Disabled in TUN'.tr
            : 'Inactive'.tr;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.settings_ethernet_rounded,
                size: 18, color: OrexPalette.of(context).accent),
            const SizedBox(width: 8),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Text('Local proxy'.tr, style: textTheme.titleSmall),
                  Text(
                    status,
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: available ? OrexPalette.of(context).success : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Keep both endpoints on a single line while resizing the window.
        // On very narrow cards, scroll horizontally instead of wrapping and
        // causing the card height to jump.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ProxyAddressChip(
                protocol: 'SOCKS5',
                port: tunnel.socksProxyPort,
                uriScheme: 'socks5',
                allowLan: tunnel.proxyAllowsLan,
              ),
              const SizedBox(width: 4),
              _ProxyAddressChip(
                protocol: 'HTTP',
                port: tunnel.httpProxyPort,
                uriScheme: 'http',
                allowLan: tunnel.proxyAllowsLan,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text('LAN access:'.tr, style: textTheme.bodySmall),
            Text(
              tunnel.proxyAllowsLan ? 'Allowed'.tr : 'Forbidden'.tr,
              style: textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ProxyAddressChip extends StatelessWidget {
  const _ProxyAddressChip({
    required this.protocol,
    required this.port,
    required this.uriScheme,
    required this.allowLan,
  });

  final String protocol;
  final int port;
  final String uriScheme;
  final bool allowLan;

  Future<void> _showAddressMenu(BuildContext context, Offset position) =>
      OrexProxyCopy.showAddressMenu(
        context,
        globalPosition: position,
        protocol: protocol,
        scheme: uriScheme,
        port: port,
        allowLan: allowLan,
      );

  @override
  Widget build(BuildContext context) {
    final address = '$uriScheme://127.0.0.1:$port';
    return Tooltip(
      message: 'Copy {}'.trf([context.privateAddress(address)]),
      child: Material(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => OrexProxyCopy.copy(
            context, protocol: protocol, address: address),
          onSecondaryTapUp: (details) =>
              _showAddressMenu(context, details.globalPosition),
          onLongPress: () {
            final box = context.findRenderObject() as RenderBox;
            _showAddressMenu(
              context, box.localToGlobal(box.size.center(Offset.zero)));
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$protocol :$port',
                    style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(width: 6),
                const Icon(Icons.copy_rounded, size: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // The labels keep their original left edge. A fixed label column moves
        // only the values left and gives protocol/transport/ping more room.
        SizedBox(
          width: 86,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.start,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ],
    );
  }
}

String _pingLabel(TunnelController tunnel, TunnelTarget? target) {
  final status = tunnel.effectivePingStatusFor(target);
  if (status != PingStatus.success) return '—';
  final ping = tunnel.effectiveLatencyFor(target);
  return ping == null ? '—' : '{} ms'.trf([ping]);
}

String _statusTitle(TunnelStatus status) => switch (status) {
      TunnelStatus.disconnected => 'Not connected'.tr,
      TunnelStatus.connecting => 'Connecting…'.tr,
      TunnelStatus.connected => 'OrexRay is running'.tr,
      TunnelStatus.disconnecting => 'Disconnecting…'.tr,
      TunnelStatus.error => 'Connection error'.tr,
    };

String _formatDuration(Duration value) {
  final hours = value.inHours.toString().padLeft(2, '0');
  final minutes = (value.inMinutes % 60).toString().padLeft(2, '0');
  final seconds = (value.inSeconds % 60).toString().padLeft(2, '0');
  return '$hours:$minutes:$seconds';
}

String _speed(int value) => '${_bytes(value)}${'/s'.tr}';

String _bytes(int value) {
  if (value < 1024) return '$value ${'B'.tr}';
  if (value < 1024 * 1024) {
    return '${(value / 1024).toStringAsFixed(1)} ${'KB'.tr}';
  }
  if (value < 1024 * 1024 * 1024) {
    return '${(value / (1024 * 1024)).toStringAsFixed(1)} ${'MB'.tr}';
  }
  return '${(value / (1024 * 1024 * 1024)).toStringAsFixed(2)} ${'GB'.tr}';
}

IconData _modeIcon(ConnectionMode mode) => switch (mode) {
      ConnectionMode.vpnTun => Icons.shield_rounded,
      ConnectionMode.systemProxy => Icons.desktop_windows_rounded,
      ConnectionMode.localProxy => Icons.code_rounded,
    };
