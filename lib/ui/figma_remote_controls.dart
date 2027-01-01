import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../services/google_tv_protocol.dart';
import 'tv_button.dart';

const figmaRemoteBackground = Color(0xFF131417);
const figmaRemoteInk = Color(0xFFF1F3F5);
const figmaRemoteSelected = Color(0xFFA8CBF7);

class FigmaRemoteIcon extends StatelessWidget {
  const FigmaRemoteIcon(this.asset, {this.color, super.key});

  final String asset;
  final Color? color;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'Taprol_Assets/figma_remote/$asset.svg',
        colorFilter:
            color == null ? null : ColorFilter.mode(color!, BlendMode.srcIn),
        excludeFromSemantics: true,
      );
}

class FigmaRemoteControls extends StatelessWidget {
  const FigmaRemoteControls({
    required this.header,
    required this.onKey,
    required this.onVoice,
    required this.voiceListening,
    required this.modeStrip,
    super.key,
  });

  final Widget header;
  final ValueChanged<RemoteKey> onKey;
  final VoidCallback? onVoice;
  final bool voiceListening;
  final Widget modeStrip;

  Widget _key(RemoteKey key, String label, Widget child,
          {String? id, RemoteKey? longPress}) =>
      TvButton(
        key: id == null ? null : Key(id),
        label: label,
        flat: true,
        onPressed: () => onKey(key),
        onLongPress: longPress == null ? null : () => onKey(longPress),
        child: child,
      );

