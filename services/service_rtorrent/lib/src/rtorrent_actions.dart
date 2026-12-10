import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/rtorrent_torrent.dart';
import 'rtorrent_api.dart';
import 'rtorrent_providers.dart';

/// Runs one API call the way a screen does: errors to a snackbar, then a
/// refresh. Both the list and the detail screen hand theirs to the flows here.
typedef RtorrentRun = Future<void> Function(
  Future<void> Function(RtorrentApi api) action,
);

/// Asks before removing a torrent. Says plainly that the files stay, since
/// rTorrent, unlike every other client Atrium talks to, cannot delete them.
Future<bool> confirmRtorrentRemove(
  BuildContext context,
  RtorrentTorrent t,
) async {
  final bool? go = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: const Text('Remove torrent'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(t.name),
          const SizedBox(height: Insets.md),
          Text(
            'rTorrent cannot delete the downloaded files. They stay in\n'
            '${t.directory}\n'
            'until you remove them on the server.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  return go ?? false;
}

/// Picks a torrent priority. Null when cancelled or unchanged.
Future<int?> pickRtorrentPriority(BuildContext context, int current) async {
  final int? priority = await showDialog<int>(
    context: context,
    builder: (BuildContext context) => SimpleDialog(
      title: const Text('Priority'),
      children: <Widget>[
        for (final (int value, String label) in const <(int, String)>[
          (0, 'Off'),
          (1, 'Low'),
          (2, 'Normal'),
          (3, 'High'),
        ])
          ListTile(
            selected: value == current,
            title: Text(label),
            trailing: value == current ? const Icon(Icons.check) : null,
            onTap: () => Navigator.of(context).pop(value),
          ),
      ],
    ),
  );
  return priority == current ? null : priority;
}

/// Picks a label: an existing one, a new one, or none. Returns `''` for No
/// label, null when cancelled.
Future<String?> pickRtorrentLabel(
  BuildContext context, {
  required String current,
  required List<String> labels,
}) =>
    showDialog<String>(
      context: context,
      builder: (BuildContext context) =>
          _LabelDialog(current: current, labels: labels),
    );

/// Asks for the folder rTorrent should look in. Null when cancelled, empty or
/// unchanged.
Future<String?> pickRtorrentLocation(
  BuildContext context, {
  required String current,
}) =>
    showDialog<String>(
      context: context,
      builder: (BuildContext context) => _LocationDialog(current: current),
    );

/// The label flow from a menu: pick, then write it if it changed.
Future<void> runRtorrentLabel(
  BuildContext context,
  WidgetRef ref,
  Instance instance,
  RtorrentTorrent t,
  RtorrentRun run,
) async {
  final List<RtorrentTorrent> all =
      ref.read(rtorrentRawTorrentsProvider(instance)).value ??
          const <RtorrentTorrent>[];
  final String? label = await pickRtorrentLabel(
    context,
    current: t.label,
    labels: rtorrentLabels(all),
  );
  if (label == null || label == t.label) return;
  await run((RtorrentApi api) => api.setLabel(t.hash, label));
}

/// The set-location flow from a menu: read where rTorrent looks now, ask for
/// the new folder, then point it there.
Future<void> runRtorrentSetLocation(
  BuildContext context,
  WidgetRef ref,
  Instance instance,
  RtorrentTorrent t,
  RtorrentRun run,
) async {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  String current;
  try {
    final RtorrentApi api = await ref.read(rtorrentApiProvider(instance).future);
    current = await api.location(t.hash);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not read the location: $e')));
    return;
  }
  if (!context.mounted) return;
  final String? folder = await pickRtorrentLocation(context, current: current);
  if (folder == null) return;
  await run((RtorrentApi api) => api.setLocation(t.hash, folder));
}

class _LabelDialog extends StatefulWidget {
  const _LabelDialog({required this.current, required this.labels});

  final String current;
  final List<String> labels;

  @override
  State<_LabelDialog> createState() => _LabelDialogState();
}

class _LabelDialogState extends State<_LabelDialog> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final String label = _text.text.trim();
    Navigator.of(context).pop(label.isEmpty ? widget.current : label);
  }

  @override
  Widget build(BuildContext context) {
    Widget chip(String text, String value) => ChoiceChip(
          label: Text(text),
          selected: widget.current == value,
          onSelected: (_) => Navigator.of(context).pop(value),
        );
    return AlertDialog(
      title: const Text('Label'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: Insets.sm,
              runSpacing: Insets.sm,
              children: <Widget>[
                for (final String l in widget.labels) chip(l, l),
                chip('No label', ''),
              ],
            ),
            const SizedBox(height: Insets.lg),
            TextField(
              controller: _text,
              decoration: const InputDecoration(
                hintText: 'New label',
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
            ),
          ],
        ),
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
}

class _LocationDialog extends StatefulWidget {
  const _LocationDialog({required this.current});

  final String current;

  @override
  State<_LocationDialog> createState() => _LocationDialogState();
}

class _LocationDialogState extends State<_LocationDialog> {
  late final TextEditingController _text =
      TextEditingController(text: widget.current);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final String folder = _text.text.trim();
    Navigator.of(context).pop(
      folder.isEmpty || folder == widget.current ? null : folder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Set location'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: _text,
              decoration: const InputDecoration(
                labelText: 'Folder on the server',
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: Insets.md),
            // rTorrent only changes where it looks; saying "move" would promise
            // something it cannot do.
            Text(
              "This doesn't move the files. Move them on the server first, or "
              'the torrent will show as missing.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Set location')),
      ],
    );
  }
}
