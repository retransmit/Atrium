import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/rtorrent_settings.dart';
import 'rtorrent_api.dart';
import 'rtorrent_format.dart';
import 'rtorrent_providers.dart';
import 'rtorrent_speed_dialog.dart';

/// rTorrent's runtime settings, grouped. rTorrent cannot save them, so they
/// last until it restarts; the note at the top says so.
class RtorrentSettingsTab extends ConsumerStatefulWidget {
  const RtorrentSettingsTab({required this.instance, super.key});

  final Instance instance;

  @override
  ConsumerState<RtorrentSettingsTab> createState() =>
      _RtorrentSettingsTabState();
}

class _RtorrentSettingsTabState extends ConsumerState<RtorrentSettingsTab> {
  static String _getter(String field) => RtorrentSettings.getters[field]!;

  Future<void> _write(Future<void> Function(RtorrentApi api) action) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final RtorrentApi api =
          await ref.read(rtorrentApiProvider(widget.instance).future);
      await action(api);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not update: $e')));
    } finally {
      if (mounted) ref.invalidate(rtorrentSettingsProvider(widget.instance));
    }
  }

  Future<void> _speed(String title, String field, int current) async {
    final int? bytes = await showRtorrentSpeedDialog(
      context,
      title: title,
      currentBytesPerSec: current,
    );
    if (bytes == null || !mounted) return;
    await _write((RtorrentApi api) => api.setSetting(_getter(field), bytes));
  }

  Future<void> _number(String title, String field, int current) async {
    final int? value = await showDialog<int>(
      context: context,
      builder: (BuildContext context) =>
          _NumberDialog(title: title, initial: current),
    );
    if (value == null || value == current || !mounted) return;
    await _write((RtorrentApi api) => api.setSetting(_getter(field), value));
  }

  Future<void> _folder(String current) async {
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => _FolderDialog(initial: current),
    );
    if (value == null || value == current || !mounted) return;
    await _write(
      (RtorrentApi api) => api.setSetting(_getter('defaultDirectory'), value),
    );
  }

  Future<void> _dht(String current) async {
    final String? mode = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('DHT'),
        children: <Widget>[
          for (final (String value, String label) in const <(String, String)>[
            ('auto', 'Auto'),
            ('on', 'On'),
            ('off', 'Off'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(value),
              child: Row(
                children: <Widget>[
                  Icon(
                    value == current
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 20,
                  ),
                  const SizedBox(width: Insets.md),
                  Text(label),
                ],
              ),
            ),
        ],
      ),
    );
    if (mode == null || mode == current || !mounted) return;
    await _write((RtorrentApi api) => api.setDhtMode(mode));
  }

  Future<void> _toggle(String field, bool value) =>
      _write((RtorrentApi api) => api.setSetting(_getter(field), value ? 1 : 0));

  static String _slots(int n) => n == 0 ? 'Unlimited' : '$n';

  static String _dhtLabel(String mode) => switch (mode) {
        'auto' => 'Auto',
        'on' => 'On',
        'off' || 'disable' => 'Off',
        _ => mode,
      };

  @override
  Widget build(BuildContext context) {
    final AsyncValue<RtorrentSettings> value =
        ref.watch(rtorrentSettingsProvider(widget.instance));
    return AsyncValueView<RtorrentSettings>(
      value: value,
      onRetry: () => ref.invalidate(rtorrentSettingsProvider(widget.instance)),
      data: (RtorrentSettings s) => _list(context, s),
    );
  }

  Widget _list(BuildContext context, RtorrentSettings s) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    Widget section(String title, List<Widget?> rows) {
      final List<Widget> shown = <Widget>[...rows.whereType<Widget>()];
      if (shown.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: Insets.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Insets.lg),
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(color: scheme.primary),
              ),
            ),
            ...shown,
          ],
        ),
      );
    }

    Widget? tile(String title, Object? v, String shown, VoidCallback? onTap) =>
        v == null
            ? null
            : ListTile(title: Text(title), subtitle: Text(shown), onTap: onTap);

    Widget? number(String title, String field, int? v, {bool slots = false}) =>
        tile(
          title,
          v,
          slots ? _slots(v ?? 0) : '${v ?? 0}',
          () => _number(title, field, v!),
        );

    Widget? toggle(String title, String field, bool? v) => v == null
        ? null
        : SwitchListTile(
            title: Text(title),
            value: v,
            onChanged: (bool on) => _toggle(field, on),
          );

    return ListView(
      padding: const EdgeInsets.only(bottom: Insets.xl),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(Insets.md, Insets.md, Insets.md, 0),
          child: Material(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.all(Insets.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.info_outline, color: scheme.onSecondaryContainer),
                  const SizedBox(width: Insets.md),
                  Expanded(
                    child: Text(
                      'Changes apply right away and last until rTorrent '
                      'restarts. To keep them, set them in rtorrent.rc too.',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSecondaryContainer),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        section('Speed', <Widget?>[
          tile(
            'Download limit',
            s.downLimit,
            rtFmtLimit(s.downLimit ?? 0),
            () => _speed('Download limit', 'downLimit', s.downLimit!),
          ),
          tile(
            'Upload limit',
            s.upLimit,
            rtFmtLimit(s.upLimit ?? 0),
            () => _speed('Upload limit', 'upLimit', s.upLimit!),
          ),
        ]),
        section('Peers', <Widget?>[
          number('Min peers', 'minPeers', s.minPeers),
          number('Max peers', 'maxPeers', s.maxPeers),
          number('Min peers when seeding', 'minPeersSeed', s.minPeersSeed),
          number('Max peers when seeding', 'maxPeersSeed', s.maxPeersSeed),
          number('Upload slots per torrent', 'maxUploads', s.maxUploads),
          number(
            'Upload slots in total',
            'maxUploadsGlobal',
            s.maxUploadsGlobal,
            slots: true,
          ),
          number(
            'Download slots in total',
            'maxDownloadsGlobal',
            s.maxDownloadsGlobal,
            slots: true,
          ),
        ]),
        section('Network', <Widget?>[
          toggle('UDP trackers', 'udpTrackers', s.udpTrackers),
          toggle('Peer exchange (PEX)', 'pex', s.pex),
          if (s.dhtMode != null)
            tile('DHT', s.dhtMode, _dhtLabel(s.dhtMode!), () => _dht(s.dhtMode!)),
          if (s.listenPorts != null)
            ListTile(
              title: const Text('Listen port'),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(s.listenPorts!),
                  const Text(
                    'Set in rtorrent.rc; rTorrent opens it when it starts.',
                  ),
                ],
              ),
            ),
        ]),
        section('Disk', <Widget?>[
          tile(
            'Default download folder',
            s.defaultDirectory,
            s.defaultDirectory ?? '',
            () => _folder(s.defaultDirectory!),
          ),
          toggle('Check hash when finished', 'hashOnCompletion', s.hashOnCompletion),
          number('Max open files', 'maxOpenFiles', s.maxOpenFiles),
        ]),
      ],
    );
  }
}

/// A whole number, digits only.
class _NumberDialog extends StatefulWidget {
  const _NumberDialog({required this.title, required this.initial});

  final String title;
  final int initial;

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final TextEditingController _text =
      TextEditingController(text: '${widget.initial}');

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final int? n = int.tryParse(_text.text.trim());
    if (n == null) return;
    Navigator.of(context).pop(n);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _text,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          decoration: const InputDecoration(border: OutlineInputBorder()),
          onSubmitted: (_) => _save(),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}

/// The folder rTorrent downloads to when none is given.
class _FolderDialog extends StatefulWidget {
  const _FolderDialog({required this.initial});

  final String initial;

  @override
  State<_FolderDialog> createState() => _FolderDialogState();
}

class _FolderDialogState extends State<_FolderDialog> {
  late final TextEditingController _text =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final String v = _text.text.trim();
    if (v.isEmpty) return;
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Default download folder'),
        content: TextField(
          controller: _text,
          autofocus: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            helperText: 'A path as the server sees it',
          ),
          onSubmitted: (_) => _save(),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}
