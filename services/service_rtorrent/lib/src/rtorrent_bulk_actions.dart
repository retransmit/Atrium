import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

import 'models/rtorrent_torrent.dart';
import 'rtorrent_actions.dart';

/// Asks before removing several torrents: names the first three, counts the
/// rest, and says the files stay, since rTorrent cannot delete them.
Future<bool> confirmRtorrentRemoveMany(
  BuildContext context,
  List<RtorrentTorrent> torrents,
) async {
  final int n = torrents.length;
  final bool? go = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) {
      final ColorScheme scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        title: Text(n == 1 ? 'Remove torrent' : 'Remove $n torrents'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final RtorrentTorrent t in torrents.take(3))
                Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              if (n > 3) Text('and ${n - 3} more'),
              const SizedBox(height: Insets.md),
              Text(
                'rTorrent cannot delete the downloaded files. They stay on the '
                'server until you remove them there.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      );
    },
  );
  return go ?? false;
}

/// Stands in for "no shared label" in the dialog. Never sent to rTorrent.
const String _mixed = '\u0000mixed';

/// Picks one label for several torrents. Their shared label is preselected;
/// when they differ, none is. Null when cancelled or when nothing would
/// change (Save with nothing picked), `''` for No label.
Future<String?> pickRtorrentLabelForMany(
  BuildContext context,
  List<RtorrentTorrent> selected,
  List<String> labels,
) async {
  final Set<String> mine = <String>{
    for (final RtorrentTorrent t in selected) t.label,
  };
  final String current = mine.length == 1 ? mine.single : _mixed;
  final String? picked =
      await pickRtorrentLabel(context, current: current, labels: labels);
  return picked == current ? null : picked;
}
