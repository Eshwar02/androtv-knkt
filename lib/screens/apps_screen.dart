import 'dart:async';

import 'package:flutter/material.dart';

import '../data/tv_apps.dart';
import '../services/google_tv_protocol.dart';
import '../services/google_tv_remote_client.dart';
import '../ui/remote_panels.dart';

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

  Future<void> _launch(TvApp app) async {
    if (!widget.remote.isConnected) {
      _showMessage('Connect to your TV before opening apps.');
      return;
    }
    try {
      await widget.remote.launchApp(app.target);
      if (mounted) _showMessage('Opening ${app.name} on the TV…');
    } catch (error) {
      _showMessage('Could not open ${app.name}: $error');
    }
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
    return CustomScrollView(
      key: const PageStorageKey('channel-tiles'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: textScale > 1.5 ? 3 : 4,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 62 + 28 * textScale,
            ),
            itemCount: _orderedApps.length,
            itemBuilder: (context, index) {
              final app = _orderedApps[index];
              final active =
                  _currentPackage != null && app.packageName == _currentPackage;
              return RemoteButton(
                label: app.name,
                color: active ? theme.colorScheme.primaryContainer : null,
                onPressed: () => unawaited(_launch(app)),
                radius: 17,
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: app.color.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: Icon(app.icon, color: app.color, size: 19),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Flexible(
                        child: Text(
                          app.name,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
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
                RemoteButton(
                  label: 'Open TV app drawer',
                  onPressed: () => unawaited(_openAllApps()),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18),
                    child: Text('Open TV app drawer'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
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
