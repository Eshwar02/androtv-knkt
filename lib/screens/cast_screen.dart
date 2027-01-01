import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/tv_device.dart';
import '../services/cast_client.dart';
import '../services/cast_controller.dart';
import '../services/cast_discovery.dart';
import '../services/cast_media_picker.dart';
import '../services/google_tv_remote_client.dart';
import '../services/tv_name_store.dart';
import '../ui/haptics.dart';
import 'cast_player_screen.dart';

class _CastTarget {
  const _CastTarget({
    required this.name,
    required this.host,
    required this.port,
    this.isConnected = false,
  });

  final String name;
  final String host;
  final int port;
  final bool isConnected;

  String get key => '$host:$port';
}

class CastScreen extends StatefulWidget {
  const CastScreen({
    required this.controller,
    this.remote,
    this.connectedDevice,
    this.sharedMedia,
    this.onDismissSharedMedia,
    this.embedded = false,
    super.key,
  });

  final CastController controller;
  final GoogleTvRemoteClient? remote;
  final TvDevice? connectedDevice;
  final SharedCastMedia? sharedMedia;
  final VoidCallback? onDismissSharedMedia;
  final bool embedded;

  @override
  State<CastScreen> createState() => _CastScreenState();
}

class _CastScreenState extends State<CastScreen> {
  final _discovery = CastDiscovery();
  final _picker = CastMediaPicker();
  final _urlController = TextEditingController();
  final _targets = <_CastTarget>[];
  String? _selectedKey;
  bool _discovering = false;
  bool _scanFailed = false;
  bool _picking = false;
  double? _dragSeconds;
  double? _dragVolume;

  @override
  void initState() {
    super.initState();
    final device = widget.connectedDevice;
    if (device != null) {
      final target = _CastTarget(
        name: '${device.name} · connected TV',
        host: device.host,
        port: CastClient.defaultPort,
        isConnected: true,
      );
      _targets.add(target);
      if (widget.sharedMedia == null) _selectedKey = target.key;
    }
    unawaited(_discover());
  }

