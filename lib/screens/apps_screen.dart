import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/tv_apps.dart';
import '../services/google_tv_protocol.dart';
import '../services/google_tv_remote_client.dart';

class AppsScreen extends StatefulWidget {
  const AppsScreen({required this.remote, super.key});

  final GoogleTvRemoteClient remote;

  @override
  State<AppsScreen> createState() => _AppsScreenState();
}

class _AppsScreenState extends State<AppsScreen> {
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
    HapticFeedback.selectionClick();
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
    HapticFeedback.selectionClick();
    try {
      await widget.remote.send(RemoteKey.allApps);
    } catch (error) {
      _showMessage('Could not open the TV app drawer: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textScale = MediaQuery.textScalerOf(
      context,
    ).scale(1.0).clamp(1.0, 1.4);
    final currentName = _currentPackage == null
        ? null
        : (tvAppNameForPackage(_currentPackage!) ?? _currentPackage);
    return Scaffold(
      appBar: AppBar(title: const Text('Apps on TV')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.apps, color: theme.colorScheme.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              currentName == null
                                  ? 'Launch apps on your TV'
                                  : 'On TV now: $currentName',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Tap an app to open it on the TV. For every other installed app, open the TV app drawer.',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: () => unawaited(_openAllApps()),
                        icon: const Icon(Icons.grid_view_rounded),
                        label: const Text('Open TV app drawer'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 150,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: 102 * textScale,
                ),
                itemCount: tvApps.length,
                itemBuilder: (context, index) {
                  final app = tvApps[index];
                  return Material(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => unawaited(_launch(app)),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: app.color.withValues(alpha: 0.18),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(app.icon, color: app.color, size: 24),
                            ),
                            const SizedBox(height: 8),
                            Flexible(
                              child: Text(
                                app.name,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge,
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
          ],
        ),
      ),
    );
  }
}
