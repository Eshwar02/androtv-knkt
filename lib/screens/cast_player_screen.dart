import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/cast_client.dart';
import '../services/cast_controller.dart';
import '../services/google_tv_protocol.dart';
import '../services/google_tv_remote_client.dart';
import '../ui/haptics.dart';
import '../ui/liquid_glass.dart';

/// Full-screen media controller shown while casting to a TV.
class CastPlayerScreen extends StatefulWidget {
  const CastPlayerScreen({
    required this.controller,
    this.remote,
    this.targetName,
    super.key,
  });

  final CastController controller;
  final GoogleTvRemoteClient? remote;
  final String? targetName;

  @override
  State<CastPlayerScreen> createState() => _CastPlayerScreenState();
}

class _CastPlayerScreenState extends State<CastPlayerScreen> {
  Timer? _ticker;
  CastStatus? _lastStatus;
  DateTime _statusAnchor = DateTime.now();
  double? _dragSeconds;
  double? _dragVolume;

  @override
  void initState() {
    super.initState();
    _lastStatus = widget.controller.status;
    widget.controller.addListener(_onControllerChanged);
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final status = widget.controller.status;
    if (!identical(_lastStatus, status)) {
      _lastStatus = status;
      _statusAnchor = DateTime.now();
    }
    _syncTicker();
    setState(() {});
  }

