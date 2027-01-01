import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/google_tv_protocol.dart';
import 'tv_button.dart';
import 'remote_surface.dart';

// Keep existing controls and layouts on the same solid button implementation.
class RemoteButton extends TvButton {
  const RemoteButton({
    required super.label,
    required super.onPressed,
    required super.child,
    super.onLongPress,
    Color? color,
    super.ink,
    super.radius,
    super.circular,
    super.flat,
    super.status,
    super.key,
  }) : super(tint: color);
}

class RemoteButtonsPanel extends StatelessWidget {
  const RemoteButtonsPanel({
    required this.onKey,
    required this.onVoice,
    required this.voiceListening,
    required this.modeSelector,
    required this.shortcuts,
    super.key,
  });

  final ValueChanged<RemoteKey> onKey;
  final VoidCallback? onVoice;
  final bool voiceListening;
  final Widget modeSelector;
  final Widget shortcuts;

  @override
  Widget build(BuildContext context) {
    Widget command(String label, String icon, RemoteKey code, {Key? key}) =>
        RemoteButton(
          key: key,
          label: label,
          onPressed: () => onKey(code),
          circular: true,
          child: ControlIcon(icon, size: 21),
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final gap = constraints.maxHeight > 520 ? 18.0 : 12.0;
        final side = (width * 0.15).clamp(44.0, 58.0).toDouble();
        final middle = (width - 2 * side - 16).clamp(0.0, 250.0).toDouble();
        final dial = (constraints.maxHeight * 0.45)
            .clamp(164.0, 250.0)
            .clamp(0.0, middle)
            .toDouble();
        return ListView(
          key: const PageStorageKey('remote-buttons'),
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 14),
          children: [
            Padding(
              padding: EdgeInsets.symmetric(vertical: gap * 0.45),
              child: SizedBox(
                height: dial >= 116 ? dial : 116,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    SizedBox(
                      width: side,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          SizedBox.square(
                            dimension: side,
                            child: command(
                                'TV settings', 'settings', RemoteKey.settings),
                          ),
                          SizedBox.square(
                            dimension: side,
                            child: command('Exit', 'x', RemoteKey.exit),
                          ),
                        ],
                      ),
                    ),
                    _DirectionDial(size: dial, onKey: onKey),
                    SizedBox(
                      width: side,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          SizedBox.square(
                            dimension: side,
                            child: command(
                                'TV input', 'monitor-play', RemoteKey.tvInput,
                                key: const Key('tv-av')),
                          ),
                          SizedBox.square(
                            dimension: side,
                            child: command('TV menu', 'list', RemoteKey.menu,
                                key: const Key('remote-menu')),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: gap),
            modeSelector,
            SizedBox(height: gap),
            RemoteUtilityControls(
              onKey: onKey,
              onVoice: onVoice,
              voiceListening: voiceListening,
              showVoice: true,
            ),
            SizedBox(height: gap),
            _PlaybackKeys(onKey: onKey),
            const SizedBox(height: 12),
            shortcuts,
          ],
        );
      },
    );
  }
}

class RemoteUtilityControls extends StatelessWidget {
  const RemoteUtilityControls({
    required this.onKey,
    this.onVoice,
    this.voiceListening = false,
    this.showVoice = false,
    super.key,
  });

  final ValueChanged<RemoteKey> onKey;
  final VoidCallback? onVoice;
  final bool voiceListening;
  final bool showVoice;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    Widget command(
      String label,
      String icon,
      RemoteKey code, {
      Key? key,
      bool circular = true,
      bool flat = false,
    }) =>
        RemoteButton(
          key: key,
          label: label,
          onPressed: () => onKey(code),
          circular: circular,
          flat: flat,
          radius: 26,
          child: ControlIcon(icon, size: 21),
        );