  @override
  void didUpdateWidget(covariant CastScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sharedMedia?.request != oldWidget.sharedMedia?.request) {
      _selectedKey = widget.sharedMedia == null && _targets.isNotEmpty
          ? _targets.first.key
          : null;
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  _CastTarget? get _selectedTarget {
    if (_targets.isEmpty) return null;
    for (final target in _targets) {
      if (target.key == _selectedKey) return target;
    }
    return widget.sharedMedia == null ? _targets.first : null;
  }

  Future<void> _discover() async {
    if (_discovering) return;
    setState(() {
      _discovering = true;
      _scanFailed = false;
    });
    try {
      final found = await _discovery.discover(
        scanDuration: const Duration(seconds: 3),
      );
      if (!mounted) return;
      final resolvedNames = <String, String>{
        for (final device in found)
          device.host: await TvNameStore.resolveName(
            device.host,
            device.name,
          ),
      };
      if (!mounted) return;
      setState(() {
        for (final device in found) {
          final index = _targets.indexWhere(
            (target) => target.host == device.host,
          );
          final port = device.port == 0 ? CastClient.defaultPort : device.port;
          final displayName = resolvedNames[device.host] ?? device.name;
          if (index >= 0) {
            final current = _targets[index];
            _targets[index] = _CastTarget(
              name: current.isConnected
                  ? '$displayName · connected TV'
                  : displayName,
              host: current.host,
              port: current.isConnected ? current.port : port,
              isConnected: current.isConnected,
            );
          } else {
            final target = _CastTarget(
              name: displayName,
              host: device.host,
              port: port,
            );
            if (!_targets.any((existing) => existing.key == target.key)) {
              _targets.add(target);
            }
          }
        }
        if (widget.sharedMedia == null && _targets.isNotEmpty) {
          _selectedKey ??= _targets.first.key;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _scanFailed = true);
    } finally {
      if (mounted) setState(() => _discovering = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _openPlayer(String targetName) {
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => CastPlayerScreen(
          controller: widget.controller,
          remote: widget.remote,
          targetName: targetName,
        ),
      ),
    );
  }

  Future<void> _castUrl() async {
    final target = _selectedTarget;
    if (target == null) {
      _showMessage('Select a Cast TV first.');
      return;
    }
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      _showMessage('Enter a direct media URL.');
      return;
    }
    try {
      await widget.controller.castUrl(
        host: target.host,
        port: target.port,
        url: url,
      );
      if (mounted) {
        setState(() {
          _dragSeconds = null;
          _dragVolume = null;
        });
        _showMessage('Casting to ${target.name}.');
        _openPlayer(target.name);
      }
    } catch (_) {
      _showMessage('Couldn’t cast this link.');
    }
  }

  Future<void> _pickAndCast() async {
    if (_picking) return;
    final target = _selectedTarget;
    if (target == null) {
      _showMessage('Select a Cast TV first.');
      return;
    }
    setState(() => _picking = true);
    try {
      final picked = await _picker.pickMedia();
      if (mounted && picked != null && widget.sharedMedia == null) {
        await _castFile(picked, target);
      }
    } catch (_) {
      _showMessage('Couldn’t open the file.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _castFile(PickedMedia media, _CastTarget target) async {
    final shareRequest = widget.sharedMedia?.request;
    try {
      await widget.controller.castLocalFile(
        host: target.host,
        port: target.port,
        file: File(media.path),
        name: media.name,
        mimeType: media.mimeType,
      );
      if (mounted && widget.sharedMedia?.request == shareRequest) {
        setState(() {
          _dragSeconds = null;
          _dragVolume = null;
        });
        _showMessage('Casting ${media.name} to ${target.name}.');
        _openPlayer(target.name);
      }
    } catch (_) {
      _showMessage('Couldn’t cast this file.');
    }
  }

  Future<void> _togglePlayback() async {
    try {
      await widget.controller.togglePlayback();
    } catch (_) {
      _showMessage('Couldn’t change playback.');
    }
  }

  Future<void> _seek(double seconds) async {
    try {
      await widget.controller.seek(
        Duration(milliseconds: (seconds * 1000).round()),
      );
    } catch (_) {
      _showMessage('Couldn’t seek.');
    }
  }

  Future<void> _stopCasting() async {
    try {
      await widget.controller.stopCasting();
      if (mounted) {
        setState(() {
          _dragSeconds = null;
          _dragVolume = null;
        });
        _showMessage('Cast stopped.');
      }
    } catch (_) {
      _showMessage('Couldn’t stop casting.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) => SingleChildScrollView(
        padding: widget.embedded
            ? const EdgeInsets.only(top: 8, bottom: 16)
            : const EdgeInsets.fromLTRB(16, 8, 16, 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTargetsCard(context),
                const SizedBox(height: 12),
                if (widget.sharedMedia case final shared?)
                  _buildSharedMediaCard(context, shared)
                else
                  _buildSourceCard(context),
                const SizedBox(height: 12),
                if (widget.controller.status.connected ||
                    widget.controller.status.hasMedia ||
                    widget.controller.busy ||
                    widget.controller.isServingLocalFile)
                  _buildNowPlayingCard(context),
              ],
            ),
          ),
        ),
      ),
    );
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
            child: Semantics(
              header: true,
              child: Text(
                'Cast to TV',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          Expanded(child: content),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Cast to TV')),
      body: SafeArea(child: content),
    );
  }

  Widget _buildSharedMediaCard(BuildContext context, SharedCastMedia shared) {
    final media = shared.media;
    final target = _selectedTarget;
    final busy = widget.controller.busy || _picking;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Shared media',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Dismiss shared media',
                  onPressed: busy ? null : widget.onDismissSharedMedia,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Text(media?.name ?? shared.error ?? 'Opening shared media…'),
            if (media != null) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: busy || target == null
                    ? null
                    : () {
                        Haptics.tap();
                        unawaited(_castFile(media, target));
                      },
                icon: const Icon(Icons.cast),
                label: Text(widget.controller.busy ? 'Starting cast…' : 'Cast'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTargetsCard(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cast_connected, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Choose a Cast TV',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton.icon(
                  onPressed: _discovering
                      ? null
                      : () {
                          Haptics.tap();
                          unawaited(_discover());
                        },
                  icon: _discovering
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                  label: Text(_discovering ? 'Scanning' : 'Scan'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_targets.isEmpty)
              Text(
                _discovering
                    ? 'Looking for Chromecast built-in TVs on this network…'
                    : _scanFailed
                        ? 'Couldn’t scan for TVs. Check your Wi-Fi and tap Scan again.'
                        : 'No Cast TVs found. Make sure your TV and phone are on the same Wi-Fi, then tap Scan.',
                style: theme.textTheme.bodyMedium,
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final target in _targets)
                    ChoiceChip(
                      avatar: Icon(
                        target.isConnected ? Icons.link : Icons.tv,
                        size: 18,
                      ),
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 240),
                        child: Text(
                          target.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      selected: target.key == _selectedKey,
                      onSelected: (_) {
                        Haptics.tap();
                        setState(() => _selectedKey = target.key);
                      },
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceCard(BuildContext context) {
    final theme = Theme.of(context);
    final busy = widget.controller.busy || _picking;
    final canCast = !busy && _selectedTarget != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Cast media', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: _urlController,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              autocorrect: false,
              onSubmitted: (_) {
                if (!canCast) return;
                Haptics.tap();
                unawaited(_castUrl());
              },
              decoration: const InputDecoration(
                labelText: 'Direct media URL',
                hintText: 'https://example.com/video.mp4',
                prefixIcon: Icon(Icons.link),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: canCast
                  ? () {
                      Haptics.tap();
                      unawaited(_castUrl());
                    }
                  : null,
              icon: const Icon(Icons.cast),
              label:
                  Text(widget.controller.busy ? 'Starting cast…' : 'Cast URL'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: canCast
                  ? () {
                      Haptics.tap();
                      unawaited(_pickAndCast());
                    }
                  : null,
              icon: const Icon(Icons.folder_open),
              label: Text(
                _picking
                    ? 'Reading selected media…'
                    : 'Choose media from phone',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Cast videos, audio, images and HLS links supported by the TV, or pick any media file from this phone.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNowPlayingCard(BuildContext context) {
    final theme = Theme.of(context);
    final controller = widget.controller;
    final status = controller.status;
    final busy = controller.busy;
    final hasError = controller.lastError != null;

    final title = status.title?.isNotEmpty == true
        ? status.title!
        : controller.isServingLocalFile
            ? (controller.localMediaName ?? 'Local media')
            : busy
                ? 'Starting cast…'
                : 'Connected to Cast';
    final stateLabel = busy
        ? 'Please wait…'
        : switch (status.playbackState) {
            CastPlaybackState.playing => 'Playing',
            CastPlaybackState.paused => 'Paused',
            CastPlaybackState.buffering => 'Buffering…',
            CastPlaybackState.idle =>
              status.hasMedia ? 'Idle' : 'Ready for media',
            CastPlaybackState.unknown => 'Connecting…',
          };

    final durationSeconds = status.duration.inMilliseconds / 1000;
    final currentSeconds = _dragSeconds ??
        (status.currentTime.inMilliseconds / 1000).clamp(
          0.0,
          durationSeconds > 0 ? durationSeconds : 0.0,
        );
    final volume = _dragVolume ?? status.volume;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (busy) const LinearProgressIndicator(),
            if (busy) const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  controller.isServingLocalFile
                      ? Icons.phone_android
                      : Icons.cast_connected,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(stateLabel, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            if (controller.isServingLocalFile)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Streaming from this phone over your Wi-Fi.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (durationSeconds > 0 && status.hasMedia) ...[
              const SizedBox(height: 10),
              Slider(
                value: currentSeconds.clamp(0.0, durationSeconds),
                max: math.max(1, durationSeconds),
                onChanged: busy
                    ? null
                    : (value) => setState(() => _dragSeconds = value),
                onChangeEnd: busy
                    ? null
                    : (value) {
                        Haptics.tap();
                        setState(() => _dragSeconds = null);
                        unawaited(_seek(value));
                      },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatDuration(currentSeconds),
                    style: theme.textTheme.labelSmall,
                  ),
                  Text(
                    _formatDuration(durationSeconds),
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  tooltip: status.playbackState == CastPlaybackState.playing
                      ? 'Pause'
                      : 'Play',
                  onPressed: busy || !status.hasMedia
                      ? null
                      : () {
                          Haptics.tap();
                          unawaited(_togglePlayback());
                        },
                  icon: Icon(
                    status.playbackState == CastPlaybackState.playing
                        ? Icons.pause
                        : Icons.play_arrow,
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.tonalIcon(
                  onPressed: busy
                      ? null
                      : () {
                          Haptics.tap();
                          unawaited(_stopCasting());
                        },
                  icon: const Icon(Icons.stop),
                  label: const Text('Stop cast'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.volume_down,
                    color: theme.colorScheme.onSurfaceVariant),
                Expanded(
                  child: Slider(
                    value: volume.clamp(0.0, 1.0),
                    onChanged: busy
                        ? null
                        : (value) => setState(() => _dragVolume = value),
                    onChangeEnd: busy
                        ? null
                        : (value) {
                            Haptics.tap();
                            setState(() => _dragVolume = null);
                            unawaited(controller.setVolume(value));
                          },
                  ),
                ),
                Icon(Icons.volume_up,
                    color: theme.colorScheme.onSurfaceVariant),
              ],
            ),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              onPressed: () {
                Haptics.tap();
                _openPlayer(_selectedTarget?.name ?? 'TV');
              },
              icon: const Icon(Icons.open_in_full_rounded),
              label: const Text('Open full-screen controls'),
            ),
            if (hasError)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Playback error.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _formatDuration(double seconds) {
    final total = seconds.isFinite ? seconds.round().clamp(0, 359999) : 0;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final secs = total % 60;
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:'
          '${secs.toString().padLeft(2, '0')}';
    }
    return '$minutes:${secs.toString().padLeft(2, '0')}';
  }
}
