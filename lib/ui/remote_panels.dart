import 'package:flutter/material.dart';

import '../services/google_tv_protocol.dart';
import 'haptics.dart';

/// An accessible control with one light haptic per activation.
class RemoteButton extends StatelessWidget {
  const RemoteButton({
    required this.label,
    required this.onPressed,
    required this.child,
    this.onLongPress,
    this.color,
    this.ink,
    this.radius = 20,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final Widget child;
  final Color? color;
  final Color? ink;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final callback = onPressed;
    final secondary = onLongPress;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: FilledButton(
          onPressed: callback == null
              ? null
              : () {
                  Haptics.tap();
                  callback();
                },
          onLongPress: secondary == null
              ? null
              : () {
                  Haptics.tap();
                  secondary();
                },
          style: FilledButton.styleFrom(
            enableFeedback: false,
            backgroundColor: color ?? scheme.surface,
            foregroundColor: ink ?? scheme.onSurface,
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
            ),
          ),
          child: ExcludeSemantics(child: child),
        ),
      ),
    );
  }
}

class RemoteButtonsPanel extends StatelessWidget {
  const RemoteButtonsPanel({
    required this.onKey,
    required this.onKeyboard,
    required this.onVoice,
    required this.voiceListening,
    required this.keyboardActive,
    super.key,
  });

  final ValueChanged<RemoteKey> onKey;
  final VoidCallback onKeyboard;
  final VoidCallback? onVoice;
  final bool voiceListening;
  final bool keyboardActive;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget keyButton(String label, IconData icon, RemoteKey command,
        {Key? key, Color? ink}) {
      return RemoteButton(
        key: key,
        label: label,
        onPressed: () => onKey(command),
        ink: ink,
        child: Icon(icon, size: 22),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = constraints.maxHeight >= 520 ? 22.0 : 12.0;
        final padSize = (constraints.maxHeight - 252 - gap * 2)
            .clamp(176.0, 272.0)
            .clamp(0.0, constraints.maxWidth)
            .toDouble();
        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            children: [
              _KeyRow(children: [
                keyButton(
                    'Power', Icons.power_settings_new_rounded, RemoteKey.power,
                    key: const Key('remote-power'), ink: colors.error),
                keyButton('TV input', Icons.input_rounded, RemoteKey.tvInput,
                    key: const Key('tv-av')),
                keyButton('Home', Icons.home_rounded, RemoteKey.home),
                keyButton('Menu', Icons.menu_rounded, RemoteKey.menu,
                    key: const Key('remote-menu')),
              ]),
              SizedBox(height: gap),
              _DirectionDial(size: padSize, onKey: onKey),
              SizedBox(height: gap),
              SizedBox(
                height: 172,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _Rocker(
                        label: 'Vol',
                        increase: keyButton(
                            'Volume up', Icons.add_rounded, RemoteKey.volumeUp,
                            key: const Key('vol-up')),
                        decrease: keyButton('Volume down', Icons.remove_rounded,
                            RemoteKey.volumeDown,
                            key: const Key('vol-down')),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: Column(
                        children: [
                          _KeyRow(children: [
                            keyButton(
                                'Info', Icons.info_outline, RemoteKey.info),
                            keyButton('TV settings', Icons.settings_outlined,
                                RemoteKey.settings),
                          ]),
                          const SizedBox(height: 8),
                          _KeyRow(children: [
                            keyButton('Mute', Icons.volume_off_rounded,
                                RemoteKey.mute,
                                key: const Key('remote-mute')),
                            RemoteButton(
                              key: const Key('remote-voice'),
                              label: voiceListening
                                  ? 'Stop voice search'
                                  : 'Voice search',
                              onPressed: onVoice,
                              ink: voiceListening ? colors.error : null,
                              child: Icon(voiceListening
                                  ? Icons.mic_rounded
                                  : Icons.mic_none_rounded),
                            ),
                          ]),
                          const SizedBox(height: 8),
                          _KeyRow(children: [
                            keyButton(
                                'Back', Icons.undo_rounded, RemoteKey.back),
                            RemoteButton(
                              label: 'Exit',
                              onPressed: () => onKey(RemoteKey.exit),
                              child: const Text('Exit'),
                            ),
                          ]),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Rocker(
                        label: 'Ch',
                        increase: keyButton(
                            'Channel up',
                            Icons.keyboard_arrow_up_rounded,
                            RemoteKey.channelUp,
                            key: const Key('channel-up')),
                        decrease: keyButton(
                            'Channel down',
                            Icons.keyboard_arrow_down_rounded,
                            RemoteKey.channelDown,
                            key: const Key('channel-down')),
                      ),
                    ),
                  ],
                ),
              ),
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: () {
                    Haptics.tap();
                    onKeyboard();
                  },
                  style: TextButton.styleFrom(enableFeedback: false),
                  icon: Icon(keyboardActive
                      ? Icons.keyboard_alt
                      : Icons.keyboard_outlined),
                  label: const Text('Phone keyboard'),
                ),
              ),
            ],
          ),
        );
      },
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
      (
        'Up',
        'dpad-up',
        Alignment.topCenter,
        Icons.arrow_drop_up,
        RemoteKey.dpadUp
      ),
      (
        'Left',
        'dpad-left',
        Alignment.centerLeft,
        Icons.arrow_left,
        RemoteKey.dpadLeft
      ),
      (
        'Right',
        'dpad-right',
        Alignment.centerRight,
        Icons.arrow_right,
        RemoteKey.dpadRight
      ),
      (
        'Down',
        'dpad-down',
        Alignment.bottomCenter,
        Icons.arrow_drop_down,
        RemoteKey.dpadDown
      ),
    ];
    final target = (size * 0.31).clamp(44.0, 66.0).toDouble();
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.surface,
        border: Border.all(color: colors.outlineVariant),
      ),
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
                  color: Colors.transparent,
                  radius: target / 2,
                  child: Icon(icon, size: 28),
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
                radius: size / 2,
                child: const Text('OK',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        ],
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
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: increase),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, style: Theme.of(context).textTheme.labelLarge),
            ),
          ),
          Expanded(child: decrease),
        ],
      ),
    );
  }
}

