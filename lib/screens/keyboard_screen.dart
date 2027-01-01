import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/google_tv_protocol.dart';
import '../services/google_tv_remote_client.dart';
import '../ui/haptics.dart';

/// Sends phone keyboard edits to the TV's focused text field using IME batch
/// edits and key events for deletions/Enter.
class KeyboardScreen extends StatefulWidget {
  const KeyboardScreen({required this.remote, super.key});

  final GoogleTvRemoteClient remote;

  @override
  State<KeyboardScreen> createState() => _KeyboardScreenState();
}

class _KeyboardScreenState extends State<KeyboardScreen> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  StreamSubscription<IncomingTvMessage>? _incomingSub;
  Future<void> _queue = Future<void>.value();
  String _lastText = '';
  String? _fieldLabel;
  String? _fieldValue;
  String? _error;

  @override
  void initState() {
    super.initState();
    _incomingSub = widget.remote.incomingMessages.listen((message) {
      if (!mounted) return;
      final hasUpdate =
          (message.imeLabel != null && message.imeLabel != _fieldLabel) ||
              (message.imeValue != null && message.imeValue != _fieldValue);
      if (hasUpdate) {
        setState(() {
          if (message.imeLabel != null) _fieldLabel = message.imeLabel;
          if (message.imeValue != null) _fieldValue = message.imeValue;
        });
      }
    });
  }

  @override
  void dispose() {
    _incomingSub?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _enqueue(Future<void> Function() action) {
    _queue = _queue.then((_) async {
      try {
        await action();
      } catch (_) {
        if (mounted) setState(() => _error = 'Couldn’t send text to the TV.');
      }
    });
  }

  void _handleChanged(String next) {
    final previous = _lastText;
    if (next == previous) return;
    var prefix = 0;
    final shorter = math.min(previous.length, next.length);
    while (prefix < shorter &&
        previous.codeUnitAt(prefix) == next.codeUnitAt(prefix)) {
      prefix++;
    }
    final deleteCount = previous.length - prefix;
    final inserted = next.substring(prefix);
    _lastText = next;
    if (mounted) setState(() => _error = null);
    if (deleteCount == 0 && inserted.isEmpty) return;
    _enqueue(() async {
      for (var index = 0; index < deleteCount; index++) {
        await widget.remote.send(RemoteKey.delete);
      }
      if (inserted.isNotEmpty) await widget.remote.sendText(inserted);
    });
  }

  void _sendEnter() {
    Haptics.tap();
    _enqueue(() => widget.remote.send(RemoteKey.enter));
  }

  void _sendBackspace() {
    Haptics.tap();
    _enqueue(() => widget.remote.send(RemoteKey.delete));
  }

  void _clearPhoneText() {
    Haptics.tap();
    if (_lastText.isEmpty) return;
    final count = _lastText.length;
    _controller.clear();
    _lastText = '';
    setState(() => _error = null);
    _enqueue(() async {
      for (var index = 0; index < count; index++) {
        await widget.remote.send(RemoteKey.delete);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Phone keyboard')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                color: colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.keyboard,
                          color: colorScheme.onPrimaryContainer),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Use your phone keyboard to type on the TV.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (_fieldLabel != null &&
                                _fieldLabel!.trim().isNotEmpty)
                              Text(
                                'TV field: ${_fieldLabel!.trim()}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                ),
                              )
                            else if (_fieldValue != null &&
                                _fieldValue!.isNotEmpty)
                              Text(
                                'On TV: ${_fieldValue!}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                focusNode: _focusNode,
                autofocus: true,
                minLines: 3,
                maxLines: 6,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                onChanged: _handleChanged,
                onSubmitted: (_) => _sendEnter(),
                decoration: const InputDecoration(
                  labelText: 'Type here for the TV',
                  hintText: 'Start typing… text appears on the TV',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.error,
                    ),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _sendEnter,
                    icon: const Icon(Icons.keyboard_return),
                    label: const Text('Enter'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _sendBackspace,
                    icon: const Icon(Icons.backspace_outlined),
                    label: const Text('Backspace'),
                  ),
                  TextButton.icon(
                    onPressed: _clearPhoneText,
                    icon: const Icon(Icons.clear),
                    label: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Text and backspaces go to the focused TV field. Enter sends the TV Enter key.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
