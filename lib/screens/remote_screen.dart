import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_settings.dart';
import 'cast_screen.dart';
import '../input/input_pad.dart';
import '../input/presenter_pad.dart';
import '../input/sensor_input.dart';
import '../models/tv_device.dart';
import '../services/cast_controller.dart';
import '../services/google_tv_protocol.dart';
import '../services/google_tv_remote_client.dart';
import '../services/google_tv_identity.dart';
import '../services/system_control.dart';
import '../services/tv_discovery.dart';
import '../services/voice_input.dart';

enum _RemoteMode { buttons, trackpad, presenter }

class RemoteScreen extends StatefulWidget {
  const RemoteScreen({required this.settings, super.key});

  final AppSettings settings;

  @override
  State<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends State<RemoteScreen>
    with WidgetsBindingObserver {
  final _discovery = TvDiscovery();
  final _remote = GoogleTvRemoteClient();
  final _sensor = SensorInput();
  final _voice = VoiceInput();
  final _cast = CastController();
  late final Stream<GyroSample> _gyroStream = _sensor.gyroscope();
  TvDevice? _selectedDevice;
  bool _isScanning = false;
  _RemoteMode _mode = _RemoteMode.buttons;
  bool _gyroAvailable = false;
  bool _gyroEnabled = false;
  DateTime _lastInputHint = DateTime.fromMillisecondsSinceEpoch(0);
  bool _voiceListening = false;
  bool _voiceStarting = false;
  StreamSubscription<Uint8List>? _voiceSubscription;
  Timer? _voiceTimeout;
  bool _presenterTimerRunning = false;
  Duration _presenterElapsed = Duration.zero;
  Timer? _presenterTicker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_checkGyroscope());
  }

  Future<void> _checkGyroscope() async {
    final available = await _sensor.hasGyroscope();
    if (mounted) setState(() => _gyroAvailable = available);
  }

  void _toggleMode(_RemoteMode mode) {
    final next = _mode == mode ? _RemoteMode.buttons : mode;
    if (_voiceListening) unawaited(_stopVoice());
    setState(() {
      _mode = next;
      if (next == _RemoteMode.buttons) _gyroEnabled = false;
      if (next != _RemoteMode.presenter) {
        _presenterTicker?.cancel();
        _presenterTicker = null;
        _presenterTimerRunning = false;
      }
    });
    unawaited(SystemControl.setKeepScreenOn(next == _RemoteMode.presenter));
  }

  Future<void> _toggleVoice() async {
    if (_voiceStarting) return;
    if (_voiceListening) {
      await _stopVoice();
      return;
    }
    if (!_remote.isConnected) {
      _hintInputOnce('Find and pair with a TV before using the remote.');
      return;
    }
    if (!await _voice.hasMicrophone()) {
      if (mounted) _showMessage('This device has no microphone.');
      return;
    }
    final granted = await _voice.requestPermission();
    if (!granted) {
      if (mounted) {
        _showMessage('Microphone permission is needed for voice search.');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _voiceStarting = true);
    try {
      await _remote.startVoice();
      // Subscribe before starting capture so the native EventChannel listener
      // is attached and ready to receive PCM chunks.
      final subscription = _voice.pcmChunks().listen(
        (chunk) {
          unawaited(_remote.sendVoiceChunk(chunk).catchError((_) {}));
        },
        onError: (_) {},
      );
      _voiceSubscription = subscription;
      final captures = await _voice.startCapture();
      if (!captures || !mounted) {
        _voiceSubscription = null;
        await subscription.cancel();
        await _voice.stopCapture();
        await _remote.endVoice();
        if (captures && !mounted) return;
        if (mounted) _showMessage('Could not start microphone capture.');
        return;
      }
      _voiceTimeout = Timer(
        const Duration(seconds: 20),
        () => unawaited(_stopVoice()),
      );
      setState(() => _voiceListening = true);
      _showMessage('Listening… tap the mic to stop.');
    } catch (error) {
      final subscription = _voiceSubscription;
      _voiceSubscription = null;
      await subscription?.cancel();
      await _voice.stopCapture();
      await _remote.endVoice();
      if (mounted) _showMessage('Voice search unavailable: $error');
    } finally {
      if (mounted) setState(() => _voiceStarting = false);
    }
  }

  Future<void> _stopVoice() async {
    final wasListening = _voiceListening;
    _voiceListening = false;
    _voiceTimeout?.cancel();
    _voiceTimeout = null;
    final subscription = _voiceSubscription;
    _voiceSubscription = null;
    await subscription?.cancel();
    await _voice.stopCapture();
    await _remote.endVoice();
    if (mounted && wasListening) setState(() {});
  }

  void _togglePresenterTimer() {
    setState(() => _presenterTimerRunning = !_presenterTimerRunning);
    _presenterTicker?.cancel();
    if (_presenterTimerRunning) {
      _presenterTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() => _presenterElapsed += const Duration(seconds: 1));
        }
      });
    } else {
      _presenterTicker = null;
    }
  }

  void _resetPresenterTimer() {
    _presenterTicker?.cancel();
    _presenterTicker = null;
    setState(() {
      _presenterTimerRunning = false;
      _presenterElapsed = Duration.zero;
    });
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      unawaited(_stopVoice());
      if (_presenterTimerRunning) _togglePresenterTimer();
    }
  }

  Future<void> _sendPadKey(RemoteKey key) async {
    if (!_remote.isConnected) {
      _hintInputOnce('Find and pair with a TV before using the remote.');
      return;
    }
    try {
      await _remote.send(key);
    } on StateError {
      _hintInputOnce('Find and pair with a TV before using the remote.');
    } catch (error) {
      _hintInputOnce('Command failed: $error');
    }
  }

  void _hintInputOnce(String message) {
    final now = DateTime.now();
    if (now.difference(_lastInputHint) < const Duration(seconds: 3)) return;
    _lastInputHint = now;
    if (mounted) _showMessage(message);
  }

  Future<void> _findTv() async {
    setState(() => _isScanning = true);
    try {
      final devices = await _discovery.discover();
      if (!mounted) return;
      if (devices.isEmpty) {
        _showMessage('No Android TV Remote devices found on this network.');
        return;
      }

      final device = await showModalBottomSheet<TvDevice>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('Choose a TV')),
              for (final device in devices)
                ListTile(
                  leading: const Icon(Icons.tv),
                  title: Text(device.name),
                  subtitle: Text(device.host),
                  onTap: () => Navigator.pop(context, device),
                ),
            ],
          ),
        ),
      );
      if (device != null) await _connect(device);
    } catch (error) {
      if (mounted) _showMessage('Discovery failed: $error');
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  Future<void> _connect(TvDevice device) async {
    setState(() => _selectedDevice = device);
    try {
      await _remote.connect(device);
      if (mounted) {
        setState(() {});
        _showMessage('Connected to ${device.name}.');
      }
    } on PairingRequiredException {
      await _pairWithTv(device);
    } catch (error) {
      if (mounted) _showMessage('Could not connect: $error');
    }
  }

  Future<void> _pairWithTv(TvDevice device) async {
    final codeController = TextEditingController();
    try {
      await _remote.startPairing(device);
      if (!mounted) {
        await _remote.cancelPairing();
        return;
      }
      while (true) {
        if (!mounted) {
          await _remote.cancelPairing();
          return;
        }
        final pairingCode = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Pair ${device.name}'),
            content: TextField(
              controller: codeController,
              autofocus: true,
              maxLength: 6,
              keyboardType: TextInputType.text,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Pairing code',
                hintText: '6 hexadecimal characters',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  context,
                  codeController.text.trim(),
                ),
                child: const Text('Pair'),
              ),
            ],
          ),
        );

        if (pairingCode == null) {
          await _remote.cancelPairing();
          return;
        }

        try {
          await _remote.finishPairing(pairingCode);
          if (mounted) {
            setState(() {});
            _showMessage('Paired with ${device.name}.');
          }
          return;
        } on InvalidPairingCodeException {
          codeController.clear();
          if (mounted) _showMessage('That code did not match. Try again.');
        }
      }
    } catch (error) {
      await _remote.cancelPairing();
      if (mounted) _showMessage('Pairing failed: $error');
    } finally {
      codeController.dispose();
    }
  }

  Future<void> _send(RemoteKey key) async {
    try {
      await _remote.send(key);
    } on StateError {
      _showMessage('Find and pair with a TV before using the remote.');
    } catch (error) {
      _showMessage('Command failed: $error');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _showAppearance() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AnimatedBuilder(
        animation: widget.settings,
        builder: (context, _) => AlertDialog(
          title: const Text('Appearance'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Theme'),
              const SizedBox(height: 12),
              SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('System')),
                  ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                ],
                selected: {widget.settings.themeMode},
                onSelectionChanged: (selection) {
                  widget.settings.setThemeMode(selection.first);
                },
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('High contrast'),
                value: widget.settings.highContrast,
                onChanged: widget.settings.setHighContrast,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _voiceTimeout?.cancel();
    _presenterTicker?.cancel();
    unawaited(_voiceSubscription?.cancel());
    unawaited(_voice.stopCapture().then((_) => _remote.disconnect()));
    unawaited(SystemControl.setKeepScreenOn(false));
    _cast.dispose();
    super.dispose();
  }

  void _openCast() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => CastScreen(
          controller: _cast,
          connectedDevice: _remote.isConnected ? _selectedDevice : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('TV Remote'),
        actions: [
          AnimatedBuilder(
            animation: _cast,
            builder: (context, _) => IconButton(
              tooltip: _cast.hasCastSession
                  ? 'Casting — open cast controls'
                  : 'Cast media to TV',
              onPressed: _openCast,
              icon: Icon(
                _cast.hasCastSession ? Icons.cast_connected : Icons.cast,
                color: _cast.hasCastSession ? colorScheme.primary : null,
              ),
            ),
          ),
          IconButton(
            tooltip: _mode == _RemoteMode.trackpad
                ? 'Show remote buttons'
                : 'Open trackpad and air mouse',
            onPressed: () => _toggleMode(_RemoteMode.trackpad),
            icon: Icon(
              _mode == _RemoteMode.trackpad ? Icons.gamepad : Icons.touch_app,
            ),
          ),
          IconButton(
            tooltip: _mode == _RemoteMode.presenter
                ? 'Show remote buttons'
                : 'Open presenter mode',
            onPressed: () => _toggleMode(_RemoteMode.presenter),
            icon: Icon(
              _mode == _RemoteMode.presenter
                  ? Icons.present_to_all
                  : Icons.slideshow,
            ),
          ),
          IconButton(
            tooltip: 'Appearance settings',
            onPressed: _showAppearance,
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(Icons.tv, color: colorScheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _selectedDevice?.name ?? 'No TV selected',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              _remote.isConnected ? 'Connected' : 'Not connected',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: _isScanning ? 'Searching for TVs' : 'Find a TV',
                        onPressed: _isScanning ? null : _findTv,
                        icon: _isScanning
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.wifi_find),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Expanded(
                    child: switch (_mode) {
                      _RemoteMode.buttons => _buildButtons(colorScheme),
                      _RemoteMode.trackpad => _buildTrackpad(colorScheme),
                      _RemoteMode.presenter => _buildPresenter(colorScheme),
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildButtons(ColorScheme colorScheme) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _RoundControl(
                      label: 'Power',
                      icon: Icons.power_settings_new,
                      onPressed: () => _send(RemoteKey.power),
                      color: colorScheme.errorContainer,
                      foreground: colorScheme.onErrorContainer,
                    ),
                    _RoundControl(
                      label: 'Mute',
                      icon: Icons.volume_off_outlined,
                      onPressed: () => _send(RemoteKey.mute),
                    ),
                  ],
                ),
                const Spacer(),
                _DirectionPad(onPress: _send),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _RoundControl(
                      label: 'Back',
                      icon: Icons.arrow_back,
                      onPressed: () => _send(RemoteKey.back),
                    ),
                    _RoundControl(
                      label: 'Home',
                      icon: Icons.home_outlined,
                      onPressed: () => _send(RemoteKey.home),
                    ),
                    _RoundControl(
                      label: _voiceListening ? 'Listening' : 'Assistant',
                      icon: _voiceListening ? Icons.mic : Icons.mic_none,
                      onPressed: () {
                        if (!_voiceStarting) unawaited(_toggleVoice());
                      },
                      color: _voiceListening ? colorScheme.primary : null,
                      foreground: _voiceListening
                          ? colorScheme.onPrimary
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _RoundControl(
                      label: 'Volume down',
                      icon: Icons.remove,
                      onPressed: () => _send(RemoteKey.volumeDown),
                    ),
                    _RoundControl(
                      label: 'Play or pause',
                      icon: Icons.play_arrow,
                      onPressed: () => _send(RemoteKey.playPause),
                    ),
                    _RoundControl(
                      label: 'Volume up',
                      icon: Icons.add,
                      onPressed: () => _send(RemoteKey.volumeUp),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPresenter(ColorScheme colorScheme) {
    return Column(
      children: [
        Row(
          children: [
            Icon(Icons.timer_outlined, color: colorScheme.primary),
            const SizedBox(width: 8),
            Text(
              _formatDuration(_presenterElapsed),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const Spacer(),
            IconButton.filledTonal(
              tooltip: _presenterTimerRunning
                  ? 'Pause presentation timer'
                  : 'Start presentation timer',
              onPressed: _togglePresenterTimer,
              icon: Icon(
                _presenterTimerRunning ? Icons.pause : Icons.play_arrow,
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Reset presentation timer',
              onPressed:
                  _presenterElapsed == Duration.zero &&
                      !_presenterTimerRunning
                  ? null
                  : _resetPresenterTimer,
              icon: const Icon(Icons.restart_alt),
            ),
          ],
        ),
        if (_gyroAvailable)
          FilterChip(
            avatar: const Icon(Icons.screen_rotation, size: 18),
            label: const Text('Air flick'),
            selected: _gyroEnabled,
            onSelected: (selected) => setState(() => _gyroEnabled = selected),
          )
        else
          Text(
            'Presenter mode',
            style: Theme.of(context).textTheme.labelLarge,
          ),
        const SizedBox(height: 12),
        Expanded(
          child: PresenterPad(
            onKey: (key) => unawaited(_sendPadKey(key)),
            gyroscope: _gyroEnabled ? _gyroStream : null,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => unawaited(_sendPadKey(RemoteKey.pageUp)),
                icon: const Icon(Icons.skip_previous),
                label: const Text('Previous'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => unawaited(_sendPadKey(RemoteKey.pageDown)),
                icon: const Icon(Icons.skip_next),
                label: const Text('Next'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _RoundControl(
              label: 'Back',
              icon: Icons.arrow_back,
              onPressed: () => _send(RemoteKey.back),
            ),
            _RoundControl(
              label: 'Play or pause',
              icon: Icons.play_arrow,
              onPressed: () => _send(RemoteKey.playPause),
            ),
            _RoundControl(
              label: 'Home',
              icon: Icons.home_outlined,
              onPressed: () => _send(RemoteKey.home),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTrackpad(ColorScheme colorScheme) {
    return Column(
      children: [
        if (_gyroAvailable)
          FilterChip(
            avatar: const Icon(Icons.screen_rotation, size: 18),
            label: const Text('Air mouse'),
            selected: _gyroEnabled,
            onSelected: (selected) => setState(() => _gyroEnabled = selected),
          )
        else
          Text(
            'Touch trackpad',
            style: Theme.of(context).textTheme.labelLarge,
          ),
        const SizedBox(height: 12),
        Expanded(
          child: InputPad(
            onKey: (key) => unawaited(_sendPadKey(key)),
            gyroscope: _gyroEnabled ? _gyroStream : null,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _RoundControl(
              label: 'Back',
              icon: Icons.arrow_back,
              onPressed: () => _send(RemoteKey.back),
            ),
            const SizedBox(width: 18),
            _RoundControl(
              label: 'Home',
              icon: Icons.home_outlined,
              onPressed: () => _send(RemoteKey.home),
            ),
          ],
        ),
      ],
    );
  }
}

class _DirectionPad extends StatelessWidget {
  const _DirectionPad({required this.onPress});

  final ValueChanged<RemoteKey> onPress;

  @override
  Widget build(BuildContext context) {
    final buttons = <Widget>[
      const SizedBox.shrink(),
      _PadButton(label: 'Up', icon: Icons.keyboard_arrow_up, onPressed: () => onPress(RemoteKey.dpadUp)),
      const SizedBox.shrink(),
      _PadButton(label: 'Left', icon: Icons.keyboard_arrow_left, onPressed: () => onPress(RemoteKey.dpadLeft)),
      _PadButton(label: 'Select', icon: Icons.circle, onPressed: () => onPress(RemoteKey.dpadCenter), filled: true),
      _PadButton(label: 'Right', icon: Icons.keyboard_arrow_right, onPressed: () => onPress(RemoteKey.dpadRight)),
      const SizedBox.shrink(),
      _PadButton(label: 'Down', icon: Icons.keyboard_arrow_down, onPressed: () => onPress(RemoteKey.dpadDown)),
      const SizedBox.shrink(),
    ];

    return SizedBox(
      width: 252,
      height: 252,
      child: GridView.count(
        crossAxisCount: 3,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: buttons,
      ),
    );
  }
}

class _PadButton extends StatelessWidget {
  const _PadButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.filled = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      child: IconButton(
        tooltip: label,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: filled ? colorScheme.primary : colorScheme.surfaceContainerHighest,
          foregroundColor: filled ? colorScheme.onPrimary : colorScheme.onSurface,
          shape: const CircleBorder(),
        ),
        icon: Icon(icon, size: filled ? 18 : 34),
      ),
    );
  }
}

class _RoundControl extends StatelessWidget {
  const _RoundControl({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.color,
    this.foreground,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? color;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          tooltip: label,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            minimumSize: const Size(54, 54),
            backgroundColor: color,
            foregroundColor: foreground,
          ),
          icon: Icon(icon),
        ),
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 88),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
      ],
    );
  }
}