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

  /// `50000-50000` is one port; a real range stays a range.
  static String _ports(String range) {
    final List<String> ends = range.split('-');
    return ends.length == 2 && ends[0] == ends[1] ? ends[0] : range;
  }

  Widget _list(BuildContext context, RtorrentSettings s) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    _Row? value(
      IconData icon,
      String title,
      String? about,
      Object? v,
      String shown,
      VoidCallback? onTap,
    ) =>
        v == null
            ? null
            : _Row(
                icon: icon,
                title: title,
                about: about,
                trailing: Text(
                  shown,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: onTap == null ? scheme.onSurfaceVariant : scheme.primary,
                  ),
                ),
                onTap: onTap,
              );

    _Row? number(
      IconData icon,
      String title,
      String? about,
      String field,
      int? v, {
      bool slots = false,
    }) =>
        value(
          icon,
          title,
          about,
          v,
          slots ? _slots(v ?? 0) : '${v ?? 0}',
          () => _number(title, field, v!),
        );

    _Row? toggle(IconData icon, String title, String about, String field, bool? v) =>
        v == null
            ? null
            : _Row(
                icon: icon,
                title: title,
                about: about,
                trailing: Switch(value: v, onChanged: (bool on) => _toggle(field, on)),
                onTap: () => _toggle(field, !v),
              );

    return ListView(
      padding: const EdgeInsets.fromLTRB(Insets.md, Insets.sm, Insets.md, Insets.xl),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Insets.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.info_outline, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: Insets.sm),
              Expanded(
                child: Text(
                  'Changes apply right away and last until rTorrent '
                  'restarts. To keep them, set them in rtorrent.rc too.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
        _Group(title: 'Speed', rows: <_Row?>[
          value(
            Icons.south,
            'Download limit',
            null,
            s.downLimit,
            rtFmtLimit(s.downLimit ?? 0),
            () => _speed('Download limit', 'downLimit', s.downLimit!),
          ),
          value(
            Icons.north,
            'Upload limit',
            null,
            s.upLimit,
            rtFmtLimit(s.upLimit ?? 0),
            () => _speed('Upload limit', 'upLimit', s.upLimit!),
          ),
        ],
        ),
        _Group(title: 'Peers', rows: <_Row?>[
          number(Icons.group_outlined, 'Min peers', 'While downloading', 'minPeers', s.minPeers),
          number(Icons.groups_outlined, 'Max peers', 'While downloading', 'maxPeers', s.maxPeers),
          number(Icons.group_outlined, 'Min peers when seeding', null, 'minPeersSeed', s.minPeersSeed),
          number(Icons.groups_outlined, 'Max peers when seeding', null, 'maxPeersSeed', s.maxPeersSeed),
          number(
            Icons.upload_outlined,
            'Upload slots per torrent',
            'Peers each torrent uploads to',
            'maxUploads',
            s.maxUploads,
          ),
          number(
            Icons.cloud_upload_outlined,
            'Upload slots in total',
            'Across all torrents',
            'maxUploadsGlobal',
            s.maxUploadsGlobal,
            slots: true,
          ),
          number(
            Icons.cloud_download_outlined,
            'Download slots in total',
            'Torrents downloading at once',
            'maxDownloadsGlobal',
            s.maxDownloadsGlobal,
            slots: true,
          ),
        ],
        ),
        _Group(title: 'Network', rows: <_Row?>[
          toggle(Icons.dns_outlined, 'UDP trackers', 'Announce to udp:// trackers', 'udpTrackers', s.udpTrackers),
          toggle(Icons.share_outlined, 'Peer exchange (PEX)', 'Find peers through other peers', 'pex', s.pex),
          if (s.dhtMode != null)
            value(
              Icons.hub_outlined,
              'DHT',
              'Find peers without a tracker',
              s.dhtMode,
              _dhtLabel(s.dhtMode!),
              () => _dht(s.dhtMode!),
            ),
          if (s.listenPorts != null)
            value(
              Icons.lan_outlined,
              'Listen port',
              'Set in rtorrent.rc; rTorrent opens it when it starts.',
              s.listenPorts,
              _ports(s.listenPorts!),
              null,
            ),
        ],
        ),
        _Group(title: 'Disk', rows: <_Row?>[
          if (s.defaultDirectory != null)
            _Row(
              icon: Icons.folder_outlined,
              title: 'Default download folder',
              about: s.defaultDirectory,
              onTap: () => _folder(s.defaultDirectory!),
            ),
          toggle(
            Icons.fact_check_outlined,
            'Check hash when finished',
            'Verify the data once a torrent completes',
            'hashOnCompletion',
            s.hashOnCompletion,
          ),
          number(
            Icons.description_outlined,
            'Max open files',
            'Files rTorrent keeps open at once',
            'maxOpenFiles',
            s.maxOpenFiles,
          ),
        ],
        ),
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

/// One section: its heading, then its rows joined into a rounded block,
/// the same shape as the torrent list's rows. Rows the server did not report
/// are null and left out; an empty section is not shown.
class _Group extends StatelessWidget {
  const _Group({required this.title, required this.rows});

  final String title;
  final List<_Row?> rows;

  static const Radius _outer = Radius.circular(20);
  static const Radius _inner = Radius.circular(6);

  @override
  Widget build(BuildContext context) {
    final List<_Row> shown = <_Row>[...rows.whereType<_Row>()];
    if (shown.isEmpty) return const SizedBox.shrink();
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Insets.md),
      child: Column(
        key: ValueKey<String>('rt-settings-group-$title'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(Insets.sm, 0, Insets.sm, Insets.sm),
            child: Text(
              title,
              style: theme.textTheme.titleSmall
                  ?.copyWith(color: theme.colorScheme.primary),
            ),
          ),
          for (int i = 0; i < shown.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == shown.length - 1 ? 0 : 2),
              child: Material(
                color: theme.colorScheme.surfaceContainer,
                borderRadius: BorderRadius.vertical(
                  top: i == 0 ? _outer : _inner,
                  bottom: i == shown.length - 1 ? _outer : _inner,
                ),
                clipBehavior: Clip.antiAlias,
                child: shown[i],
              ),
            ),
        ],
      ),
    );
  }
}

/// A setting: a tonal icon, its name and what it controls, then its value
/// or switch at the end.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.about,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? about;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.md),
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20, color: scheme.onSecondaryContainer),
            ),
            const SizedBox(width: Insets.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: theme.textTheme.bodyLarge),
                  if (about != null)
                    Text(
                      about!,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: Insets.sm),
              // The value sits at the end and takes only what it needs, up to
              // a cap, so the name keeps its room on a small phone at large
              // text.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: trailing,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

