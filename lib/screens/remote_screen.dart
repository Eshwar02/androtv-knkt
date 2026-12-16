import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_settings.dart';
import '../input/game_joystick.dart';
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
import '../ui/liquid_glass.dart';
import 'apps_screen.dart';
import 'cast_screen.dart';
import 'keyboard_screen.dart';

enum _RemoteMode { buttons, trackpad, presenter, games }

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
  StreamSubscription<IncomingTvMessage>? _incomingSub;
  bool _imeActive = false;
  String? _lastAutoKeyboardKey;
  RemoteKey? _joystickDirection;
  final Set<RemoteKey> _heldGameKeys = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _incomingSub = _remote.incomingMessages.listen((message) {
      if (!mounted) return;
      if (message.imeActive && !_imeActive) {
        setState(() => _imeActive = true);
      }
      if (!message.imeShowRequest) return;
      final key = '${message.imeLabel ?? ''}|${message.imeFieldCounter ?? ''}';
      if (key == _lastAutoKeyboardKey) return;
      _lastAutoKeyboardKey = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_remote.isConnected) return;
        final route = ModalRoute.of(context);
        if (route != null && route.isCurrent) _openKeyboard();
      });
    });
    unawaited(_checkGyroscope());
  }

  Future<void> _checkGyroscope() async {
    final available = await _sensor.hasGyroscope();
    if (mounted) setState(() => _gyroAvailable = available);
  }

  void _setMode(_RemoteMode mode) {
    if (_mode == mode) return;
    if (_mode == _RemoteMode.games) _releaseGameplay();
    if (_voiceListening) unawaited(_stopVoice());
    setState(() {
      _mode = mode;
      if (mode == _RemoteMode.buttons) _gyroEnabled = false;
      if (mode != _RemoteMode.presenter) {
        _presenterTicker?.cancel();
        _presenterTicker = null;
        _presenterTimerRunning = false;
      }
    });
    unawaited(
      SystemControl.setKeepScreenOn(
        mode == _RemoteMode.presenter || mode == _RemoteMode.games,
      ),
    );
  }

  void _openKeyboard() {
    if (!_remote.isConnected) {
      _hintInputOnce('Connect to your TV before using the phone keyboard.');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => KeyboardScreen(remote: _remote),
      ),
    );
  }

  void _openApps() {
    if (!_remote.isConnected) {
      _hintInputOnce('Connect to your TV before opening apps.');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => AppsScreen(remote: _remote),
      ),
    );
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
      _releaseGameplay();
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

  Future<void> _gameKeyDown(RemoteKey key) async {
    if (!_remote.isConnected) {
      _hintInputOnce('Find and pair with a TV before using the remote.');
      return;
    }
    if (!_heldGameKeys.add(key)) return;
    HapticFeedback.selectionClick();
    try {
      await _remote.send(key, direction: RemoteDirection.startLong);
    } catch (error) {
      _heldGameKeys.remove(key);
      _hintInputOnce('Game control failed: $error');
    }
  }

  Future<void> _gameKeyUp(RemoteKey key) async {
    if (!_heldGameKeys.remove(key)) return;
    if (!_remote.isConnected) return;
    try {
      await _remote.send(key, direction: RemoteDirection.endLong);
    } catch (_) {
      // Connection may have closed while the button was held.
    }
  }

  void _onJoystickDirection(RemoteKey? next) {
    if (_joystickDirection == next) return;
    final previous = _joystickDirection;
    _joystickDirection = next;
    if (previous != null) unawaited(_gameKeyUp(previous));
    if (next != null) unawaited(_gameKeyDown(next));
  }

  void _releaseGameplay() {
    _joystickDirection = null;
    for (final key in _heldGameKeys.toList()) {
      unawaited(_gameKeyUp(key));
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
    setState(() {
      _selectedDevice = device;
      _imeActive = false;
      _lastAutoKeyboardKey = null;
    });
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
    _releaseGameplay();
    _incomingSub?.cancel();
    _voiceTimeout?.cancel();
    _presenterTicker?.cancel();
    unawaited(_voiceSubscription?.cancel());
    unawaited(_voice.stopCapture().then((_) => _remote.dispose()));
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
    final theme = Theme.of(context);
    final palette = LiquidGlassPalette.of(context);
    return LiquidGlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          title: const Text('TV Remote'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: AnimatedBuilder(
                animation: _cast,
                builder: (context, _) {
                  final active = _cast.hasCastSession;
                  final tone = active ? GlassTone.purple : GlassTone.neutral;
                  return GlassButton(
                    tooltip: active
                        ? 'Casting — open cast controls'
                        : 'Cast media to TV',
                    semanticLabel: active
                        ? 'Casting — open cast controls'
                        : 'Cast media to TV',
                    tone: tone,
                    borderRadius: BorderRadius.circular(999),
                    constraints: const BoxConstraints.tightFor(
                      width: 38,
                      height: 38,
                    ),
                    onPressed: _openCast,
                    child: Icon(
                      active ? Icons.cast_connected : Icons.cast,
                      size: 20,
                      color: palette.foregroundFor(tone: tone),
                    ),
                  );
                },
              ),
            ),
            _appBarGlassButton(
              tooltip: 'Apps on TV',
              icon: Icons.apps,
              onPressed: _openApps,
            ),
            _appBarGlassButton(
              tooltip: 'Appearance settings',
              icon: Icons.tune,
              onPressed: _showAppearance,
            ),
            _appBarGlassButton(
              tooltip: _imeActive
                  ? 'TV text field active — open phone keyboard'
                  : 'Type on TV with phone keyboard',
              icon: Icons.keyboard,
              tone: _imeActive ? GlassTone.orange : GlassTone.neutral,
              onPressed: _openKeyboard,
            ),
            const SizedBox(width: 4),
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
                        GlassSurface(
                          borderRadius: BorderRadius.circular(14),
                          padding: const EdgeInsets.all(9),
                          child: Icon(
                            Icons.tv,
                            color: palette.purple,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _selectedDevice?.name ?? 'No TV selected',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: palette.text,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                _remote.isConnected
                                    ? 'Connected'
                                    : 'Not connected',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: _remote.isConnected
                                      ? palette.orange
                                      : palette.mutedText,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GlassButton(
                          tooltip:
                              _isScanning ? 'Searching for TVs' : 'Find a TV',
                          semanticLabel:
                              _isScanning ? 'Searching for TVs' : 'Find a TV',
                          tone: GlassTone.purple,
                          borderRadius: BorderRadius.circular(999),
                          constraints: const BoxConstraints.tightFor(
                            width: 46,
                            height: 46,
                          ),
                          onPressed: _isScanning ? null : _findTv,
                          child: _isScanning
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  Icons.wifi_find,
                                  color: palette.foregroundFor(
                                    tone: GlassTone.purple,
                                  ),
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildModeSelector(palette),
                    const SizedBox(height: 8),
                    _buildKeyboardBanner(palette),
                    const SizedBox(height: 10),
                    Expanded(
                      child: switch (_mode) {
                        _RemoteMode.buttons => _buildButtons(palette),
                        _RemoteMode.trackpad => _buildTrackpad(palette),
                        _RemoteMode.presenter => _buildPresenter(palette),
                        _RemoteMode.games => _buildGames(palette),
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _appBarGlassButton({
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    GlassTone tone = GlassTone.neutral,
  }) {
    final palette = LiquidGlassPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: GlassButton(
        tooltip: tooltip,
        semanticLabel: tooltip,
        tone: tone,
        borderRadius: BorderRadius.circular(999),
        constraints: const BoxConstraints.tightFor(width: 38, height: 38),
        onPressed: onPressed,
        child: Icon(
          icon,
          size: 20,
          color: palette.foregroundFor(tone: tone),
        ),
      ),
    );
  }

  Widget _buildModeSelector(LiquidGlassPalette palette) {
    const modes = [
      (_RemoteMode.buttons, 'Remote', Icons.gamepad_outlined),
      (_RemoteMode.trackpad, 'Trackpad', Icons.touch_app),
      (_RemoteMode.presenter, 'Presenter', Icons.slideshow),
      (_RemoteMode.games, 'Games', Icons.sports_esports),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final entry in modes)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Builder(
                builder: (context) {
                  final selected = _mode == entry.$1;
                  final tone = selected ? GlassTone.purple : GlassTone.neutral;
                  final foreground = palette.foregroundFor(tone: tone);
                  return GlassButton(
                    tooltip: entry.$2,
                    semanticLabel: entry.$2,
                    tone: tone,
                    borderRadius: BorderRadius.circular(999),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    constraints: const BoxConstraints(minHeight: 40),
                    onPressed: () => _setMode(entry.$1),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(entry.$3, size: 17, color: foreground),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 150),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              entry.$2,
                              maxLines: 1,
                              softWrap: false,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.copyWith(
                                    color: foreground,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                  ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildKeyboardBanner(LiquidGlassPalette palette) {
    final active = _imeActive && _remote.isConnected;
    final tone = active ? GlassTone.orange : GlassTone.neutral;
    final foreground = palette.foregroundFor(tone: tone);
    final message = active
        ? 'TV text field active — tap to type'
        : 'Type on TV with your phone keyboard';
    return Semantics(
      button: true,
      label: message,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _openKeyboard,
        child: GlassSurface(
          borderRadius: BorderRadius.circular(18),
          tone: tone,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.keyboard, size: 19, color: foreground),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  softWrap: true,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: foreground,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                        height: 1.2,
                      ),
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: foreground),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildButtons(LiquidGlassPalette palette) {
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
                      shortLabel: 'Power',
                      icon: Icons.power_settings_new,
                      tone: GlassTone.orange,
                      onPressed: () => _send(RemoteKey.power),
                    ),
                    _RoundControl(
                      label: 'Mute',
                      shortLabel: 'Mute',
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
                      shortLabel: 'Back',
                      icon: Icons.arrow_back,
                      onPressed: () => _send(RemoteKey.back),
                    ),
                    _RoundControl(
                      label: 'Home',
                      shortLabel: 'Home',
                      icon: Icons.home_outlined,
                      onPressed: () => _send(RemoteKey.home),
                    ),
                    _RoundControl(
                      label: _voiceListening ? 'Listening' : 'Assistant',
                      shortLabel: _voiceListening ? 'Live' : 'Voice',
                      icon: _voiceListening ? Icons.mic : Icons.mic_none,
                      tone:
                          _voiceListening ? GlassTone.purple : GlassTone.orange,
                      onPressed: () {
                        if (!_voiceStarting) unawaited(_toggleVoice());
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _RoundControl(
                      label: 'Volume down',
                      shortLabel: 'Vol−',
                      icon: Icons.remove,
                      onPressed: () => _send(RemoteKey.volumeDown),
                    ),
                    _RoundControl(
                      label: 'Play or pause',
                      shortLabel: 'Play',
                      icon: Icons.play_arrow,
                      onPressed: () => _send(RemoteKey.playPause),
                    ),
                    _RoundControl(
                      label: 'Volume up',
                      shortLabel: 'Vol+',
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

  Widget _buildPresenter(LiquidGlassPalette palette) {
    return Column(
      children: [
        Row(
          children: [
            Icon(Icons.timer_outlined, color: palette.orange),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _formatDuration(_presenterElapsed),
                  maxLines: 1,
                  softWrap: false,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: palette.text,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ),
            const Spacer(),
            GlassButton(
              tooltip: _presenterTimerRunning
                  ? 'Pause presentation timer'
                  : 'Start presentation timer',
              tone:
                  _presenterTimerRunning ? GlassTone.purple : GlassTone.neutral,
              borderRadius: BorderRadius.circular(999),
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: _togglePresenterTimer,
              child: Icon(
                _presenterTimerRunning ? Icons.pause : Icons.play_arrow,
                size: 21,
                color: palette.foregroundFor(
                  tone: _presenterTimerRunning
                      ? GlassTone.purple
                      : GlassTone.neutral,
                ),
              ),
            ),
            const SizedBox(width: 8),
            GlassButton(
              tooltip: 'Reset presentation timer',
              borderRadius: BorderRadius.circular(999),
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed:
                  _presenterElapsed == Duration.zero && !_presenterTimerRunning
                      ? null
                      : _resetPresenterTimer,
              child: Icon(Icons.restart_alt, size: 21, color: palette.text),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (_gyroAvailable)
          FilterChip(
            avatar: const Icon(Icons.screen_rotation, size: 18),
            label: const Text('Air flick'),
            selected: _gyroEnabled,
            onSelected: (selected) => setState(() => _gyroEnabled = selected),
          )
        else
          Text(
            'Presenter',
            maxLines: 1,
            softWrap: false,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: palette.mutedText),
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
              child: GlassButton(
                tooltip: 'Previous slide',
                onPressed: () => unawaited(_sendPadKey(RemoteKey.pageUp)),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minHeight: 52),
                child: SizedBox(
                  height: 52,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.skip_previous,
                              size: 19,
                              color: palette.text,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Prev',
                              maxLines: 1,
                              softWrap: false,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.copyWith(
                                    color: palette.text,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: GlassButton(
                tooltip: 'Next slide',
                tone: GlassTone.purple,
                onPressed: () => unawaited(_sendPadKey(RemoteKey.pageDown)),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minHeight: 52),
                child: SizedBox(
                  height: 52,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.skip_next,
                              size: 19,
                              color: palette.foregroundFor(
                                tone: GlassTone.purple,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Next',
                              maxLines: 1,
                              softWrap: false,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelLarge
                                  ?.copyWith(
                                    color: palette.foregroundFor(
                                      tone: GlassTone.purple,
                                    ),
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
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
              shortLabel: 'Back',
              icon: Icons.arrow_back,
              onPressed: () => _send(RemoteKey.back),
            ),
            _RoundControl(
              label: 'Play or pause',
              shortLabel: 'Play',
              icon: Icons.play_arrow,
              onPressed: () => _send(RemoteKey.playPause),
            ),
            _RoundControl(
              label: 'Home',
              shortLabel: 'Home',
              icon: Icons.home_outlined,
              onPressed: () => _send(RemoteKey.home),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTrackpad(LiquidGlassPalette palette) {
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
            'Trackpad',
            maxLines: 1,
            softWrap: false,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: palette.mutedText),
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
              shortLabel: 'Back',
              icon: Icons.arrow_back,
              onPressed: () => _send(RemoteKey.back),
            ),
            const SizedBox(width: 18),
            _RoundControl(
              label: 'Home',
              shortLabel: 'Home',
              icon: Icons.home_outlined,
              onPressed: () => _send(RemoteKey.home),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildGames(LiquidGlassPalette palette) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GlassButton(
              tooltip: 'Back',
              borderRadius: BorderRadius.circular(999),
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: () => _send(RemoteKey.back),
              child: Icon(Icons.arrow_back, size: 21, color: palette.text),
            ),
            const SizedBox(width: 8),
            GlassButton(
              tooltip: 'Home',
              borderRadius: BorderRadius.circular(999),
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: () => _send(RemoteKey.home),
              child: Icon(
                Icons.home_outlined,
                size: 21,
                color: palette.text,
              ),
            ),
            const SizedBox(width: 8),
            GlassButton(
              tooltip: 'Play or pause',
              tone: GlassTone.purple,
              borderRadius: BorderRadius.circular(999),
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              onPressed: () => _send(RemoteKey.playPause),
              child: Icon(
                Icons.play_arrow,
                size: 21,
                color: palette.foregroundFor(tone: GlassTone.purple),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final side = math.min(
                constraints.maxWidth * 0.46,
                constraints.maxHeight - 28,
              );
              final joystickSize = side.clamp(72.0, 230.0);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GameJoystick(
                            size: joystickSize,
                            onDirectionChanged: _onJoystickDirection,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Joystick',
                            maxLines: 1,
                            softWrap: false,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: palette.mutedText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: constraints.maxWidth < 350 ? 4 : 12),
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _buildGameButtons(palette),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Hold buttons for continuous play · Joystick = D-pad',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: palette.mutedText,
            height: 1.2,
          ),
        ),
      ],
    );
  }

  Widget _buildGameButtons(LiquidGlassPalette palette) {
    Widget hold(
      String label,
      RemoteKey key, {
      String? semanticLabel,
      double width = 52,
      double height = 52,
      Color? color,
    }) {
      return _GameButton(
        label: label,
        semanticLabel: semanticLabel,
        width: width,
        height: height,
        color: color,
        onDown: () => unawaited(_gameKeyDown(key)),
        onUp: () => unawaited(_gameKeyUp(key)),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            hold('L1', RemoteKey.buttonL1, semanticLabel: 'Left bumper'),
            const SizedBox(width: 16),
            hold('R1', RemoteKey.buttonR1, semanticLabel: 'Right bumper'),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            hold('L2', RemoteKey.buttonL2, semanticLabel: 'Left trigger'),
            const SizedBox(width: 16),
            hold('R2', RemoteKey.buttonR2, semanticLabel: 'Right trigger'),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: 172,
          height: 136,
          child: Stack(
            children: [
              Positioned(
                left: 60,
                top: 0,
                child: hold(
                  'Y',
                  RemoteKey.buttonY,
                  semanticLabel: 'Game button Y',
                  color: const Color(0xFFFFB300),
                ),
              ),
              Positioned(
                left: 0,
                top: 42,
                child: hold(
                  'X',
                  RemoteKey.buttonX,
                  semanticLabel: 'Game button X',
                  color: const Color(0xFF42A5F5),
                ),
              ),
              Positioned(
                right: 0,
                top: 42,
                child: hold(
                  'B',
                  RemoteKey.buttonB,
                  semanticLabel: 'Game button B',
                  color: const Color(0xFFEF5350),
                ),
              ),
              Positioned(
                left: 60,
                bottom: 0,
                child: hold(
                  'A',
                  RemoteKey.buttonA,
                  semanticLabel: 'Game button A',
                  color: const Color(0xFF66BB6A),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            hold(
              'Sel',
              RemoteKey.buttonSelect,
              semanticLabel: 'Select button',
              width: 72,
              height: 38,
            ),
            const SizedBox(width: 12),
            hold(
              'Start',
              RemoteKey.buttonStart,
              semanticLabel: 'Start button',
              width: 72,
              height: 38,
            ),
          ],
        ),
      ],
    );
  }
}

class _GameButton extends StatefulWidget {
  const _GameButton({
    required this.label,
    required this.onDown,
    required this.onUp,
    this.semanticLabel,
    this.width = 52,
    this.height = 52,
    this.color,
  });

  final String label;
  final String? semanticLabel;
  final VoidCallback onDown;
  final VoidCallback onUp;
  final double width;
  final double height;
  final Color? color;

  @override
  State<_GameButton> createState() => _GameButtonState();
}

class _GameButtonState extends State<_GameButton> {
  bool _pressed = false;

  void _down() {
    if (_pressed) return;
    setState(() => _pressed = true);
    widget.onDown();
  }

  void _up() {
    if (!_pressed) return;
    setState(() => _pressed = false);
    widget.onUp();
  }

  @override
  void dispose() {
    if (_pressed) widget.onUp();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidGlassPalette.of(context);
    final foreground = palette.foregroundFor(accent: widget.color);
    return Semantics(
      button: true,
      label: widget.semanticLabel ?? widget.label,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _down(),
        onPointerUp: (_) => _up(),
        onPointerCancel: (_) => _up(),
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1,
          duration: const Duration(milliseconds: 70),
          curve: Curves.easeOut,
          child: GlassSurface(
            borderRadius: BorderRadius.circular(widget.height / 2),
            pressed: _pressed,
            customAccent: widget.color,
            child: SizedBox(
              width: widget.width,
              height: widget.height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      softWrap: false,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                            color: foreground,
                          ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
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
      _PadButton(
          label: 'Up',
          icon: Icons.keyboard_arrow_up,
          onPressed: () => onPress(RemoteKey.dpadUp)),
      const SizedBox.shrink(),
      _PadButton(
          label: 'Left',
          icon: Icons.keyboard_arrow_left,
          onPressed: () => onPress(RemoteKey.dpadLeft)),
      _PadButton(
          label: 'Select',
          icon: Icons.circle,
          onPressed: () => onPress(RemoteKey.dpadCenter),
          filled: true),
      _PadButton(
          label: 'Right',
          icon: Icons.keyboard_arrow_right,
          onPressed: () => onPress(RemoteKey.dpadRight)),
      const SizedBox.shrink(),
      _PadButton(
          label: 'Down',
          icon: Icons.keyboard_arrow_down,
          onPressed: () => onPress(RemoteKey.dpadDown)),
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
    final palette = LiquidGlassPalette.of(context);
    final tone = filled ? GlassTone.purple : GlassTone.neutral;
    return Center(
      child: GlassButton(
        tooltip: label,
        semanticLabel: label,
        tone: tone,
        borderRadius: BorderRadius.circular(999),
        constraints: const BoxConstraints.tightFor(width: 66, height: 66),
        onPressed: onPressed,
        child: Icon(
          icon,
          size: filled ? 20 : 34,
          color: palette.foregroundFor(tone: tone),
        ),
      ),
    );
  }
}

class _RoundControl extends StatelessWidget {
  const _RoundControl({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.shortLabel,
    this.tone = GlassTone.neutral,
  });

  final String label;
  final String? shortLabel;
  final IconData icon;
  final VoidCallback onPressed;
  final GlassTone tone;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidGlassPalette.of(context);
    final foreground = palette.foregroundFor(tone: tone);
    final displayLabel = shortLabel ?? label;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassButton(
          tooltip: label,
          semanticLabel: label,
          tone: tone,
          borderRadius: BorderRadius.circular(999),
          constraints: const BoxConstraints.tightFor(width: 58, height: 58),
          onPressed: onPressed,
          child: Icon(icon, size: 25, color: foreground),
        ),
        const SizedBox(height: 5),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 86),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              displayLabel,
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: palette.text,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
            ),
          ),
        ),
      ],
    );
  }
}
