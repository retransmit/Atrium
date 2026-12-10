import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models/rtorrent_times.dart';
import 'models/rtorrent_torrent.dart';
import 'rtorrent_format.dart';

/// The numbers that matter about a torrent as a 3x2 grid, then where it lives
/// and its hash.
class RtorrentInfoTab extends StatelessWidget {
  const RtorrentInfoTab({
    required this.torrent,
    required this.times,
    required this.now,
    super.key,
  });

  final RtorrentTorrent torrent;
  final RtorrentTimes times;

  /// Passed in so the time tiles can be tested.
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final RtorrentTorrent t = torrent;
    final List<(String, String)> tiles = <(String, String)>[
      (t.ratio.toStringAsFixed(2), 'Ratio'),
      ('${t.peersComplete} / ${t.peersConnected}', 'Seeds / peers'),
      (t.priorityLabel, 'Priority'),
      (rtFmtBytes(t.uploadedTotal), 'Uploaded'),
      // Time since it last started, and only while it runs: a stopped
      // torrent is not active, whatever the old timestamp says.
      (t.state == 1 ? rtFmtAgo(times.startedAt, now) : '-', 'Active'),
      (rtFmtDay(times.addedAt, now), 'Added'),
    ];
    return ListView(
      padding: const EdgeInsets.all(Insets.lg),
      children: <Widget>[
        for (int row = 0; row < 2; row++) ...<Widget>[
          if (row == 1) const SizedBox(height: 3),
          Row(
            children: <Widget>[
              for (int col = 0; col < 3; col++) ...<Widget>[
                if (col > 0) const SizedBox(width: 3),
                Expanded(
                  child: _Tile(
                    value: tiles[row * 3 + col].$1,
                    label: tiles[row * 3 + col].$2,
                    corners: _corners(row, col),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: Insets.lg),
        _CopyRow(label: 'Save path', value: t.directory),
        _CopyRow(label: 'Hash', value: t.hash),
      ],
    );
  }

  /// The grid reads as one rounded block: rounded at its four outer corners,
  /// square where tiles meet.
  static BorderRadius _corners(int row, int col) {
    const Radius outer = Radius.circular(18);
    const Radius inner = Radius.zero;
    return BorderRadius.only(
      topLeft: row == 0 && col == 0 ? outer : inner,
      topRight: row == 0 && col == 2 ? outer : inner,
      bottomLeft: row == 1 && col == 0 ? outer : inner,
      bottomRight: row == 1 && col == 2 ? outer : inner,
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.value, required this.label, required this.corners});

  final String value;
  final String label;
  final BorderRadius corners;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: corners,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _CopyRow extends StatelessWidget {
  const _CopyRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Insets.xs),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                SelectableText(value, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy ${label.toLowerCase()}',
            icon: const Icon(Icons.copy_outlined, size: 20),
            onPressed: () async {
              final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
              await Clipboard.setData(ClipboardData(text: value));
              messenger.showSnackBar(const SnackBar(content: Text('Copied')));
            },
          ),
        ],
      ),
    );
  }
}