  Widget _action(RemoteKey key, String label, String icon) => _key(
        key,
        label,
        Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FigmaRemoteIcon(icon),
            const SizedBox(height: 9),
            Text(label,
                style: const TextStyle(
                  color: figmaRemoteInk,
                  fontSize: 10,
                  height: 1.2,
                  fontWeight: FontWeight.w500,
                )),
            const SizedBox(height: 4),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final widthScale = math.min(constraints.maxWidth / 390, 1.0);
          final scale = math.min(
            widthScale,
            math.max(constraints.maxHeight / 720, widthScale * 0.76),
          );
          return SingleChildScrollView(
            child: Center(
              child: SizedBox(
                width: 390 * widthScale,
                height: math.max(constraints.maxHeight, 720 * scale),
                child: LayoutBuilder(
                  builder: (context, canvas) {
                    final center = canvas.maxWidth / 2;
                    Widget place(double x, double y, double w, double h,
                            Widget child) =>
                        Positioned(
                          left: center + (x - 195) * scale,
                          top: y * canvas.maxHeight / 720,
                          width: w * scale,
                          height: h * scale,
                          child: FittedBox(
                            child: SizedBox(width: w, height: h, child: child),
                          ),
                        );
                    return Stack(
                      children: [
                        Positioned(
                          left: 18 * widthScale,
                          right: 18 * widthScale,
                          top: 36 * canvas.maxHeight / 720,
                          child: header,
                        ),
                        place(
                            75,
                            222,
                            63,
                            48,
                            _key(RemoteKey.mediaPrevious, 'Previous',
                                const FigmaRemoteIcon('Previous'),
                                longPress: RemoteKey.mediaRewind)),
                        place(
                            167,
                            212,
                            70,
                            68,
                            _key(RemoteKey.playPause, 'Play or pause',
                                const FigmaRemoteIcon('PlayPause'))),
                        place(
                            263,
                            222,
                            63,
                            48,
                            _key(RemoteKey.mediaNext, 'Next',
                                const FigmaRemoteIcon('Next'),
                                longPress: RemoteKey.mediaFastForward)),
                        place(20, 311, 350, 226, _directionControls()),
                        place(7, 561, 81.5, 65,
                            _action(RemoteKey.home, 'Home', 'IconHome')),
                        place(
                          166.5,
                          565,
                          56,
                          46,
                          TvButton(
                            key: const Key('remote-voice'),
                            flat: true,
                            circular: true,
                            label:
                                voiceListening ? 'Stop assistant' : 'Assistant',
                            active: voiceListening,
                            onPressed: onVoice,
                            child: ClipOval(
                              child: Image.asset(
                                'Taprol_Assets/figma_remote/Image1.png',
                                width: 43,
                                height: 44,
                                cacheWidth: 192,
                                fit: BoxFit.cover,
                                excludeFromSemantics: true,
                              ),
                            ),
                          ),
                        ),
                        place(300, 561, 81.5, 65,
                            _action(RemoteKey.back, 'Back', 'IconBack')),
                        Positioned(
                          left: 16 * widthScale,
                          right: 16 * widthScale,
                          bottom: 4 * scale,
                          child: modeStrip,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
        },
      );

  Widget _directionControls() => Row(
        children: [
          _rocker(
            'VOL',
            _key(RemoteKey.volumeUp, 'Volume up',
                const FigmaRemoteIcon('IconPlus'),
                id: 'vol-up'),
            _key(RemoteKey.volumeDown, 'Volume down',
                const FigmaRemoteIcon('IconMinus'),
                id: 'vol-down'),
          ),
          const SizedBox(width: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(116),
            child: SizedBox(
              width: 222,
              height: 226,
              child: ColoredBox(
                color: const Color(0xFFF5F5F5),
                child: Stack(
                  children: [
                    for (final (x, y, angle, asset) in [
                      (36.5, 47.5, 0.719, 'Line1'),
                      (37.5, 145.5, -0.719, 'Line3'),
                      (148.5, 47.5, -0.719, 'Line3'),
                      (148.5, 145.5, 0.719, 'Line1'),
                    ])
                      Positioned(
                        left: x,
                        top: y,
                        width: 40,
                        height: 35,
                        child: Center(
                          child: Transform.rotate(
                            angle: angle,
                            child: OverflowBox(
                              maxWidth: 54,
                              child: FigmaRemoteIcon(asset),
                            ),
                          ),
                        ),
                      ),
                    _direction(84, 14, RemoteKey.dpadUp, 'Up', 'IconDown',
                        flip: true),
                    _direction(9, 85, RemoteKey.dpadLeft, 'Left', 'IconLeft'),
                    _direction(
                        159, 85, RemoteKey.dpadRight, 'Right', 'IconRight'),
                    _direction(84, 161, RemoteKey.dpadDown, 'Down', 'IconDown'),
                    Positioned(
                      left: 78,
                      top: 80,
                      width: 66,
                      height: 66,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          color: Color(0xFF161324),
                          shape: BoxShape.circle,
                        ),
                        child: _key(
                          RemoteKey.dpadCenter,
                          'OK',
                          const Text('OK',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              )),
                          id: 'dpad-ok',
                        ),
                      ),
                    ),
                    const Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0x44000000), Color(0x00000000)],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: [0, 0.025],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _rocker(
            'CH',
            _key(RemoteKey.channelUp, 'Channel up',
                const FigmaRemoteIcon('IconUp'),
                id: 'ch-up'),
            _key(RemoteKey.channelDown, 'Channel down',
                const FigmaRemoteIcon('ChannelRockerDecrease'),
                id: 'ch-down'),
          ),
        ],
      );

  Widget _direction(
          double x, double y, RemoteKey key, String label, String icon,
          {bool flip = false}) =>
      Positioned(
        left: x,
        top: y,
        width: 54,
        height: 56,
        child: _key(
          key,
          label,
          flip
              ? const RotatedBox(
                  quarterTurns: 2, child: FigmaRemoteIcon('IconDown'))
              : FigmaRemoteIcon(icon),
          id: 'dpad-${label.toLowerCase()}',
        ),
      );

  Widget _rocker(String label, Widget increase, Widget decrease) => Container(
        width: 56,
        height: 226,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: const Color(0xFF17191D),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            SizedBox(width: 44, height: 62, child: increase),
            Text(label,
                style: const TextStyle(
                  color: Color(0xFFB2BAC6),
                  fontSize: 12,
                  height: 1.16,
                  fontWeight: FontWeight.bold,
                )),
            SizedBox(width: 44, height: 62, child: decrease),
          ],
        ),
      );
}

class FigmaRemoteModeStrip extends StatelessWidget {
  const FigmaRemoteModeStrip({
    required this.onRemote,
    required this.onTouchpad,
    required this.onKeyboard,
    this.touchpadSelected = false,
    super.key,
  });

  final VoidCallback onRemote;
  final VoidCallback onTouchpad;
  final VoidCallback onKeyboard;
  final bool touchpadSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 48,
        child: Row(
          children: [
            _mode('Remote', onRemote, !touchpadSelected),
            _divider(),
            _mode('Touchpad', onTouchpad, touchpadSelected),
            _divider(),
            _mode('Keyboard', onKeyboard, false),
          ],
        ),
      );

  Widget _divider() => const SizedBox(
        width: 10,
        child: RotatedBox(
          quarterTurns: 1,
          child: FigmaRemoteIcon('Line36'),
        ),
      );

  Widget _mode(String label, VoidCallback onPressed, bool selected) => Expanded(
        child: Semantics(
          selected: selected,
          child: TvButton(
            label: label,
            onPressed: onPressed,
            flat: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : const Color(0xFFB6B6B6),
                    fontFamily: 'Poppins',
                    fontSize: 16,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class FigmaRemoteDockLabel extends StatelessWidget {
  const FigmaRemoteDockLabel({
    required this.label,
    required this.icon,
    this.selected = false,
    super.key,
  });

  final String label;
  final String icon;
  final bool selected;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(height: 8),
          SizedBox(
            height: 24,
            child: Center(
              child: FigmaRemoteIcon(icon,
                  color: selected ? figmaRemoteSelected : figmaRemoteInk),
            ),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? figmaRemoteSelected : figmaRemoteInk,
                  fontFamily: 'Poppins',
                  fontSize: 10,
                  height: 1.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      );
}
