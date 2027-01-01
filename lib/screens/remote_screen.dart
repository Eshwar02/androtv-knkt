import 'dart:async';
import 'dart:io'
    show HandshakeException, Platform, SocketException, TlsException;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_brand.dart';
import '../app_settings.dart';
import '../data/tv_apps.dart';
import '../input/input_pad.dart';
import '../input/presenter_pad.dart';
import '../input/sensor_input.dart';
import '../models/tv_device.dart';
import '../services/cast_controller.dart';
import '../services/cast_media_picker.dart';
import '../services/google_tv_protocol.dart';
import '../services/google_tv_remote_client.dart';
import '../services/google_tv_identity.dart';
import '../services/paired_tv_store.dart';
import '../services/system_control.dart';
import '../services/tv_discovery.dart';
import '../services/tv_name_store.dart';
import '../services/tv_remote_notification.dart';
import '../services/voice_input.dart';
import '../ui/dock_selection_track.dart';
import '../ui/figma_remote_controls.dart';
import '../ui/tv_button.dart' as tv;
import '../ui/haptics.dart';
import '../ui/liquid_glass.dart';
import '../ui/remote_controls.dart';
import '../ui/remote_surface.dart';
import '../ui/remote_panels.dart';
import 'apps_screen.dart';
import 'cast_screen.dart';
import 'keyboard_screen.dart';
import 'tv_settings_screen.dart';

enum _RemoteMode { buttons, trackpad, presenter }

enum _RemoteTab {
  remote('Remote', 'smartphone'),
  apps('Apps', 'layout-grid'),
  cast('Cast', 'cast');

  const _RemoteTab(this.label, this.icon);
  final String label;
  final String icon;
}

enum _RemoteTool {
  find,
  rename,
  keyboard,
  info,
  appearance,
  cast,
  presenter,
  stop,
  input,
  menu,
  tvSettings,
  exit,
}

class RemoteScreen extends StatefulWidget {
  const RemoteScreen({
    required this.settings,
    this.discovery,
    this.remote,
    this.createRemote,
    this.autoDiscover,
    this.initialDiscovery,
    this.sharedMedia,
    super.key,
  });

  final AppSettings settings;

  /// Optional overrides used by tests.
  final TvDiscovery? discovery;
  final GoogleTvRemoteClient? remote;
  final GoogleTvRemoteClient Function()? createRemote;

  /// Defaults to true on Android, where the app runs and mDNS is available.
  final bool? autoDiscover;

  /// A scan already started by the welcome screen.
  final Future<List<TvDevice>>? initialDiscovery;
  final ValueNotifier<SharedCastMedia?>? sharedMedia;