class RemoteKeypadPanel extends StatelessWidget {
  const RemoteKeypadPanel({required this.onKey, super.key});

  final ValueChanged<RemoteKey> onKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    const colors = [
      ('A', 'Red', RemoteKey.programRed, Color(0xFFAD244E)),
      ('B', 'Yellow', RemoteKey.programYellow, Color(0xFFFFC55E)),
      ('C', 'Green', RemoteKey.programGreen, Color(0xFF267449)),
      ('D', 'Blue', RemoteKey.programBlue, Color(0xFF2360BA)),
    ];
    const rows = [
      [
        ('1', '', RemoteKey.digit1),
        ('2', 'ABC', RemoteKey.digit2),
        ('3', 'DEF', RemoteKey.digit3)
      ],
      [
        ('4', 'GHI', RemoteKey.digit4),
        ('5', 'JKL', RemoteKey.digit5),
        ('6', 'MNO', RemoteKey.digit6)
      ],
      [
        ('7', 'PQRS', RemoteKey.digit7),
        ('8', 'TUV', RemoteKey.digit8),
        ('9', 'WXYZ', RemoteKey.digit9)
      ],
      [
        ('TTX', '', RemoteKey.teletext),
        ('0', '', RemoteKey.digit0),
        ('PRE-CH', '', RemoteKey.lastChannel)
      ],
    ];
    const media = [
      (
        'Rewind',
        Icons.fast_rewind_rounded,
        RemoteKey.mediaRewind,
        RemoteKey.mediaPrevious,
        'media-previous'
      ),
      ('Stop', Icons.stop_rounded, RemoteKey.mediaStop, null, 'media-stop'),
      (
        'Play or pause',
        Icons.play_arrow_rounded,
        RemoteKey.playPause,
        null,
        'media-play-pause'
      ),
      (
        'Fast forward',
        Icons.fast_forward_rounded,
        RemoteKey.mediaFastForward,
        RemoteKey.mediaNext,
        'media-next'
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final rowHeight =
            ((constraints.maxHeight - 168) / 4).clamp(52.0, 74.0).toDouble();
        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            children: [
              _KeyRow(children: [
                for (final (letter, name, command, color) in colors)
                  RemoteButton(
                    label: '$letter · $name',
                    onPressed: () => onKey(command),
                    color: color,
                    ink: letter == 'B' ? const Color(0xFF311F00) : Colors.white,
                    child: Text(letter,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
              ]),
              const SizedBox(height: 20),
              for (final row in rows) ...[
                _KeyRow(height: rowHeight, children: [
                  for (final (number, letters, command) in row)
                    RemoteButton(
                      label: switch (command) {
                        RemoteKey.teletext => 'Teletext',
                        RemoteKey.lastChannel => 'Previous channel',
                        _ => number,
                      },
                      onPressed: () => onKey(command),
                      color:
                          dark ? theme.colorScheme.surfaceContainerHigh : null,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(number,
                                style: TextStyle(
                                    fontSize: number.length == 1 ? 23 : 14)),
                            if (letters.isNotEmpty)
                              Text(letters,
                                  style: TextStyle(
                                    fontSize: 10,
                                    letterSpacing: 1,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  )),
                          ],
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 10),
              _KeyRow(children: [
                for (final (label, icon, command, hold, id) in media)
                  RemoteButton(
                    key: Key(id),
                    label: hold == null
                        ? label
                        : '$label · Hold for ${hold == RemoteKey.mediaPrevious ? 'previous' : 'next'}',
                    onPressed: () => onKey(command),
                    onLongPress: hold == null ? null : () => onKey(hold),
                    child: Icon(icon, size: 22),
                  ),
              ]),
            ],
          ),
        );
      },
    );
  }
}

class _KeyRow extends StatelessWidget {
  const _KeyRow({required this.children, this.height = 52});

  final List<Widget> children;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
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
