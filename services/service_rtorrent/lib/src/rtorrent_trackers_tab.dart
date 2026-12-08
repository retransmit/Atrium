import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

import 'models/rtorrent_detail.dart';
import 'rtorrent_format.dart';

/// The torrent's trackers with their health and last scrape. Counts come from
/// optional commands, so on an older rTorrent they read 0 and the announce
/// line is left out.
class RtorrentTrackersTab extends StatelessWidget {
  const RtorrentTrackersTab({required this.detail, required this.now, super.key});

  final RtorrentDetail detail;

  /// Passed in so "Last announce" can be tested.
  final DateTime now;

  static String status(RtorrentTracker t) {
    if (!t.isEnabled) return 'Disabled';
    if (t.failures > 0) return 'Failing';
    if (t.successes > 0) return 'Working';
    return 'Not contacted';
  }

  @override
  Widget build(BuildContext context) {
    if (detail.trackers.isEmpty) {
      return const EmptyView(
        icon: Icons.dns_outlined,
        title: 'No trackers',
        message: 'This torrent announces to no trackers.',
      );
    }
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle? meta =
        theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return ListView.separated(
      padding: const EdgeInsets.all(Insets.lg),
      itemCount: detail.trackers.length,
      separatorBuilder: (_, __) => const SizedBox(height: Insets.md),
      itemBuilder: (BuildContext context, int i) {
        final RtorrentTracker t = detail.trackers[i];
        final String s = status(t);
        final Color dot = switch (s) {
          'Working' => scheme.tertiary,
          'Failing' => scheme.error,
          _ => scheme.outline,
        };
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: Insets.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(t.url, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text('$s · Tier ${t.group}', style: meta),
                  Text(
                    <String>[
                      '${t.seeds} seeds · ${t.leechers} leechers',
                      if (t.lastActivity > 0)
                        'Last announce ${rtFmtAgo(t.lastActivity, now)} ago',
                    ].join(' · '),
                    style: meta,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
