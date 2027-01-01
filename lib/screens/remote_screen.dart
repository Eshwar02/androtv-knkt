import 'dart:async';
import 'dart:io' show HandshakeException, Platform, TlsException;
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
import '../services/paired_tv_store.dart';
import '../services/system_control.dart';
import '../services/tv_discovery.dart';
import '../services/tv_name_store.dart';
import '../services/voice_input.dart';
import '../ui/haptics.dart';
import '../ui/liquid_glass.dart';
import '../ui/remote_controls.dart';
import 'apps_screen.dart';
import 'cast_screen.dart';
import 'keyboard_screen.dart';

enum _RemoteMode { buttons, trackpad, presenter, games }

class RemoteScreen extends StatefulWidget {
  const RemoteScreen({
    required this.settings,
    this.discovery,
    this.remote,
    this.autoDiscover,
    this.initialDiscovery,
    super.key,
  });

  final AppSettings settings;

  /// Optional overrides used by tests.
  final TvDiscovery? discovery;
  final GoogleTvRemoteClient? remote;

  /// Defaults to true on Android, where the app runs and mDNS is available.
  final bool? autoDiscover;

  /// A scan already started by the welcome screen.
  final Future<List<TvDevice>>? initialDiscovery;

  @override
  State<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends State<RemoteScreen>
    with WidgetsBindingObserver {
  late final TvDiscovery _discovery = widget.discovery ?? TvDiscovery();
  late final GoogleTvRemoteClient _remote =
      widget.remote ?? GoogleTvRemoteClient();
  late final bool _ownsRemote = widget.remote == null;
  final _sensor = SensorInput();
  final _voice = VoiceInput();
  final _cast = CastController();
  late final Stream<GyroSample> _gyroStream = _sensor.gyroscope();
  TvDevice? _selectedDevice;
  bool _isScanning = false;
  bool _pairingInProgress = false;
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
  StreamSubscription<RemoteConnectionState>? _connectionSub;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _foreground = true;
  bool _autoReconnect = false;
  DateTime? _pausedAt;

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
    _connectionSub = _remote.connectionStream.listen(_onConnectionChanged);
    unawaited(_checkGyroscope());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final autoDiscover = widget.initialDiscovery != null ||
          (widget.autoDiscover ?? Platform.isAndroid);
      if (autoDiscover) unawaited(_scanForTvs(automatic: true));
    });
  }

  void _onConnectionChanged(RemoteConnectionState state) {
    if (!mounted) return;
    if (state == RemoteConnectionState.connected) {
      _autoReconnect = true;
      _reconnectAttempt = 0;
      _cancelReconnectTimer();
    } else if (state == RemoteConnectionState.disconnected &&
        _autoReconnect &&
        _foreground &&
        _selectedDevice != null) {
      _scheduleReconnect();
    }
    setState(() {});
  }

  void _cancelReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _scheduleReconnect() {
    if (_reconnectTimer != null ||
        !_foreground ||
        !_autoReconnect ||
        _selectedDevice == null) {
      return;
    }
    const delays = [1, 2, 4, 8, 12];
    final seconds = delays[math.min(_reconnectAttempt, delays.length - 1)];
    _reconnectTimer = Timer(Duration(seconds: seconds), () {
      _reconnectTimer = null;
      if (!mounted || !_foreground || !_autoReconnect) return;
      _reconnectAttempt = math.min(_reconnectAttempt + 1, delays.length - 1);
      unawaited(_attemptReconnect());
    });
  }

  Future<void> _attemptReconnect() async {
    final device = _selectedDevice;
    if (device == null) return;
    final ok = await _remote.ensureConnected();
    if (ok || !mounted) return;
    if (_requiresPairing(_remote.lastConnectionFailure)) {
      _cancelReconnectTimer();
      if (!_pairingInProgress) {
        await _pairWithTv(device);
      }
      return;
    }
    if (mounted && _foreground && _autoReconnect) {
      _scheduleReconnect();
    }
  }

  static bool _requiresPairing(Object? failure) =>
      failure is PairingRequiredException ||
      failure is HandshakeException ||
      failure is TlsException;

  Future<void> _handlePairingRequired() async {
    final device = _selectedDevice;
    if (device == null) {
      _hintInputOnce('Find and pair with a TV before using the remote.');
      return;
    }
    if (_pairingInProgress) return;
    _cancelReconnectTimer();
    await _pairWithTv(device);
  }

  Future<void> _validateAndReconnect({bool force = false}) async {
    final connected = await _remote.validateConnection(
      staleAfter: force ? Duration.zero : const Duration(seconds: 45),
    );
    if (!mounted) return;
    if (connected) return;
    if (!_foreground || !_autoReconnect) return;
    if (_requiresPairing(_remote.lastConnectionFailure)) {
      await _handlePairingRequired();
      return;
    }
    _scheduleReconnect();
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
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _foreground = false;
      _pausedAt ??= DateTime.now();
      _cancelReconnectTimer();
      _releaseGameplay();
      unawaited(_stopVoice());
      if (_presenterTimerRunning) _togglePresenterTimer();
    } else if (state == AppLifecycleState.resumed) {
      _foreground = true;
      final pausedAt = _pausedAt;
      _pausedAt = null;
      if (_autoReconnect && _selectedDevice != null) {
        final suspendedFor = pausedAt == null
            ? Duration.zero
            : DateTime.now().difference(pausedAt);
        unawaited(
          _validateAndReconnect(
            force: suspendedFor >= const Duration(seconds: 2),
          ),
        );
      }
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
    } on RemoteConnectionException catch (error) {
      _hintInputOnce(error.message);
    } on PairingRequiredException {
      await _handlePairingRequired();
    } catch (error) {
      _hintInputOnce('Command failed: $error');
    }
  }

  Future<void> _gameKeyDown(RemoteKey key) async {
    if (_heldGameKeys.contains(key)) return;
    Haptics.tap();
    if (!_remote.isConnected) {
      _hintInputOnce('Find and pair with a TV before using the remote.');
      return;
    }
    _heldGameKeys.add(key);
    try {
      await _remote.send(key, direction: RemoteDirection.startLong);
    } on PairingRequiredException {
      _heldGameKeys.remove(key);
      await _handlePairingRequired();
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

  Future<void> _findTv() => _scanForTvs(automatic: false);

  Future<void> _scanForTvs({required bool automatic}) async {
    if (_isScanning) return;
    setState(() => _isScanning = true);
    try {
      List<TvDevice> exposed = const [];
      Object? discoveryError;
      try {
        exposed = await ((automatic ? widget.initialDiscovery : null) ??
            _discovery.discover(
              scanDuration: automatic
                  ? const Duration(seconds: 3)
                  : const Duration(seconds: 4),
            ));
      } catch (error) {
        discoveryError = error;
      }
      if (!mounted) return;
      final resolved = await TvNameStore.resolveAll(exposed);
      final devices = <TvDevice>[];
      for (final device in resolved) {
        devices.add(await _reconcilePairedDevice(device));
      }
      if (!mounted) return;

      final paired = <TvDevice>[];
      for (final device in devices) {
        if (await _remote.isPaired(device.host)) paired.add(device);
      }
      if (!mounted) return;

      TvDevice? selected;
      if (automatic) {
        if (paired.isNotEmpty) {
          selected = await _preferredPairedDevice(paired);
        }
        // mDNS can be blocked by some routers. The last paired TV can still be
        // reached directly at its saved address.
        selected ??= await _recentPairedDevice();
      }
      if (selected == null) {
        if (devices.isEmpty) {
          if (discoveryError != null) {
            _showMessage('Discovery failed: $discoveryError');
          } else if (!automatic) {
            _showMessage(
              'No Android TV Remote devices found on this network.',
            );
          }
          return;
        }
        if (mounted) {
          final route = ModalRoute.of(context);
          if (route != null && !route.isCurrent) return;
        }
        selected = await _showDeviceChooser(devices, paired);
      }
      if (selected != null) {
        if (mounted) setState(() => _isScanning = false);
        await _connect(selected);
      }
    } catch (error) {
      if (mounted) _showMessage('Discovery failed: $error');
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  Future<TvDevice?> _recentPairedDevice() async {
    final recent = await PairedTvStore.mostRecent();
    if (recent == null) return null;
    if (!await _remote.isPaired(recent.host)) return null;
    final name = await TvNameStore.resolveName(
      recent.host,
      recent.displayName,
    );
    return recent.toDevice().copyWith(name: name);
  }

  Future<TvDevice> _reconcilePairedDevice(TvDevice device) async {
    final record = await PairedTvStore.findMatch(device);
    if (record == null) return device;
    if (record.host != device.host) {
      await _remote.adoptCredentials(
        fromHost: record.host,
        toHost: device.host,
      );
      await TvNameStore.move(record.host, device.host);
      await PairedTvStore.updateHost(record.host, device);
    }
    final customName = await TvNameStore.read(device.host);
    if (customName != null && customName.isNotEmpty) {
      return device.copyWith(name: customName);
    }
    if (record.displayName.isNotEmpty) {
      return device.copyWith(name: record.displayName);
    }
    return device;
  }

  Future<TvDevice> _preferredPairedDevice(List<TvDevice> paired) async {
    final recent = await PairedTvStore.mostRecent();
    if (recent != null) {
      for (final device in paired) {
        if (device.host == recent.host ||
            device.identityName.toLowerCase() ==
                recent.serviceName.toLowerCase()) {
          return device;
        }
      }
    }
    return paired.first;
  }

  Future<TvDevice?> _showDeviceChooser(
    List<TvDevice> devices,
    List<TvDevice> paired,
  ) {
    final pairedHosts = {for (final device in paired) device.host};
    return showModalBottomSheet<TvDevice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('Choose a TV')),
              for (final device in devices)
                ListTile(
                  leading: Icon(
                    pairedHosts.contains(device.host)
                        ? Icons.tv_rounded
                        : Icons.tv_outlined,
                  ),
                  title: Text(
                    device.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    pairedHosts.contains(device.host)
                        ? 'Paired · ${device.host}'
                        : device.host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    Haptics.tap();
                    Navigator.pop(context, device);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _connect(TvDevice device) async {
    _autoReconnect = false;
    _cancelReconnectTimer();
    _reconnectAttempt = 0;
    setState(() {
      _selectedDevice = device;
      _imeActive = false;
      _lastAutoKeyboardKey = null;
    });
    final wasPaired = await _remote.isPaired(device.host);
    if (!mounted) return;
    try {
      await _remote.connect(device);
      await PairedTvStore.remember(device);
      if (mounted) {
        _autoReconnect = true;
        _reconnectAttempt = 0;
        setState(() {});
        _showMessage('Connected to ${device.name}.');
      }
    } on PairingRequiredException {
      if (mounted) await _pairWithTv(device);
    } catch (error) {
      if (_requiresPairing(error)) {
        if (mounted) await _pairWithTv(device);
        return;
      }
      if (mounted) {
        if (wasPaired) {
          _autoReconnect = true;
          _scheduleReconnect();
        }
        _showMessage('Could not connect: $error');
      }
    }
  }

  Future<void> _renameTv() async {
    final device = _selectedDevice;
    if (device == null) return;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => _RenameTvDialog(initialName: device.name),
    );
    if (!mounted) return;
    final name = result?.trim();
    if (name == null || name.isEmpty) return;
    final current = _selectedDevice;
    if (current == null) return;
    await TvNameStore.save(current, name);
    await PairedTvStore.rename(current, name);
    _remote.renameDevice(name);
    if (!mounted) return;
    setState(() => _selectedDevice = current.copyWith(name: name));
    _showMessage('Renamed TV to $name.');
  }

  Future<void> _pairWithTv(TvDevice device) async {
    if (_pairingInProgress) return;
    _pairingInProgress = true;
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
          builder: (context) => _PairingCodeDialog(deviceName: device.name),
        );

        if (pairingCode == null) {
          await _remote.cancelPairing();
          _cancelReconnectTimer();
          if (mounted) setState(() => _autoReconnect = false);
          return;
        }

        try {
          await _remote.finishPairing(pairingCode);
          await PairedTvStore.remember(device);
          if (mounted) {
            _autoReconnect = true;
            _reconnectAttempt = 0;
            _cancelReconnectTimer();
            setState(() {});
            _showMessage('Paired with ${device.name}.');
          }
          return;
        } on InvalidPairingCodeException {
          if (mounted) _showMessage('That code did not match. Try again.');
        }
      }
    } catch (error) {
      await _remote.cancelPairing();
      if (mounted) _showMessage('Pairing failed: $error');
    } finally {
      _pairingInProgress = false;
    }
  }

  Future<void> _send(RemoteKey key) async {
    try {
      await _remote.send(key);
    } on StateError {
      _showMessage('Find and pair with a TV before using the remote.');
    } on RemoteConnectionException catch (error) {
      _showMessage(error.message);
    } on PairingRequiredException {
      await _handlePairingRequired();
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
                  Haptics.tap();
                  widget.settings.setThemeMode(selection.first);
                },
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('High contrast'),
                value: widget.settings.highContrast,
                onChanged: (value) {
                  Haptics.tap();
                  widget.settings.setHighContrast(value);
                },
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
    _autoReconnect = false;
    _cancelReconnectTimer();
    _connectionSub?.cancel();
    _releaseGameplay();
    _incomingSub?.cancel();
    _voiceTimeout?.cancel();
    _presenterTicker?.cancel();
    unawaited(_voiceSubscription?.cancel());
    unawaited(
      _voice.stopCapture().then((_) {
        if (_ownsRemote) _remote.dispose();
      }),
    );
    unawaited(SystemControl.setKeepScreenOn(false));
    _cast.dispose();
    super.dispose();
  }

  void _openCast() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => CastScreen(
          controller: _cast,
          remote: _remote,
          connectedDevice: _remote.isConnected ? _selectedDevice : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = LiquidGlassPalette.of(context);
    final soft = SoftControlPalette.of(context);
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
                  final tone = active ? SoftTone.selected : SoftTone.neutral;
                  return SoftButton(
                    tooltip: active
                        ? 'Casting — open cast controls'
                        : 'Cast media to TV',
                    semanticLabel: active
                        ? 'Casting — open cast controls'
                        : 'Cast media to TV',
                    tone: tone,
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 40,
                    ),
                    onPressed: _openCast,
                    child: Icon(
                      active
                          ? Icons.cast_connected_rounded
                          : Icons.cast_rounded,
                      size: 20,
                      color: soft.foregroundFor(tone),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: SoftButton(
                tooltip: 'Appearance settings',
                semanticLabel: 'Appearance settings',
                constraints: const BoxConstraints.tightFor(
                  width: 40,
                  height: 40,
                ),
                onPressed: _showAppearance,
                child: Icon(
                  Icons.tune_rounded,
                  size: 20,
                  color: soft.foregroundFor(SoftTone.neutral),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                child: Column(
                  children: [
                    _buildDeviceHeader(theme, palette, soft),
                    const SizedBox(height: 10),
                    _buildModeSelector(palette),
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

  Widget _buildDeviceHeader(
    ThemeData theme,
    LiquidGlassPalette palette,
    SoftControlPalette soft,
  ) {
    final device = _selectedDevice;
    final canRename = device != null;
    final neutralInk = palette.highContrast ? soft.hcInk : soft.icon;
    final mutedInk = palette.highContrast ? soft.hcInk : soft.mutedIcon;
    return Row(
      children: [
        SoftButton(
          tooltip: _isScanning ? 'Searching for TVs' : 'Find a TV',
          semanticLabel: _isScanning ? 'Searching for TVs' : 'Find a TV',
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          onPressed: _isScanning ? null : _findTv,
          child: _isScanning
              ? SizedBox.square(
                  dimension: 19,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: neutralInk,
                  ),
                )
              : Icon(Icons.wifi_find_rounded, size: 22, color: neutralInk),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SoftButton(
            tooltip: canRename ? 'Rename TV' : 'No TV selected',
            semanticLabel:
                canRename ? 'Rename ${device.name}' : 'No TV selected',
            borderRadius: BorderRadius.circular(20),
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            onPressed: canRename ? _renameTv : null,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        device?.name ?? 'No TV selected',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: neutralInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (canRename) ...[
                      const SizedBox(width: 5),
                      Icon(Icons.edit_outlined, size: 13, color: mutedInk),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _connectionStatusLabel(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: _remote.isConnected
                        ? (palette.highContrast ? soft.hcAccent : soft.warning)
                        : mutedInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        SoftButton(
          key: const Key('remote-power'),
          tooltip: 'Power',
          semanticLabel: 'Power',
          tone: SoftTone.danger,
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          onPressed: () => _send(RemoteKey.power),
          child: Icon(
            Icons.power_settings_new_rounded,
            size: 23,
            color: soft.foregroundFor(SoftTone.danger),
          ),
        ),
      ],
    );
  }

  String _connectionStatusLabel() {
    if (_remote.isConnected) return 'Connected';
    if (_remote.connectionState == RemoteConnectionState.connecting) {
      return 'Connecting…';
    }
    if (_autoReconnect && _selectedDevice != null) {
      return _foreground ? 'Reconnecting…' : 'Paused';
    }
    return 'Not connected';
  }

  Widget _buildModeSelector(LiquidGlassPalette palette) {
    const modes = [
      (_RemoteMode.buttons, 'Remote', Icons.gamepad_outlined),
      (_RemoteMode.trackpad, 'Trackpad', Icons.touch_app),
      (_RemoteMode.presenter, 'Presenter', Icons.slideshow),
      (_RemoteMode.games, 'Games', Icons.sports_esports),
    ];
    final soft = SoftControlPalette.of(context);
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
                  final tone = selected ? SoftTone.selected : SoftTone.neutral;
                  final foreground = soft.foregroundFor(tone);
                  return SoftButton(
                    tooltip: entry.$2,
                    semanticLabel: entry.$2,
                    tone: tone,
                    borderRadius: BorderRadius.circular(999),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    constraints: const BoxConstraints(minHeight: 38),
                    onPressed: () => _setMode(entry.$1),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(entry.$3, size: 16, color: foreground),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 130),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              entry.$2,
                              maxLines: 1,
                              softWrap: false,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                    color: foreground,
                                    fontWeight: selected
                                        ? FontWeight.w800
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

  Widget _buildButtons(LiquidGlassPalette palette) {
    final theme = Theme.of(context);
    final soft = SoftControlPalette.of(context);
    final iconInk = palette.highContrast ? soft.hcInk : soft.icon;
    final mutedInk = palette.highContrast ? soft.hcInk : soft.mutedIcon;
    final warningInk = palette.highContrast ? soft.hcAccent : soft.warning;

    Widget iconButton({
      Key? key,
      required IconData icon,
      required String tooltip,
      required VoidCallback onPressed,
      Color? color,
      double width = 52,
      double height = 44,
      double radius = 14,
      double iconSize = 21,
    }) {
      return SoftButton(
        key: key,
        tooltip: tooltip,
        semanticLabel: tooltip,
        borderRadius: BorderRadius.circular(radius),
        constraints: BoxConstraints.tightFor(width: width, height: height),
        onPressed: onPressed,
        child: Icon(icon, size: iconSize, color: color ?? iconInk),
      );
    }

    Widget verticalPill({
      required String topTooltip,
      required IconData topIcon,
      required String bottomTooltip,
      required IconData bottomIcon,
      required VoidCallback onTop,
      required VoidCallback onBottom,
      String? verticalLabel,
      IconData? centerIcon,
      Key? topKey,
      Key? bottomKey,
    }) {
      return SoftSurface(
        width: 58,
        height: 166,
        borderRadius: BorderRadius.circular(999),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SoftTap(
              key: topKey,
              tooltip: topTooltip,
              semanticLabel: topTooltip,
              onTap: onTop,
              constraints: const BoxConstraints.tightFor(height: 46),
              child: Icon(topIcon, size: 23, color: iconInk),
            ),
            Expanded(
              child: Center(
                child: verticalLabel != null
                    ? RotatedBox(
                        quarterTurns: 3,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            verticalLabel,
                            maxLines: 1,
                            softWrap: false,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: mutedInk,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ),
                      )
                    : Icon(centerIcon ?? Icons.tv_rounded,
                        size: 19, color: iconInk),
              ),
            ),
            SoftTap(
              key: bottomKey,
              tooltip: bottomTooltip,
              semanticLabel: bottomTooltip,
              onTap: onBottom,
              constraints: const BoxConstraints.tightFor(height: 46),
              child: Icon(bottomIcon, size: 23, color: iconInk),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxHeight < 470 || constraints.maxWidth < 330;
        final dpadSize = (constraints.maxWidth * (compact ? 0.64 : 0.72))
            .clamp(176.0, 242.0);
        return SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      SoftButton(
                        key: const Key('tv-av'),
                        tooltip: 'TV input',
                        semanticLabel: 'TV/AV',
                        borderRadius: BorderRadius.circular(14),
                        constraints: const BoxConstraints.tightFor(
                          width: 88,
                          height: 40,
                        ),
                        onPressed: () => _send(RemoteKey.tvInput),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'TV/AV',
                            maxLines: 1,
                            softWrap: false,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: iconInk,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                      ),
                      SoftButton(
                        key: const Key('remote-apps'),
                        tooltip: 'Apps on TV',
                        semanticLabel: 'Apps on TV',
                        borderRadius: BorderRadius.circular(14),
                        constraints: const BoxConstraints.tightFor(
                          width: 88,
                          height: 40,
                        ),
                        onPressed: _openApps,
                        child: Icon(
                          Icons.grid_view_rounded,
                          size: 20,
                          color: iconInk,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: compact ? 8 : 12),
                  Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SoftDpad(
                        size: dpadSize,
                        onKey: (key) => unawaited(_send(key)),
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 10 : 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      iconButton(
                        tooltip: 'Phone keyboard',
                        icon: Icons.keyboard_rounded,
                        color: _imeActive ? warningInk : iconInk,
                        onPressed: _openKeyboard,
                      ),
                      iconButton(
                        tooltip: 'Home',
                        icon: Icons.home_rounded,
                        onPressed: () => _send(RemoteKey.home),
                      ),
                      iconButton(
                        tooltip: 'Back',
                        icon: Icons.arrow_back_rounded,
                        onPressed: () => _send(RemoteKey.back),
                      ),
                      iconButton(
                        tooltip: 'Trackpad',
                        icon: Icons.mouse_rounded,
                        onPressed: () => _setMode(_RemoteMode.trackpad),
                      ),
                    ],
                  ),
                  SizedBox(height: compact ? 10 : 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      verticalPill(
                        topKey: const Key('vol-up'),
                        topTooltip: 'Vol+',
                        topIcon: Icons.add_rounded,
                        bottomKey: const Key('vol-down'),
                        bottomTooltip: 'Vol−',
                        bottomIcon: Icons.remove_rounded,
                        verticalLabel: 'VOL',
                        onTop: () => _send(RemoteKey.volumeUp),
                        onBottom: () => _send(RemoteKey.volumeDown),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                iconButton(
                                  key: const Key('remote-mute'),
                                  tooltip: 'Mute',
                                  icon: Icons.volume_off_rounded,
                                  color: warningInk,
                                  width: 58,
                                  height: 46,
                                  onPressed: () => _send(RemoteKey.mute),
                                ),
                                const SizedBox(width: 10),
                                iconButton(
                                  key: const Key('remote-menu'),
                                  tooltip: 'Menu',
                                  icon: Icons.menu_rounded,
                                  width: 58,
                                  height: 46,
                                  onPressed: () => _send(RemoteKey.menu),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SoftButton(
                              key: const Key('remote-voice'),
                              tooltip: _voiceListening
                                  ? 'Stop voice search'
                                  : 'Voice search',
                              semanticLabel: _voiceListening
                                  ? 'Listening'
                                  : 'Voice search',
                              tone: _voiceListening
                                  ? SoftTone.danger
                                  : SoftTone.selected,
                              borderRadius: BorderRadius.circular(16),
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              onPressed: _voiceStarting
                                  ? null
                                  : () => unawaited(_toggleVoice()),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (_voiceStarting)
                                    SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: soft.foregroundFor(
                                          SoftTone.selected,
                                        ),
                                      ),
                                    )
                                  else
                                    Icon(
                                      _voiceListening
                                          ? Icons.mic_rounded
                                          : Icons.mic_none_rounded,
                                      size: 21,
                                      color: soft.foregroundFor(
                                        _voiceListening
                                            ? SoftTone.danger
                                            : SoftTone.selected,
                                      ),
                                    ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        _voiceListening ? 'Live' : 'Voice',
                                        maxLines: 1,
                                        softWrap: false,
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                          color: soft.foregroundFor(
                                            _voiceListening
                                                ? SoftTone.danger
                                                : SoftTone.selected,
                                          ),
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  iconButton(
                                    key: const Key('media-previous'),
                                    tooltip: 'Previous',
                                    icon: Icons.skip_previous_rounded,
                                    width: 52,
                                    height: 44,
                                    color: mutedInk,
                                    onPressed: () =>
                                        _send(RemoteKey.mediaPrevious),
                                  ),
                                  const SizedBox(width: 8),
                                  iconButton(
                                    key: const Key('media-play-pause'),
                                    tooltip: 'Play or pause',
                                    icon: Icons.play_arrow_rounded,
                                    width: 58,
                                    height: 44,
                                    iconSize: 24,
                                    onPressed: () => _send(RemoteKey.playPause),
                                  ),
                                  const SizedBox(width: 8),
                                  iconButton(
                                    key: const Key('media-next'),
                                    tooltip: 'Next',
                                    icon: Icons.skip_next_rounded,
                                    width: 52,
                                    height: 44,
                                    color: mutedInk,
                                    onPressed: () => _send(RemoteKey.mediaNext),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      verticalPill(
                        topKey: const Key('channel-up'),
                        topTooltip: 'Channel up',
                        topIcon: Icons.keyboard_arrow_up_rounded,
                        bottomKey: const Key('channel-down'),
                        bottomTooltip: 'Channel down',
                        bottomIcon: Icons.keyboard_arrow_down_rounded,
                        centerIcon: Icons.tv_rounded,
                        onTop: () => _send(RemoteKey.channelUp),
                        onBottom: () => _send(RemoteKey.channelDown),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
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
            onSelected: (selected) {
              Haptics.tap();
              setState(() => _gyroEnabled = selected);
            },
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
            onSelected: (selected) {
              Haptics.tap();
              setState(() => _gyroEnabled = selected);
            },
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

class _RoundControl extends StatelessWidget {
  const _RoundControl({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.shortLabel,
  });

  final String label;
  final String? shortLabel;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidGlassPalette.of(context);
    final soft = SoftControlPalette.of(context);
    const softTone = SoftTone.neutral;
    final foreground = soft.foregroundFor(softTone);
    final displayLabel = shortLabel ?? label;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SoftButton(
          tooltip: label,
          semanticLabel: label,
          tone: softTone,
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
                    color: palette.highContrast ? soft.hcInk : palette.text,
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

/// Owns its [TextEditingController] so the field is never disposed while the
/// dialog route is still animating out.
class _RenameTvDialog extends StatefulWidget {
  const _RenameTvDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameTvDialog> createState() => _RenameTvDialogState();
}

class _RenameTvDialogState extends State<_RenameTvDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'Enter a name for the TV.');
      return;
    }
    Haptics.tap();
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename TV'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 32,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: 'TV name',
          hintText: 'Living room TV',
          errorText: _errorText,
        ),
        onChanged: (_) {
          if (_errorText != null) setState(() => _errorText = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Haptics.tap();
            Navigator.of(context).pop();
          },
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Owns its pairing-code controller for clean dialog route teardown.
class _PairingCodeDialog extends StatefulWidget {
  const _PairingCodeDialog({required this.deviceName});

  final String deviceName;

  @override
  State<_PairingCodeDialog> createState() => _PairingCodeDialogState();
}

class _PairingCodeDialogState extends State<_PairingCodeDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _controller.text.trim();
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(code)) {
      setState(
        () => _errorText = 'Enter the 6-character code shown on the TV.',
      );
      return;
    }
    Haptics.tap();
    Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Pair ${widget.deviceName}'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 6,
        keyboardType: TextInputType.text,
        textCapitalization: TextCapitalization.characters,
        textInputAction: TextInputAction.done,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
        ],
        decoration: InputDecoration(
          labelText: 'Pairing code',
          hintText: '6 hexadecimal characters',
          errorText: _errorText,
        ),
        onChanged: (_) {
          if (_errorText != null) setState(() => _errorText = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Haptics.tap();
            Navigator.of(context).pop();
          },
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Pair'),
        ),
      ],
    );
  }
}
