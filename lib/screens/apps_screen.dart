import 'dart:async';

import 'package:flutter/material.dart';

import '../data/tv_apps.dart';
import '../services/google_tv_protocol.dart';
import '../services/google_tv_remote_client.dart';
import '../ui/haptics.dart';

class AppsScreen extends StatelessWidget {
  const AppsScreen({required this.remote, super.key});

  final GoogleTvRemoteClient remote;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Apps on TV')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ChannelsPanel(remote: remote),
              ),
            ),
          ),
        ),
      );
}

class ChannelsPanel extends StatefulWidget {
  const ChannelsPanel({required this.remote, super.key});

  final GoogleTvRemoteClient remote;

  @override
  State<ChannelsPanel> createState() => _ChannelsPanelState();
}

class _ChannelsPanelState extends State<ChannelsPanel> {
  StreamSubscription<IncomingTvMessage>? _incomingSub;
  String? _currentPackage;

  @override
  void initState() {
    super.initState();
    _incomingSub = widget.remote.incomingMessages.listen((message) {
      if (!mounted || message.currentAppPackage == null) return;
      if (message.currentAppPackage != _currentPackage) {
        setState(() => _currentPackage = message.currentAppPackage);
      }
    });
  }

  @override
  void dispose() {
    _incomingSub?.cancel();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openAllApps() async {
    if (!widget.remote.isConnected) {
      _showMessage('Connect to your TV before opening apps.');
      return;
    }
    try {
      await widget.remote.send(RemoteKey.allApps);
    } catch (error) {
      _showMessage('Could not open the TV app drawer: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentName = _currentPackage == null
        ? null
        : tvAppNameForPackage(_currentPackage!) ?? _currentPackage;
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return Material(
      type: MaterialType.transparency,
      child: CustomScrollView(
        key: const PageStorageKey('channel-tiles'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: textScale > 1.5 ? 3 : 4,
                mainAxisSpacing: 12,
                crossAxisSpacing: 10,
                mainAxisExtent: 68 + 30 * textScale,
              ),
              itemCount: _orderedApps.length,
              addAutomaticKeepAlives: false,
              itemBuilder: (context, index) {
                final app = _orderedApps[index];
                final active = _currentPackage != null &&
                    app.packageName == _currentPackage;
                return Semantics(
                  label: app.name,
                  selected: active,
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    enableFeedback: false,
                    onTap: () {
                      Haptics.tap();
                      unawaited(launchTvApp(context, widget.remote, app));
                    },
                    child: ExcludeSemantics(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          LayoutBuilder(
                            builder: (context, constraints) => TvAppIcon(
                              app: app,
                              size:
                                  (constraints.maxWidth - 12).clamp(30.0, 58.0),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Flexible(
                            child: Text(
                              app.name,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontSize: 11,
                                height: 1.2,
                                letterSpacing: 0.18,
                                fontWeight:
                                    active ? FontWeight.w700 : FontWeight.w500,
                                color: active
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                children: [
                  if (currentName != null)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text('On TV now: $currentName'),
                    ),
                  TextButton.icon(
                    onPressed: () {
                      Haptics.tap();
                      unawaited(_openAllApps());
                    },
                    style: TextButton.styleFrom(enableFeedback: false),
                    icon: const Icon(Icons.apps_rounded, size: 18),
                    label: const Text('Open TV app drawer'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final _orderedApps = [
  for (final name in _featuredNames)
    tvApps.firstWhere((app) => app.name == name),
  ...tvApps.where((app) => !_featuredNames.contains(app.name)),
];

const _featuredNames = [
  'Netflix',
  'Prime Video',
  'Disney+',
  'Spotify',
  'YouTube',
  'Hulu',
  'Plex',
  'Google TV',
];

Future<void> launchTvApp(
  BuildContext context,
  GoogleTvRemoteClient remote,
  TvApp app,
) async {
  String message;
  if (!remote.isConnected) {
    message = 'Connect to your TV before opening apps.';
  } else {
    try {
      await remote.launchApp(app.target);
      message = 'Opening ${app.name} on the TV…';
    } catch (error) {
      message = 'Could not open ${app.name}: $error';
    }
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