  void _syncTicker() {
    final playing =
        widget.controller.status.playbackState == CastPlaybackState.playing;
    if (playing && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!playing && _ticker != null) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  double _displayPosition(CastStatus status) {
    if (_dragSeconds != null) return _dragSeconds!;
    if (!status.hasMedia) return 0;
    var seconds = status.currentTime.inMilliseconds / 1000;
    if (status.playbackState == CastPlaybackState.playing) {
      seconds += DateTime.now().difference(_statusAnchor).inMilliseconds / 1000;
    }
    final duration = status.duration.inMilliseconds / 1000;
    if (duration > 0) seconds = seconds.clamp(0.0, duration);
    if (seconds < 0) seconds = 0;
    return seconds;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _togglePlayback() async {
    final controller = widget.controller;
    if (controller.busy || !controller.status.hasMedia) return;
    try {
      await controller.togglePlayback();
    } catch (error) {
      _showMessage('Playback control failed: $error');
    }
  }

  Future<void> _seekBy(int seconds) async {
    try {
      await widget.controller.seekBy(Duration(seconds: seconds));
    } catch (error) {
      _showMessage('Seek failed: $error');
    }
  }

  Future<void> _stopPlayback() async {
    try {
      await widget.controller.stopPlayback();
    } catch (error) {
      _showMessage('Could not stop playback: $error');
    }
  }

  Future<void> _setVolume(double value, {bool? muted}) async {
    try {
      await widget.controller.setVolume(value, muted: muted);
    } catch (error) {
      _showMessage('Volume change failed: $error');
    }
  }

  Future<void> _toggleMute() async {
    try {
      await widget.controller.toggleMute();
    } catch (error) {
      _showMessage('Mute control failed: $error');
    }
  }

  Future<void> _sendTvKey(RemoteKey key, String confirmation) async {
    final remote = widget.remote;
    if (remote == null) {
      _showMessage('Open the TV remote and connect before using TV controls.');
      return;
    }
    try {
      await remote.send(key);
      if (mounted) _showMessage(confirmation);
    } on RemoteConnectionException catch (error) {
      if (mounted) _showMessage(error.message);
    } on StateError {
      if (mounted) {
        _showMessage('Connect to the TV from the remote first.');
      }
    } catch (error) {
      if (mounted) _showMessage('TV control failed: $error');
    }
  }

  Future<void> _exitCast() async {
    try {
      await widget.controller.stopCasting();
    } catch (error) {
      if (mounted) _showMessage('Cast stopped locally: $error');
    }
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  String _playbackLabel(CastStatus status) {
    if (widget.controller.busy) return 'Please wait…';
    return switch (status.playbackState) {
      CastPlaybackState.playing => 'Playing',
      CastPlaybackState.paused => 'Paused',
      CastPlaybackState.buffering => 'Buffering…',
      CastPlaybackState.idle => 'Ready to cast',
      CastPlaybackState.unknown => 'Connecting…',
    };
  }

  String _formatSeconds(double seconds) {
    final total = seconds.isFinite ? seconds.floor().clamp(0, 359999) : 0;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final secs = total % 60;
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:'
          '${secs.toString().padLeft(2, '0')}';
    }
    return '$minutes:${secs.toString().padLeft(2, '0')}';
  }

  IconData _mediaIcon(String? contentType) {
    final type = (contentType ?? '').toLowerCase();
    if (type.startsWith('audio')) return Icons.music_note_rounded;
    if (type.startsWith('image')) return Icons.image_rounded;
    return Icons.movie_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidGlassPalette.of(context);
    final theme = Theme.of(context);
    final controller = widget.controller;
    final status = controller.status;
    final busy = controller.busy;
    final hasMedia = status.hasMedia;
    final durationSeconds = math.max(
      1.0,
      status.duration.inMilliseconds / 1000,
    );
    final currentSeconds = _displayPosition(status);
    final volume = (_dragVolume ?? status.volume).clamp(0.0, 1.0).toDouble();
    final target = widget.targetName?.trim();
    final title = status.title?.trim().isNotEmpty == true
        ? status.title!.trim()
        : (controller.localMediaName ??
            (busy ? 'Starting cast…' : 'Casting to TV'));
    final targetLabel = target == null || target.isEmpty
        ? 'Playing on TV'
        : 'Playing on $target';
    final sourceLabel = controller.isServingLocalFile
        ? 'Streaming from this phone'
        : targetLabel;

    return LiquidGlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final minHeight = math.max(0.0, constraints.maxHeight - 28);
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minHeight),
                      child: IntrinsicHeight(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildTopBar(palette, theme),
                            const SizedBox(height: 14),
                            _buildMediaCard(
                              palette,
                              theme,
                              status,
                              title,
                              sourceLabel,
                            ),
                            const SizedBox(height: 12),
                            _buildSeekCard(
                              palette,
                              theme,
                              status,
                              hasMedia,
                              busy,
                              currentSeconds,
                              durationSeconds,
                            ),
                            const SizedBox(height: 12),
                            _buildPlaybackControls(
                              palette,
                              status,
                              hasMedia,
                              busy,
                            ),
                            const SizedBox(height: 12),
                            _buildVolumeCard(
                              palette,
                              theme,
                              status,
                              volume,
                              busy,
                            ),
                            const Spacer(),
                            const SizedBox(height: 16),
                            _buildTvActions(palette, theme),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(LiquidGlassPalette palette, ThemeData theme) {
    return Row(
      children: [
        GlassButton(
          tooltip: 'Back to cast page',
          semanticLabel: 'Back to cast page',
          borderRadius: BorderRadius.circular(999),
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          onPressed: () => Navigator.of(context).maybePop(),
          child: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 26,
            color: palette.text,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Cast controls',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: palette.text,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                'Full-screen remote for your TV',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.mutedText,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMediaCard(
    LiquidGlassPalette palette,
    ThemeData theme,
    CastStatus status,
    String title,
    String sourceLabel,
  ) {
    final activeTone = status.playbackState == CastPlaybackState.playing
        ? GlassTone.orange
        : GlassTone.purple;
    final activeForeground = palette.foregroundFor(tone: activeTone);
    return GlassSurface(
      borderRadius: BorderRadius.circular(26),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  palette.purple,
                  palette.orange,
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: palette.purpleGlow.withValues(alpha: 0.28),
                  blurRadius: 16,
                  spreadRadius: -4,
                ),
              ],
            ),
            child: Icon(
              _mediaIcon(status.contentType),
              color: Colors.white,
              size: 30,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: palette.text,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  sourceLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.mutedText,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: GlassSurface(
                    borderRadius: BorderRadius.circular(999),
                    tone: activeTone,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          status.playbackState == CastPlaybackState.playing
                              ? Icons.graphic_eq_rounded
                              : Icons.cast_connected_rounded,
                          size: 14,
                          color: activeForeground,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _playbackLabel(status),
                              maxLines: 1,
                              softWrap: false,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: activeForeground,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSeekCard(
    LiquidGlassPalette palette,
    ThemeData theme,
    CastStatus status,
    bool hasMedia,
    bool busy,
    double currentSeconds,
    double durationSeconds,
  ) {
    final canSeek = hasMedia && status.duration > Duration.zero && !busy;
    final sliderValue = durationSeconds > 0
        ? currentSeconds.clamp(0.0, durationSeconds).toDouble()
        : 0.0;
    return GlassSurface(
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        children: [
          Directionality(
            textDirection: TextDirection.ltr,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 5,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 7,
                ),
                overlayShape: const RoundSliderOverlayShape(
                  overlayRadius: 16,
                ),
                activeTrackColor: palette.orange,
                inactiveTrackColor: palette.borderSoft,
                thumbColor: palette.orangeGlow,
                overlayColor: palette.orange.withValues(alpha: 0.18),
              ),
              child: Slider(
                value: sliderValue,
                max: durationSeconds,
                onChanged: canSeek
                    ? (value) => setState(() => _dragSeconds = value)
                    : null,
                onChangeEnd: canSeek
                    ? (value) {
                        Haptics.tap();
                        setState(() => _dragSeconds = null);
                        unawaited(
                          widget.controller
                              .seek(
                            Duration(
                              milliseconds: (value * 1000).round(),
                            ),
                          )
                              .catchError((Object error) {
                            _showMessage('Seek failed: $error');
                          }),
                        );
                      }
                    : null,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatSeconds(currentSeconds),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: palette.text,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  _formatSeconds(
                    status.duration.inMilliseconds / 1000,
                  ),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: palette.mutedText,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaybackControls(
    LiquidGlassPalette palette,
    CastStatus status,
    bool hasMedia,
    bool busy,
  ) {
    final playing = status.playbackState == CastPlaybackState.playing;
    final canControl = hasMedia && !busy;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _CircleGlassButton(
              icon: Icons.replay_10_rounded,
              tooltip: 'Back 10 seconds',
              size: 54,
              onPressed: canControl ? () => _seekBy(-10) : null,
            ),
            const SizedBox(width: 18),
            GlassButton(
              tooltip: playing ? 'Pause' : 'Play',
              semanticLabel: playing ? 'Pause' : 'Play',
              tone: playing ? GlassTone.orange : GlassTone.purple,
              borderRadius: BorderRadius.circular(999),
              constraints: const BoxConstraints.tightFor(width: 78, height: 78),
              onPressed: canControl ? _togglePlayback : null,
              child: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 40,
                color: palette.foregroundFor(
                  tone: playing ? GlassTone.orange : GlassTone.purple,
                ),
              ),
            ),
            const SizedBox(width: 18),
            _CircleGlassButton(
              icon: Icons.forward_10_rounded,
              tooltip: 'Forward 10 seconds',
              size: 54,
              onPressed: canControl ? () => _seekBy(10) : null,
            ),
          ],
        ),
        const SizedBox(height: 12),
        GlassButton(
          tooltip: 'Stop playback',
          semanticLabel: 'Stop playback',
          borderRadius: BorderRadius.circular(999),
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          onPressed: canControl ? _stopPlayback : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.stop_rounded, size: 20, color: palette.text),
              const SizedBox(width: 6),
              Text(
                'Stop',
                maxLines: 1,
                softWrap: false,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: palette.text,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVolumeCard(
    LiquidGlassPalette palette,
    ThemeData theme,
    CastStatus status,
    double volume,
    bool busy,
  ) {
    final muted = status.muted;
    return GlassSurface(
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                size: 19,
                color: muted ? palette.orange : palette.purple,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  muted ? 'TV volume · Muted' : 'TV volume',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: palette.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${(volume * 100).round()}%',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: palette.mutedText,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              _CircleGlassButton(
                icon: Icons.remove_rounded,
                tooltip: 'Volume down',
                size: 40,
                onPressed: busy
                    ? null
                    : () => _setVolume((volume - 0.1).clamp(0.0, 1.0),
                        muted: false),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 7,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 15,
                    ),
                    activeTrackColor: palette.purple,
                    inactiveTrackColor: palette.borderSoft,
                    thumbColor: palette.purpleGlow,
                    overlayColor: palette.purple.withValues(alpha: 0.16),
                  ),
                  child: Slider(
                    value: volume,
                    onChanged: busy
                        ? null
                        : (value) => setState(() => _dragVolume = value),
                    onChangeEnd: busy
                        ? null
                        : (value) {
                            Haptics.tap();
                            setState(() => _dragVolume = null);
                            unawaited(_setVolume(value, muted: false));
                          },
                  ),
                ),
              ),
              _CircleGlassButton(
                icon: Icons.add_rounded,
                tooltip: 'Volume up',
                size: 40,
                onPressed: busy
                    ? null
                    : () => _setVolume((volume + 0.1).clamp(0.0, 1.0),
                        muted: false),
              ),
              const SizedBox(width: 6),
              _CircleGlassButton(
                icon:
                    muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                tooltip: muted ? 'Unmute' : 'Mute',
                size: 40,
                tone: muted ? GlassTone.orange : GlassTone.neutral,
                onPressed: busy ? null : _toggleMute,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTvActions(LiquidGlassPalette palette, ThemeData theme) {
    return Row(
      children: [
        Expanded(
          child: _TvActionButton(
            icon: Icons.settings_rounded,
            label: 'TV settings',
            tooltip: 'Open TV settings',
            tone: GlassTone.purple,
            onPressed: () => _sendTvKey(
              RemoteKey.settings,
              'Opening TV settings…',
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _TvActionButton(
            icon: Icons.home_rounded,
            label: 'Home',
            tooltip: 'Go to TV home screen',
            onPressed: () => _sendTvKey(
              RemoteKey.home,
              'Going to the TV home screen…',
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _TvActionButton(
            icon: Icons.logout_rounded,
            label: 'Exit',
            tooltip: 'Stop casting and exit',
            tone: GlassTone.orange,
            onPressed: _exitCast,
          ),
        ),
      ],
    );
  }
}

class _CircleGlassButton extends StatelessWidget {
  const _CircleGlassButton({
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.onPressed,
    this.tone = GlassTone.neutral,
  });

  final IconData icon;
  final String tooltip;
  final double size;
  final VoidCallback? onPressed;
  final GlassTone tone;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidGlassPalette.of(context);
    return GlassButton(
      tooltip: tooltip,
      semanticLabel: tooltip,
      tone: tone,
      borderRadius: BorderRadius.circular(999),
      constraints: BoxConstraints.tightFor(width: size, height: size),
      onPressed: onPressed,
      child: Icon(
        icon,
        size: size * 0.48,
        color: palette.foregroundFor(tone: tone),
      ),
    );
  }
}

class _TvActionButton extends StatelessWidget {
  const _TvActionButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.tone = GlassTone.neutral,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onPressed;
  final GlassTone tone;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidGlassPalette.of(context);
    final foreground = palette.foregroundFor(tone: tone);
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w800,
        );
    return GlassButton(
      tooltip: tooltip,
      semanticLabel: tooltip,
      tone: tone,
      borderRadius: BorderRadius.circular(20),
      constraints: const BoxConstraints(minHeight: 62),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      onPressed: onPressed,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: foreground),
            const SizedBox(width: 6),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: style,
            ),
          ],
        ),
      ),
    );
  }
}