  @override
  State<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends State<RemoteScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final TvDiscovery _discovery = widget.discovery ?? TvDiscovery();
  late final _TvSession _firstSession;
  late _TvSession _activeSession;
  final _sessions = <String, _TvSession>{};
  final _profiles = <String, TvProfile>{};
  GoogleTvRemoteClient get _remote => _activeSession.remote;
  TvDevice? get _selectedDevice => _activeSession.device;
  bool _connecting = false;
  bool _pickerOpen = false;
  Future<List<TvDevice>>? _discoveryInFlight;
  List<TvDevice> _discovered = const [];
  final _sensor = SensorInput();
  final _voice = VoiceInput();
  final _cast = CastController();
  late final Stream<GyroSample> _gyroStream = _sensor.gyroscope();
  bool _isScanning = false;
  bool _pairingInProgress = false;
  _RemoteMode _mode = _RemoteMode.buttons;
  _RemoteTab _tab = _RemoteTab.remote;
  String? _sharedMediaRequest;
  late final AnimationController _sectionMotion;
  Animation<Offset> _sectionOffset = const AlwaysStoppedAnimation(Offset.zero);
  bool _gyroAvailable = false;
  bool _gyroEnabled = false;
  DateTime _lastInputHint = DateTime.fromMillisecondsSinceEpoch(0);
  bool _voiceListening = false;
  bool _voiceStarting = false;
  StreamSubscription<void>? _voiceSubscription;
  GoogleTvRemoteClient? _voiceRemote;
  Future<void> _voiceWrite = Future<void>.value();
  bool _voiceStopping = false;
  Timer? _voiceTimeout;
  bool _presenterTimerRunning = false;
  Duration _presenterElapsed = Duration.zero;
  Timer? _presenterTicker;
  bool _imeActive = false;
  String? _lastAutoKeyboardKey;
  bool _foreground = true;
  bool _backgroundControlsActive = false;
  bool _notificationServiceStarted = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    _sectionMotion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 225),
      value: 1,
    );
    WidgetsBinding.instance.addObserver(this);
    TvRemoteNotification.setActionHandler(_handleNotificationAction);
    _firstSession = _newSession(widget.remote);
    _activeSession = _firstSession;
    _sharedMediaRequest = widget.sharedMedia?.value?.request;
    if (_sharedMediaRequest != null) _tab = _RemoteTab.cast;
    widget.sharedMedia?.addListener(_onSharedMedia);
    unawaited(_checkGyroscope());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final autoDiscover = widget.initialDiscovery != null ||
          (widget.autoDiscover ?? Platform.isAndroid);
      if (autoDiscover) unawaited(_scanAtStartup());
    });
  }

  void _onSharedMedia() {
    final shared = widget.sharedMedia?.value;
    if (shared != null && shared.request != _sharedMediaRequest) {
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) {
        Navigator.of(context).popUntil((current) => current == route);
      }
      _goToTab(_RemoteTab.cast);
    }
    setState(() => _sharedMediaRequest = shared?.request);
  }

  _TvSession _newSession([GoogleTvRemoteClient? supplied]) {
    final remote =
        supplied ?? widget.createRemote?.call() ?? GoogleTvRemoteClient();
    final session = _TvSession(remote, ownsClient: supplied == null);
    session.incoming = remote.incomingMessages.listen((message) {
      if (!mounted) return;
      final power = message.powerOn ?? session.powerOn;
      final muted = message.volumeMuted ?? session.volumeMuted;
      final changed = power != session.powerOn || muted != session.volumeMuted;
      session.powerOn = power;
      session.volumeMuted = muted;
      if (changed) _syncBackgroundNotification();
      if (!identical(session, _activeSession)) return;
      if (changed) setState(() {});
      if (message.imeActive && !_imeActive) {
        setState(() => _imeActive = true);
      }
      if (!message.imeShowRequest) return;
      final key = '${message.imeLabel ?? ''}|${message.imeFieldCounter ?? ''}';
      if (key == _lastAutoKeyboardKey) return;
      _lastAutoKeyboardKey = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !identical(session, _activeSession) ||
            !remote.isConnected) {
          return;
        }
        final route = ModalRoute.of(context);
        if (route != null && route.isCurrent) _openKeyboard();
      });
    });
    session.connection = remote.connectionStream.listen(
      (state) => _onConnectionChanged(session, state),
    );
    return session;
  }

  void _onConnectionChanged(_TvSession session, RemoteConnectionState state) {
    if (!mounted) return;
    if (state != RemoteConnectionState.connected) {
      session.powerOn = null;
      session.volumeMuted = null;
    }
    if (identical(session, _activeSession)) _syncBackgroundNotification();
    if (state == RemoteConnectionState.connected) {
      session.autoReconnect = true;
      session.reconnectAttempt = 0;
      session.cancelReconnect();
    } else if (state == RemoteConnectionState.disconnected) {
      _scheduleReconnect(session);
      if (identical(session, _activeSession) && _voiceListening) {
        unawaited(_stopVoice());
      }
    }
    setState(() {});
  }

  void _scheduleReconnect(_TvSession session) {
    if (session.reconnectTimer != null ||
        (!_foreground && !_backgroundControlsActive) ||
        !session.autoReconnect ||
        session.device == null) {
      return;
    }
    const delays = [1, 2, 4, 8, 12];
    final seconds =
        delays[math.min(session.reconnectAttempt, delays.length - 1)];
    session.reconnectTimer = Timer(Duration(seconds: seconds), () {
      session.reconnectTimer = null;
      if (!mounted ||
          (!_foreground && !_backgroundControlsActive) ||
          !session.autoReconnect) {
        return;
      }
      session.reconnectAttempt++;
      unawaited(_validateAndReconnect(session, force: true));
    });
  }

  static bool _requiresPairing(Object? failure) =>
      failure is PairingRequiredException ||
      failure is HandshakeException ||
      failure is TlsException;

  Future<void> _handlePairingRequired(_TvSession session) async {
    final device = session.device;
    if (device == null) {
      _hintInputOnce('Find and pair with a TV before using the remote.');
      return;
    }
    if (_pairingInProgress || !identical(session, _activeSession)) return;
    session.cancelReconnect();
    await _pairWithTv(session, device);
  }

  Future<void> _validateAndReconnect(_TvSession session,
      {required bool force}) async {
    final connected = await session.remote.validateConnection(
      staleAfter: force ? Duration.zero : const Duration(seconds: 45),
    );
    if (!mounted ||
        connected ||
        (!_foreground && !_backgroundControlsActive) ||
        !session.autoReconnect) {
      return;
    }
    if (_requiresPairing(session.remote.lastConnectionFailure)) {
      session.cancelReconnect();
      final route = ModalRoute.of(context);
      if (route?.isCurrent ?? true) await _handlePairingRequired(session);
      return;
    }
    _scheduleReconnect(session);
  }

  Future<void> _checkGyroscope() async {
    final available = await _sensor.hasGyroscope();
    if (mounted) setState(() => _gyroAvailable = available);
  }

  void _setMode(_RemoteMode mode) {
    if (_mode == mode) return;
    if (_voiceRemote != null) unawaited(_stopVoice());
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
        _tab == _RemoteTab.remote && mode == _RemoteMode.presenter,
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

  Future<void> _toggleVoice() async {
    if (_voiceStarting || _voiceStopping) return;
    if (_voiceListening) {
      await _stopVoice();
      return;
    }
    final remote = _remote;
    setState(() => _voiceStarting = true);
    bool canCapture() =>
        mounted &&
        _foreground &&
        identical(remote, _remote) &&
        _tab == _RemoteTab.remote &&
        _mode == _RemoteMode.buttons;
    try {
      if (!await _voice.hasMicrophone()) {
        if (mounted) _showMessage('Microphone is unavailable on this phone.');
        return;
      }
      if (!await _voice.requestPermission()) {
        if (mounted) {
          _showMessage(
              'Allow microphone access for $appName in Android settings to use voice search.');
        }
        return;
      }
      if (!canCapture()) return;
      if (!remote.isConnected) {
        _hintInputOnce('Connect to a TV before using voice search.');
        return;
      }
      _voiceRemote = remote;
      await remote.startVoice();
      if (!canCapture() || !identical(_voiceRemote, remote)) {
        await remote.endVoice();
        return;
      }
      _voiceSubscription = _voice.pcmChunks().asyncMap((chunk) {
        final write = remote.sendVoiceChunk(chunk);
        _voiceWrite = write;
        return write;
      }).listen(
        (_) {},
        onError: (Object error) {
          if (mounted && identical(_voiceRemote, remote)) {
            _showMessage('Voice recording stopped.');
            unawaited(_stopVoice());
          }
        },
        onDone: () {
          if (identical(_voiceRemote, remote)) unawaited(_stopVoice());
        },
      );
      if (!await _voice.startCapture()) {
        if (mounted) _showMessage('Could not start microphone capture.');
        return;
      }
      if (!canCapture() || !identical(_voiceRemote, remote)) return;
      _voiceTimeout = Timer(
        const Duration(seconds: 20),
        () => unawaited(_stopVoice()),
      );
      setState(() => _voiceListening = true);
      _showMessage('Listening… tap the mic to stop.');
    } on TimeoutException {
      if (mounted) {
        _showMessage(
            'The TV did not start voice search. Check that its voice assistant is enabled.');
      }
    } catch (_) {
      if (mounted) _showMessage('Voice search is unavailable.');
    } finally {
      if (!_voiceListening && identical(_voiceRemote, remote)) {
        await _stopVoice();
      }
      if (mounted) setState(() => _voiceStarting = false);
    }
  }

  Future<void> _stopVoice({bool redraw = true}) async {
    final remote = _voiceRemote;
    if (remote == null || _voiceStopping) return;
    _voiceStopping = true;
    _voiceRemote = null;
    _voiceListening = false;
    _voiceTimeout?.cancel();
    _voiceTimeout = null;
    final subscription = _voiceSubscription;
    _voiceSubscription = null;
    if (redraw && mounted) setState(() {});
    try {
      await subscription?.cancel();
      await _voice.stopCapture();
      try {
        await _voiceWrite;
      } catch (_) {
        // Connection errors are reported by the audio stream.
      }
      await remote.endVoice();
    } finally {
      _voiceWrite = Future<void>.value();
      _voiceStopping = false;
      if (redraw && mounted) setState(() {});
    }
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
      _backgroundControlsActive = _selectedDevice != null;
      _syncBackgroundNotification(start: true);
      unawaited(_stopVoice());
      if (_presenterTimerRunning) _togglePresenterTimer();
    } else if (state == AppLifecycleState.resumed) {
      _foreground = true;
      _backgroundControlsActive = false;
      _notificationServiceStarted = false;
      unawaited(TvRemoteNotification.stop());
      final pausedAt = _pausedAt;
      _pausedAt = null;
      final suspendedFor = pausedAt == null
          ? Duration.zero
          : DateTime.now().difference(pausedAt);
      for (final session
          in _sessions.values.where((session) => session.autoReconnect)) {
        unawaited(_validateAndReconnect(
          session,
          force: suspendedFor >= const Duration(seconds: 2),
        ));
      }
    }
  }

  void _syncBackgroundNotification({bool start = false}) {
    if (!_backgroundControlsActive || !mounted) return;
    final device = _selectedDevice;
    if (device == null) return;
    final remote = _activeSession.remote;
    final connected = remote.isConnected;
    if (!connected) {
      if (_notificationServiceStarted) {
        _notificationServiceStarted = false;
        unawaited(TvRemoteNotification.stop());
      }
      return;
    }
    if (start || !_notificationServiceStarted) {
      _notificationServiceStarted = true;
      unawaited(TvRemoteNotification.start(
        name: device.name,
        connected: connected,
        power: _activeSession.powerOn,
        muted: _activeSession.volumeMuted,
      ));
      return;
    }
    unawaited(TvRemoteNotification.update(
      name: device.name,
      connected: connected,
      power: _activeSession.powerOn,
      muted: _activeSession.volumeMuted,
    ));
  }

  Future<void> _handleNotificationAction(String action) async {
    final key = switch (action) {
      'power' => RemoteKey.power,
      'mute' => RemoteKey.mute,
      'playPause' => RemoteKey.playPause,
      _ => null,
    };
    if (key != null) await _sendPadKey(key);
  }

  Future<void> _sendPadKey(RemoteKey key) async {
    if (!_remote.isConnected) {
      _hintInputOnce('Find and pair with a TV before using the remote.');
      return;
    }
    final session = _activeSession;
    try {
      await session.remote.send(key);
    } on StateError {
      _hintInputOnce('Find and pair with a TV before using the remote.');
    } on RemoteConnectionException {
      _hintInputOnce('TV disconnected. Reconnect and try again.');
    } on PairingRequiredException {
      await _handlePairingRequired(session);
    } catch (_) {
      _hintInputOnce('Couldn’t send the TV command.');
    }
  }

  void _hintInputOnce(String message) {
    final now = DateTime.now();
    if (now.difference(_lastInputHint) < const Duration(seconds: 3)) return;
    _lastInputHint = now;
    if (mounted) _showMessage(message);
  }

  Future<void> _findTv() => _openDevicePicker();

  Future<List<TvDevice>> _discoverDevices({bool automatic = false}) {
    return _discoveryInFlight ??= _loadDiscoveredDevices(automatic: automatic)
        .whenComplete(() => _discoveryInFlight = null);
  }

  Future<List<TvDevice>> _loadDiscoveredDevices(
      {required bool automatic}) async {
    if (mounted) setState(() => _isScanning = true);
    try {
      final exposed = await ((automatic ? widget.initialDiscovery : null) ??
          _discovery.discover(
            scanDuration: Duration(seconds: automatic ? 3 : 4),
          ));
      final resolved = await TvNameStore.resolveAll(exposed);
      final devices = <TvDevice>[
        for (final device in resolved) await _reconcilePairedDevice(device),
      ];
      for (final device in devices) {
        _profiles[device.host] = await TvProfile.load(device);
      }
      _discovered = devices;
      return devices;
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  Future<void> _scanAtStartup() async {
    Object? discoveryError;
    var devices = <TvDevice>[];
    try {
      devices = await _discoverDevices(automatic: true);
    } catch (error) {
      discoveryError = error;
    }
    try {
      final paired = <TvDevice>[
        for (final device in devices)
          if (await _firstSession.remote.isPaired(device.host)) device,
      ];
      final selected =
          (paired.isEmpty ? null : await _preferredPairedDevice(paired)) ??
              await _recentPairedDevice();
      if (!mounted || _pickerOpen || _selectedDevice != null) return;
      if (selected != null) {
        await _connect(selected);
      } else if (devices.isNotEmpty && widget.sharedMedia?.value == null) {
        await _openDevicePicker(searchOnOpen: false);
      } else if (discoveryError != null) {
        _showMessage('Couldn’t find TVs. Check Wi-Fi.');
      }
    } catch (_) {
      if (mounted) _showMessage('Couldn’t find TVs. Check Wi-Fi.');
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

  Future<List<TvDevice>> _savedDevices() async {
    final devices = <TvDevice>[];
    for (final record in await PairedTvStore.load()) {
      if (await _firstSession.remote.isPaired(record.host)) {
        final device = record.toDevice();
        _profiles[device.host] = await TvProfile.load(device);
        devices.add(device);
      }
    }
    return devices;
  }

  Future<void> _openDevicePicker({bool searchOnOpen = true}) async {
    if (_pickerOpen || _connecting || _pairingInProgress) return;
    _pickerOpen = true;
    TvDevice? selected;
    try {
      selected = await showModalBottomSheet<TvDevice>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => TvPickerSheet(
          initialDevices: [
            ..._discovered,
            for (final session in _sessions.values)
              if (session.device case final device?) device,
          ],
          loadSaved: _savedDevices,
          discover: _discoverDevices,
          searchOnOpen: searchOnOpen,
          activeHost: _selectedDevice?.host,
          clientFor: (host) => _sessions[host]?.remote,
          iconFor: (host) => _profiles[host]?.icon ?? TvProfile.defaultIcon,
        ),
      );
    } finally {
      _pickerOpen = false;
    }
    if (!mounted || selected == null) return;
    final session = _sessions[selected.host];
    if (session?.remote.isConnected ?? false) {
      await _editTv(session!, selected);
    } else {
      await _connect(selected);
    }
  }

  Future<void> _activate(_TvSession session) async {
    if (identical(session, _activeSession)) return;
    setState(() {
      _activeSession = session;
      _imeActive = false;
      _lastAutoKeyboardKey = null;
    });
    if (_voiceRemote != null) await _stopVoice();
  }

  Future<void> _connect(TvDevice device) async {
    if (_connecting || _pairingInProgress) return;
    _connecting = true;
    final session = _sessions.putIfAbsent(
      device.host,
      () => _firstSession.device == null ? _firstSession : _newSession(),
    );
    session.device = device;
    final remote = session.remote;
    try {
      final profile = await TvProfile.load(device);
      if (!mounted) return;
      setState(() => _profiles[device.host] = profile);
      await _activate(session);
      if (!mounted) return;
      if (remote.isConnected) return;
      session.autoReconnect = false;
      session.cancelReconnect();
      session.reconnectAttempt = 0;
      final wasPaired = await remote.isPaired(device.host);
      if (!mounted) return;
      try {
        await remote.connect(device);
      } catch (error) {
        if (!mounted) return;
        if (_requiresPairing(error)) {
          await _pairWithTv(session, device);
        } else {
          if (wasPaired) {
            session.autoReconnect = true;
            _scheduleReconnect(session);
          }
          _showConnectionFailure(error);
        }
        return;
      }
      session.autoReconnect = true;
      await PairedTvStore.remember(device);
      unawaited(TvRemoteNotification.requestPermission());
      if (mounted) {
        setState(() {});
        _showMessage('Connected to ${device.name}.');
      }
    } catch (error) {
      if (mounted) _showConnectionFailure(error);
    } finally {
      _connecting = false;
    }
  }

  Future<void> _renameTv() async {
    final session = _activeSession;
    final device = session.device;
    if (device == null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => RenameTvDialog(initialName: device.name),
    );
    if (!mounted || name == null) return;
    try {
      await _saveTvName(session, device.copyWith(name: name));
      if (mounted) _showMessage('Renamed TV to $name.');
    } catch (_) {
      if (mounted) _showMessage('Couldn’t rename the TV.');
    }
  }

  Future<void> _saveTvName(_TvSession session, TvDevice device) async {
    await TvNameStore.save(device, device.name);
    await PairedTvStore.rename(device, device.name);
    if (!mounted) return;
    session.remote.renameDevice(device.name);
    setState(() {
      session.device = device;
      _discovered = [
        for (final tv in _discovered) tv.host == device.host ? device : tv,
      ];
    });
  }

  Future<void> _editTv(_TvSession session, TvDevice device) async {
    final profile = _profiles[device.host] ?? await TvProfile.load(device);
    if (!mounted) return;
    final result = await Navigator.of(context).push<TvSettingsResult>(
      MaterialPageRoute(
        builder: (context) => TvSettingsScreen(
          device: device,
          profile: profile,
          active: identical(session, _activeSession),
        ),
      ),
    );
    if (!mounted || result == null) return;
    final updated = device.copyWith(name: result.name);
    try {
      await _saveTvName(session, updated);
      await result.profile.save(updated);
    } catch (_) {
      if (mounted) _showMessage('Couldn’t save TV settings.');
      return;
    }
    if (!mounted) return;
    setState(() => _profiles[device.host] = result.profile);
    if (result.activate) {
      if (session.remote.isConnected) {
        await _activate(session);
        try {
          await PairedTvStore.remember(updated);
        } catch (_) {
          if (mounted) _showMessage('Couldn’t save the active TV.');
        }
      } else {
        await _connect(updated);
      }
    }
  }

  Future<void> _pairWithTv(_TvSession session, TvDevice device) async {
    if (_pairingInProgress) return;
    final remote = session.remote;
    _pairingInProgress = true;
    try {
      await remote.startPairing(device);
      while (true) {
        if (!mounted) return;
        final pairingCode = await showDialog<String>(
          context: context,
          builder: (context) => _PairingCodeDialog(deviceName: device.name),
        );
        if (pairingCode == null || !mounted) {
          session.autoReconnect = false;
          session.cancelReconnect();
          return;
        }
        try {
          await remote.finishPairing(pairingCode);
          await PairedTvStore.remember(device);
          session.autoReconnect = true;
          session.reconnectAttempt = 0;
          session.cancelReconnect();
          if (mounted) {
            setState(() {});
            _showMessage('Paired with ${device.name}.');
          }
          return;
        } on InvalidPairingCodeException {
          if (mounted) _showMessage('That code did not match. Try again.');
        }
      }
    } catch (_) {
      if (mounted) _showMessage('Couldn’t pair with the TV.');
    } finally {
      try {
        await remote.cancelPairing();
      } finally {
        _pairingInProgress = false;
      }
    }
  }

  Future<void> _send(RemoteKey key) async {
    final session = _activeSession;
    try {
      await session.remote.send(key);
    } on StateError {
      _showMessage('Find and pair with a TV before using the remote.');
    } on RemoteConnectionException {
      _showMessage('TV disconnected. Reconnect and try again.');
    } on PairingRequiredException {
      await _handlePairingRequired(session);
    } catch (_) {
      _showMessage('Couldn’t send the TV command.');
    }
  }

  void _showConnectionFailure(Object error) {
    _showMessage(error is SocketException
        ? 'TV unreachable. Check Wi-Fi.'
        : 'Couldn’t connect to the TV.');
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
    widget.sharedMedia?.removeListener(_onSharedMedia);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(TvRemoteNotification.stop());
    _voiceTimeout?.cancel();
    _presenterTicker?.cancel();
    unawaited(_stopVoice(redraw: false));
    unawaited(SystemControl.setKeepScreenOn(false));
    for (final session in {_firstSession, ..._sessions.values}) {
      session.cancelReconnect();
      unawaited(session.incoming?.cancel());
      unawaited(session.connection?.cancel());
      if (session.ownsClient) unawaited(session.remote.dispose());
    }
    _sectionMotion.dispose();
    _cast.dispose();
    super.dispose();
  }

  void _goToTab(_RemoteTab tab) {
    if (_tab == tab) return;
    if (_voiceRemote != null) unawaited(_stopVoice());
    final direction = tab.index > _tab.index ? 1.0 : -1.0;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _tab = tab;
      _sectionOffset = reduceMotion
          ? const AlwaysStoppedAnimation(Offset.zero)
          : _sectionMotion.drive(
              Tween(begin: Offset(0.18 * direction, 0), end: Offset.zero)
                  .chain(CurveTween(curve: Curves.easeOutCubic)),
            );
    });
    if (reduceMotion) {
      _sectionMotion.value = 1;
    } else {
      _sectionMotion.forward(from: 0);
    }
    unawaited(SystemControl.setKeepScreenOn(
      tab == _RemoteTab.remote && _mode == _RemoteMode.presenter,
    ));
  }

  void _sendPanelKey(RemoteKey key) => unawaited(_send(key));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final contrast = widget.settings.highContrast;
    final colors = contrast
        ? theme.colorScheme
        : theme.colorScheme.copyWith(
            surface: dark ? const Color(0xFF1B1D22) : const Color(0xFFF6F7F9),
            surfaceContainerLow:
                dark ? const Color(0xFF101216) : const Color(0xFFF5F6F8),
            surfaceContainerHigh:
                dark ? const Color(0xFF272B33) : const Color(0xFFEBEDF2),
            outlineVariant:
                dark ? const Color(0xFF414651) : const Color(0xFFCBD1DC),
            primary: dark ? const Color(0xFF9AC8FF) : const Color(0xFF1454B3),
            primaryContainer:
                dark ? const Color(0xFF223D65) : const Color(0xFFD8E7FF),
            onPrimaryContainer:
                dark ? const Color(0xFFE2F2FF) : const Color(0xFF123D63),
          );
    final palette = LiquidGlassPalette.of(context);
    final figmaDark = dark && !contrast;
    final figmaRemote =
        figmaDark && _tab == _RemoteTab.remote && _mode == _RemoteMode.buttons;
    final background = figmaDark
        ? figmaRemoteBackground
        : contrast
            ? colors.surface
            : colors.surfaceContainerLow;
    return Theme(
      data: theme.copyWith(colorScheme: colors),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: background,
        ),
        child: Scaffold(
          backgroundColor: background,
          bottomNavigationBar:
              figmaDark ? _buildFigmaDock() : _buildDock(colors),
          body: SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: figmaRemote
                      ? EdgeInsets.zero
                      : const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: ClipRect(
                    child: SlideTransition(
                      position: _sectionOffset,
                      textDirection: Directionality.of(context),
                      child: RepaintBoundary(
                        child: figmaRemote
                            ? MediaQuery.withClampedTextScaling(
                                maxScaleFactor: 1.4,
                                child: FigmaRemoteControls(
                                  header: _buildFigmaDeviceStrip(),
                                  onKey: _sendPanelKey,
                                  onVoice: _voiceStarting || _voiceStopping
                                      ? null
                                      : () => unawaited(_toggleVoice()),
                                  voiceListening: _voiceListening,
                                  modeStrip: _buildFigmaModes(),
                                ),
                              )
                            : Column(
                                children: [
                                  if (_tab != _RemoteTab.cast) ...[
                                    _buildDeviceStrip(colors),
                                    const SizedBox(height: 10),
                                  ],
                                  Expanded(
                                    child: KeyedSubtree(
                                      key: ValueKey(_tab),
                                      child: _buildSection(palette),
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
          ),
        ),
      ),
    );
  }

  Widget _buildFigmaDeviceStrip() {
    final device = _selectedDevice;
    final status = _isScanning ? 'Searching…' : _connectionStatusLabel();
    final connected = _remote.isConnected;
    final tvInk = connected ? const Color(0xFF1CB346) : figmaRemoteInk;
    final muted = _activeSession.volumeMuted;
    return SizedBox(
      height: 60,
      child: Row(
        children: [
          SizedBox.square(
            dimension: 60,
            child: tv.TvButton(
              key: const Key('remote-power'),
              label: 'Power',
              active: _activeSession.powerOn,
              onPressed: () => _sendPanelKey(RemoteKey.power),
              flat: true,
              child: const FigmaRemoteIcon('SettingsPower'),
            ),
          ),
          Expanded(
            child: tv.TvButton(
              label: device == null ? 'Find a TV' : 'Choose a TV',
              status: status,
              flat: true,
              onPressed: () => unawaited(_findTv()),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FigmaRemoteIcon('IconTv', color: tvInk),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          device?.name ?? appName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 19,
                            height: 1.15,
                            fontWeight: FontWeight.bold,
                            color: tvInk,
                          ),
                        ),
                        if (!connected)
                          Text(status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontSize: 10, height: 1.2)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const FigmaRemoteIcon('IconDown1'),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 62,
            height: 60,
            child: tv.TvButton(
              key: const Key('remote-mute'),
              label: 'Mute',
              active: muted,
              onPressed: () => _sendPanelKey(RemoteKey.mute),
              flat: true,
              child: muted == true
                  ? const tv.ControlIcon('volume-x', color: figmaRemoteInk)
                  : const FigmaRemoteIcon('IconVolume'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFigmaModes() => FigmaRemoteModeStrip(
        onRemote: () => _setMode(_RemoteMode.buttons),
        onTouchpad: () => _setMode(_RemoteMode.trackpad),
        onKeyboard: _openKeyboard,
        touchpadSelected: _mode == _RemoteMode.trackpad,
      );

  Widget _buildFigmaDock() => SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 10),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: SizedBox(
                key: const Key('remote-dock'),
                height: 76,
                child: Row(
                  children: [
                    for (final (tab, icon) in [
                      (_RemoteTab.remote, 'IconPhone'),
                      (_RemoteTab.apps, 'IconGrid'),
                    ])
                      Expanded(
                        child: Semantics(
                          selected: _tab == tab,
                          child: tv.TvButton(
                            label: tab.label,
                            flat: true,
                            onPressed: () => _goToTab(tab),
                            child: FigmaRemoteDockLabel(
                              label: tab.label,
                              icon: icon,
                              selected: _tab == tab,
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: tv.TvButton(
                        label: 'Settings',
                        flat: true,
                        onPressed: () => unawaited(_showAppearance()),
                        child: const FigmaRemoteDockLabel(
                          label: 'Settings',
                          icon: 'IconSettings',
                        ),
                      ),
                    ),
                    Expanded(
                      child: PopupMenuButton<_RemoteTool>(
                        tooltip: 'More',
                        enableFeedback: false,
                        onOpened: Haptics.tap,
                        onSelected: _runRemoteTool,
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                              value: _RemoteTool.cast, child: Text('Cast')),
                          const PopupMenuItem(
                              value: _RemoteTool.presenter,
                              child: Text('Presenter')),
                          const PopupMenuItem(
                              value: _RemoteTool.find,
                              child: Text('Find a TV')),
                          if (_selectedDevice != null)
                            const PopupMenuItem(
                                value: _RemoteTool.rename,
                                child: Text('Rename TV')),
                          const PopupMenuItem(
                              value: _RemoteTool.tvSettings,
                              child: Text('TV settings')),
                          const PopupMenuItem(
                              value: _RemoteTool.keyboard,
                              child: Text('Phone keyboard')),
                          const PopupMenuItem(
                              value: _RemoteTool.info, child: Text('TV info')),
                          const PopupMenuItem(
                              value: _RemoteTool.input,
                              child: Text('TV input')),
                          const PopupMenuItem(
                              value: _RemoteTool.menu, child: Text('TV menu')),
                          const PopupMenuItem(
                              value: _RemoteTool.stop,
                              child: Text('Stop media')),
                          const PopupMenuItem(
                              value: _RemoteTool.exit,
                              child: Text('Exit TV app')),
                        ],
                        child: FigmaRemoteDockLabel(
                          label: 'More',
                          icon: 'Group41200',
                          selected: _tab == _RemoteTab.cast,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  void _runRemoteTool(_RemoteTool tool) {
    Haptics.tap();
    switch (tool) {
      case _RemoteTool.find:
        unawaited(_findTv());
      case _RemoteTool.rename:
        unawaited(_renameTv());
      case _RemoteTool.keyboard:
        _openKeyboard();
      case _RemoteTool.info:
        _sendPanelKey(RemoteKey.info);
      case _RemoteTool.appearance:
        unawaited(_showAppearance());
      case _RemoteTool.cast:
        _goToTab(_RemoteTab.cast);
      case _RemoteTool.presenter:
        _goToTab(_RemoteTab.remote);
        _setMode(_RemoteMode.presenter);
      case _RemoteTool.stop:
        _sendPanelKey(RemoteKey.mediaStop);
      case _RemoteTool.input:
        _sendPanelKey(RemoteKey.tvInput);
      case _RemoteTool.menu:
        _sendPanelKey(RemoteKey.menu);
      case _RemoteTool.tvSettings:
        _sendPanelKey(RemoteKey.settings);
      case _RemoteTool.exit:
        _sendPanelKey(RemoteKey.exit);
    }
  }

  Widget _buildSection(LiquidGlassPalette palette) => switch (_tab) {
        _RemoteTab.remote => _buildRemotePage(palette),
        _RemoteTab.apps =>
          ChannelsPanel(key: ObjectKey(_remote), remote: _remote),
        _RemoteTab.cast => CastScreen(
            controller: _cast,
            remote: _remote,
            connectedDevice: _remote.isConnected ? _selectedDevice : null,
            sharedMedia: widget.sharedMedia?.value,
            onDismissSharedMedia: () => widget.sharedMedia?.value = null,
            embedded: true,
          ),
      };

  Widget _buildDeviceStrip(ColorScheme colors) {
    final device = _selectedDevice;
    final status = _isScanning ? 'Searching…' : _connectionStatusLabel();
    final power = _activeSession.powerOn;
    final muted = _activeSession.volumeMuted;
    final dark = Theme.of(context).brightness == Brightness.dark;
    const greenTint = Color(0xFF40BD80);
    final greenInk = dark ? const Color(0xFF78E6AB) : const Color(0xFF176842);
    return Row(
      children: [
        SizedBox.square(
          dimension: 50,
          child: tv.TvButton(
            key: const Key('remote-power'),
            label: 'Power',
            status: switch (power) {
              true => 'TV on',
              false => 'TV off',
              null => 'TV power unknown'
            },
            active: power,
            onPressed: () => _sendPanelKey(RemoteKey.power),
            tint: power == true
                ? greenTint
                : (power == false ? colors.error : null),
            ink: power == true
                ? greenInk
                : (power == false ? colors.error : colors.onSurfaceVariant),
            circular: true,
            svgIcon: 'power',
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: SizedBox(
            height: 50,
            child: RemoteButton(
              label: device == null ? 'Find a TV' : 'Choose a TV',
              status: device == null ? status : '${device.name}, $status',
              onPressed: _findTv,
              radius: 28,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _remote.isConnected
                            ? const Color(0xFF44C486)
                            : colors.outline,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (device != null) ...[
                      Icon(
                          _profiles[device.host]?.icon ?? TvProfile.defaultIcon,
                          size: 17),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.45,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              device?.name ?? appName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(height: 1.15),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                height: 1.15,
                                fontSize: 10,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const tv.ControlIcon('chevron-down', size: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 9),
        SizedBox.square(
          dimension: 50,
          child: tv.TvButton(
            key: const Key('remote-mute'),
            label: 'Mute',
            status: switch (muted) {
              true => 'Muted',
              false => 'Sound on',
              null => 'Mute status unknown'
            },
            active: muted,
            onPressed: () => _sendPanelKey(RemoteKey.mute),
            tint: muted == true ? colors.error : null,
            ink: muted == true ? colors.error : colors.onSurfaceVariant,
            circular: true,
            svgIcon: muted == true ? 'volume-x' : 'volume-2',
          ),
        ),
      ],
    );
  }

  Widget _buildDock(ColorScheme colors) => SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(18, 0, 18, 10),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: RemoteSurface(
              radius: 20,
              padding: const EdgeInsets.all(4),
              child: SizedBox(
                key: const Key('remote-dock'),
                height: 56,
                child: DockSelectionTrack(
                  index: _tab.index,
                  slots: _RemoteTab.values.length + 1,
                  child: Row(
                    children: [
                      for (final tab in _RemoteTab.values)
                        Expanded(
                          child: tab == _RemoteTab.cast
                              ? AnimatedBuilder(
                                  animation: _cast,
                                  builder: (context, _) => _dockButton(
                                    label: tab.label,
                                    icon: _cast.hasCastSession
                                        ? 'monitor-play'
                                        : tab.icon,
                                    selected: _tab == tab,
                                    onPressed: () => _goToTab(tab),
                                    colors: colors,
                                  ),
                                )
                              : _dockButton(
                                  label: tab.label,
                                  icon: tab.icon,
                                  selected: _tab == tab,
                                  onPressed: () => _goToTab(tab),
                                  colors: colors,
                                ),
                        ),
                      Expanded(
                        child: PopupMenuButton<_RemoteTool>(
                          tooltip: 'Remote tools',
                          enableFeedback: false,
                          onOpened: Haptics.tap,
                          onSelected: _runRemoteTool,
                          itemBuilder: (context) => [
                            const PopupMenuItem(
                                value: _RemoteTool.find,
                                child: Text('Find a TV')),
                            if (_selectedDevice != null)
                              const PopupMenuItem(
                                  value: _RemoteTool.rename,
                                  child: Text('Rename TV')),
                            PopupMenuItem(
                              value: _RemoteTool.keyboard,
                              child: Row(
                                children: [
                                  Icon(_imeActive
                                      ? Icons.keyboard_alt
                                      : Icons.keyboard_outlined),
                                  const SizedBox(width: 8),
                                  const Flexible(child: Text('Phone keyboard')),
                                ],
                              ),
                            ),
                            const PopupMenuItem(
                                value: _RemoteTool.info,
                                child: Text('TV info')),
                            const PopupMenuItem(
                                value: _RemoteTool.appearance,
                                child: Text('Appearance settings')),
                          ],
                          child: const _DockLabel(
                              icon: 'settings', label: 'Settings'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _dockButton({
    required String label,
    required String icon,
    required bool selected,
    required VoidCallback onPressed,
    required ColorScheme colors,
  }) =>
      Semantics(
        selected: selected,
        child: RemoteButton(
          label: label,
          onPressed: onPressed,
          flat: true,
          ink: selected ? colors.primary : colors.onSurface,
          radius: 26,
          child: _DockLabel(icon: icon, label: label, selected: selected),
        ),
      );

  Widget _buildRemotePage(LiquidGlassPalette palette) {
    if (_mode == _RemoteMode.buttons) {
      return RemoteButtonsPanel(
        onKey: _sendPanelKey,
        onVoice: _voiceStarting || _voiceStopping
            ? null
            : () => unawaited(_toggleVoice()),
        voiceListening: _voiceListening,
        modeSelector: _buildModeSelector(),
        shortcuts: _buildAppShortcuts(),
      );
    }
    return Column(
      children: [
        if (palette.dark &&
            !palette.highContrast &&
            _mode == _RemoteMode.trackpad)
          _buildFigmaModes()
        else
          _buildModeSelector(),
        const SizedBox(height: 12),
        Expanded(
          child: switch (_mode) {
            _RemoteMode.buttons => const SizedBox.shrink(),
            _RemoteMode.trackpad => _buildTrackpad(),
            _RemoteMode.presenter => _buildPresenter(palette),
          },
        ),
      ],
    );
  }

  Widget _buildAppShortcuts() => Row(
        children: [
          for (final app in _quickApps)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: RemoteButton(
                  label: 'Open ${app.name}',
                  onPressed: () =>
                      unawaited(launchTvApp(context, _remote, app)),
                  radius: 24,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          TvAppIcon(app: app, size: 20),
                          const SizedBox(width: 4),
                          Text(app.name,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );

  String _connectionStatusLabel() {
    if (_remote.isConnected) return 'Connected';
    if (_remote.connectionState == RemoteConnectionState.connecting) {
      return 'Connecting…';
    }
    if (_activeSession.autoReconnect && _selectedDevice != null) {
      return _foreground ? 'Reconnecting…' : 'Paused';
    }
    return 'Not connected';
  }

  Widget _buildModeSelector() {
    const modes = [
      (_RemoteMode.buttons, 'Buttons', 'circle-dot'),
      (_RemoteMode.trackpad, 'Trackpad', 'touchpad'),
      (_RemoteMode.presenter, 'Presenter', 'monitor-play'),
    ];
    final colors = Theme.of(context).colorScheme;
    return Align(
      child: RemoteSurface(
        radius: 18,
        padding: const EdgeInsets.all(3),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          primary: false,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (mode, label, icon) in modes)
                Semantics(
                  selected: _mode == mode,
                  child: RemoteButton(
                    label: label,
                    color: colors.primary,
                    ink: _mode == mode ? colors.primary : colors.onSurface,
                    radius: 14,
                    flat: _mode != mode,
                    onPressed: () => _setMode(mode),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: mode == _RemoteMode.presenter
                          ? Text(label)
                          : tv.ControlIcon(icon, size: 20),
                    ),
                  ),
                ),
            ],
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
            gyroscope:
                _tab == _RemoteTab.remote && _gyroEnabled ? _gyroStream : null,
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

  Widget _buildTrackpad() => LayoutBuilder(
        builder: (context, constraints) {
          final padHeight =
              (constraints.maxHeight * 0.57).clamp(0.0, 275.0).toDouble();
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              children: [
                SizedBox(
                  height: padHeight,
                  child: InputPad(
                    onKey: (key) => unawaited(_sendPadKey(key)),
                    gyroscope: _tab == _RemoteTab.remote && _gyroEnabled
                        ? _gyroStream
                        : null,
                  ),
                ),
                Expanded(
                  child: ListView(
                    key: const PageStorageKey('trackpad-actions'),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    children: [
                      if (_gyroAvailable)
                        Center(
                          child: FilterChip(
                            avatar: const Icon(Icons.screen_rotation, size: 18),
                            label: const Text('Air mouse'),
                            selected: _gyroEnabled,
                            onSelected: (selected) {
                              Haptics.tap();
                              setState(() => _gyroEnabled = selected);
                            },
                          ),
                        ),
                      RemoteUtilityControls(onKey: _sendPanelKey),
                      const SizedBox(height: 14),
                      _buildAppShortcuts(),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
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

final _quickApps = [
  for (final name in ['YouTube', 'Netflix', 'Prime Video'])
    tvApps.firstWhere((app) => app.name == name),
];

class _DockLabel extends StatelessWidget {
  const _DockLabel({
    required this.icon,
    required this.label,
    this.selected = false,
  });

  final String icon;
  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 150);
    return Center(
      child: AnimatedScale(
        scale: selected ? 1.13 : 1,
        duration: duration,
        curve: Curves.easeOutCubic,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            tv.ControlIcon(icon, size: 20),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label,
                    style: const TextStyle(
                      fontSize: 11,
                      letterSpacing: 0.12,
                      fontWeight: FontWeight.w700,
                    )),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TvSession {
  _TvSession(this.remote, {required this.ownsClient});

  final GoogleTvRemoteClient remote;
  final bool ownsClient;
  TvDevice? device;
  bool? powerOn;
  bool? volumeMuted;
  StreamSubscription<IncomingTvMessage>? incoming;
  StreamSubscription<RemoteConnectionState>? connection;
  bool autoReconnect = false;
  int reconnectAttempt = 0;
  Timer? reconnectTimer;

  void cancelReconnect() {
    reconnectTimer?.cancel();
    reconnectTimer = null;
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
    final theme = Theme.of(context);
    final highContrast = LiquidGlassTheme.isHighContrast(context);
    final ink =
        highContrast ? theme.colorScheme.onSurface : const Color(0xFF404040);
    final field = highContrast
        ? theme.colorScheme.surfaceContainerHighest
        : const Color(0xFFEEEEEE);
    final pair =
        highContrast ? theme.colorScheme.primary : const Color(0xFF2163F0);

    return Dialog(
      backgroundColor: highContrast ? theme.colorScheme.surface : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      constraints: const BoxConstraints(maxWidth: 248),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 248),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Semantics(
                  header: true,
                  label: 'Pair with ${widget.deviceName}',
                  excludeSemantics: true,
                  child: Text('Pair New Device',
                      style: TextStyle(
                          color: ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w500)),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                autofocus: true,
                maxLength: 6,
                style: TextStyle(color: ink, fontSize: 14),
                keyboardType: TextInputType.text,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
                ],
                decoration: InputDecoration(
                  hintText: 'Code shown on TV',
                  hintStyle: TextStyle(color: ink),
                  errorText: _errorText,
                  errorMaxLines: 2,
                  counterText: '',
                  isDense: true,
                  filled: true,
                  fillColor: field,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                    borderSide: BorderSide.none,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onChanged: (_) {
                  if (_errorText != null) setState(() => _errorText = null);
                },
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          foregroundColor: ink,
                          backgroundColor:
                              highContrast ? field : const Color(0xFFDBDBDB),
                          padding: EdgeInsets.zero),
                      onPressed: () {
                        Haptics.tap();
                        Navigator.of(context).pop();
                      },
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: pair,
                          foregroundColor: highContrast
                              ? theme.colorScheme.onPrimary
                              : Colors.white,
                          padding: EdgeInsets.zero),
                      onPressed: _submit,
                      child: const Text('Pair'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