    return Align(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 328),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side =
                (constraints.maxWidth * 0.175).clamp(44.0, 58.0).toDouble();
            return SizedBox(
              height: side * 2 + 10,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: side,
                    child: _Rocker(
                      label: 'VOL',
                      increase: command('Volume up', 'plus', RemoteKey.volumeUp,
                          key: const Key('vol-up'), flat: true),
                      decrease: command(
                          'Volume down', 'minus', RemoteKey.volumeDown,
                          key: const Key('vol-down'), flat: true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _KeyRow(diameter: side, children: [
                          command('Home', 'home', RemoteKey.home),
                          if (showVoice)
                            command('Info', 'info', RemoteKey.info)
                          else
                            command(
                                'Play or pause', 'play', RemoteKey.playPause),
                        ]),
                        const SizedBox(height: 10),
                        Expanded(
                          child: showVoice
                              ? _KeyRow(diameter: side, children: [
                                  command('Back', 'rotate-ccw', RemoteKey.back),
                                  RemoteButton(
                                    key: const Key('remote-voice'),
                                    label: voiceListening
                                        ? 'Stop voice search'
                                        : 'Voice search',
                                    onPressed: onVoice,
                                    circular: true,
                                    ink: voiceListening ? colors.error : null,
                                    child: const ControlIcon('mic', size: 21),
                                  ),
                                ])
                              : command('Back', 'rotate-ccw', RemoteKey.back,
                                  circular: false),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: side,
                    child: _Rocker(
                      label: 'CH',
                      increase: command(
                          'Channel up', 'chevron-up', RemoteKey.channelUp,
                          key: const Key('channel-up'), flat: true),
                      decrease: command(
                          'Channel down', 'chevron-down', RemoteKey.channelDown,
                          key: const Key('channel-down'), flat: true),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DirectionDial extends StatelessWidget {
  const _DirectionDial({required this.size, required this.onKey});

  final double size;
  final ValueChanged<RemoteKey> onKey;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const directions = [
      ('Up', 'dpad-up', Alignment.topCenter, 'chevron-up', RemoteKey.dpadUp),
      (
        'Left',
        'dpad-left',
        Alignment.centerLeft,
        'chevron-left',
        RemoteKey.dpadLeft
      ),
      (
        'Right',
        'dpad-right',
        Alignment.centerRight,
        'chevron-right',
        RemoteKey.dpadRight
      ),
      (
        'Down',
        'dpad-down',
        Alignment.bottomCenter,
        'chevron-down',
        RemoteKey.dpadDown
      ),
    ];
    final target = (size * 0.29).clamp(34.0, 64.0).toDouble();
    return SizedBox.square(
      dimension: size,
      child: RemoteSurface(
        radius: size * 0.5,
        padding: EdgeInsets.all(size >= 165 ? 7 : 2),
        child: Stack(
          children: [
            for (final (label, id, alignment, icon, command) in directions)
              Align(
                alignment: alignment,
                child: SizedBox.square(
                  dimension: target,
                  child: RemoteButton(
                    key: Key(id),
                    label: label,
                    onPressed: () => onKey(command),
                    flat: true,
                    circular: true,
                    child: ControlIcon(icon, size: 28),
                  ),
                ),
              ),
            Center(
              child: SizedBox.square(
                dimension: size * 0.34,
                child: RemoteButton(
                  key: const Key('dpad-ok'),
                  label: 'OK',
                  onPressed: () => onKey(RemoteKey.dpadCenter),
                  color: colors.primaryContainer,
                  ink: colors.onPrimaryContainer,
                  circular: true,
                  child: const Text('OK',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Rocker extends StatelessWidget {
  const _Rocker({
    required this.label,
    required this.increase,
    required this.decrease,
  });

  final String label;
  final Widget increase;
  final Widget decrease;

  @override
  Widget build(BuildContext context) {
    return RemoteSurface(
      radius: 30,
      padding: const EdgeInsets.all(3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: increase),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, style: Theme.of(context).textTheme.labelSmall),
            ),
          ),
          Expanded(child: decrease),
        ],
      ),
    );
  }
}

class _PlaybackKeys extends StatelessWidget {
  const _PlaybackKeys({required this.onKey});

  final ValueChanged<RemoteKey> onKey;

  @override
  Widget build(BuildContext context) {
    const media = [
      (
        'Rewind',
        'rewind',
        RemoteKey.mediaRewind,
        RemoteKey.mediaPrevious,
        'media-previous'
      ),
      ('Stop', 'stop-circle', RemoteKey.mediaStop, null, 'media-stop'),
      ('Play or pause', 'play', RemoteKey.playPause, null, 'media-play-pause'),
      (
        'Fast forward',
        'fast-forward',
        RemoteKey.mediaFastForward,
        RemoteKey.mediaNext,
        'media-next'
      ),
    ];
    return _KeyRow(children: [
      for (final (label, icon, command, hold, id) in media)
        RemoteButton(
          key: Key(id),
          label: hold == null
              ? label
              : '$label · Hold for ${hold == RemoteKey.mediaPrevious ? 'previous' : 'next'}',
          onPressed: () => onKey(command),
          onLongPress: hold == null ? null : () => onKey(hold),
          child: ControlIcon(icon, size: 22),
        ),
    ]);
  }
}

class _KeyRow extends StatelessWidget {
  const _KeyRow({required this.children, this.diameter});

  final List<Widget> children;
  final double? diameter;

  @override
  Widget build(BuildContext context) {
    final circleSize = diameter;
    if (circleSize != null) {
      return SizedBox(
        height: circleSize,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size =
                math.min(circleSize, constraints.maxWidth / children.length);
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final button in children)
                  SizedBox.square(dimension: size, child: button),
              ],
            );
          },
        ),
      );
    }
    return SizedBox(
      height: 52,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < children.length; index++) ...[
            if (index > 0) const SizedBox(width: 10),
            Expanded(child: children[index]),
          ],
        ],
      ),
    );
  }
}
