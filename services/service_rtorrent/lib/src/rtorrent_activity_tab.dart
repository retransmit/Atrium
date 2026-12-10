import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/rtorrent_activity.dart';
import 'models/rtorrent_torrent.dart';
import 'rtorrent_format.dart';
import 'rtorrent_providers.dart';

/// Torrents in error, then what finished and was added, newest first.
/// rTorrent keeps no log, so the timeline comes from each torrent's times.
class RtorrentActivityTab extends ConsumerWidget {
  const RtorrentActivityTab({
    required this.instance,
    required this.onOpen,
    this.now,
    super.key,
  });

  final Instance instance;

  /// Opens a torrent's detail screen.
  final ValueChanged<RtorrentTorrent> onOpen;

  /// Passed in so the "ago" times can be tested.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<RtorrentActivity> value =
        ref.watch(rtorrentActivityProvider(instance));
    return AsyncValueView<RtorrentActivity>(
      value: value,
      onRetry: () => ref.invalidate(rtorrentActivityProvider(instance)),
      data: (RtorrentActivity a) => _list(context, ref, a),
    );
  }

  Widget _list(BuildContext context, WidgetRef ref, RtorrentActivity a) {
    if (a.errors.isEmpty && a.events.isEmpty && a.hasTimes) {
      return const EmptyView(
        icon: Icons.check_circle_outline,
        title: 'All quiet',
        message: 'No errors, and nothing added or finished yet.',
      );
    }
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final DateTime at = now ?? DateTime.now();
    final Map<String, RtorrentTorrent> byHash = <String, RtorrentTorrent>{
      for (final RtorrentTorrent t
          in ref.watch(rtorrentRawTorrentsProvider(instance)).value ??
              const <RtorrentTorrent>[])
        t.hash: t,
    };

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(
            Insets.lg,
            Insets.lg,
            Insets.lg,
            Insets.xs,
          ),
          child: Text(
            text,
            style: theme.textTheme.titleSmall?.copyWith(color: scheme.primary),
          ),
        );

    return ListView(
      padding: const EdgeInsets.only(bottom: Insets.xl),
      children: <Widget>[
        if (a.errors.isNotEmpty) ...<Widget>[
          heading('Errors'),
          for (final RtorrentTorrent t in a.errors)
            ListTile(
              leading: Icon(Icons.error_outline, color: scheme.error),
              title: Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                t.message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.error),
              ),
              onTap: () => onOpen(t),
            ),
        ],
        heading('Recent'),
        if (a.events.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Insets.lg),
            child: Text(
              a.hasTimes
                  ? 'Nothing yet.'
                  : 'rTorrent did not report when torrents were added or '
                      'finished.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          )
        else
          for (final RtorrentActivityEvent e in a.events)
            ListTile(
              leading: Icon(
                e.kind == RtorrentActivityKind.finished
                    ? Icons.download_done
                    : Icons.add_circle_outline,
                color: e.kind == RtorrentActivityKind.finished
                    ? scheme.tertiary
                    : scheme.primary,
              ),
              title: Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${e.kind == RtorrentActivityKind.finished ? 'Finished' : 'Added'}'
                ' · ${rtFmtAgo(e.at, at)} ago',
              ),
              // A torrent removed since has no screen to open.
              onTap: byHash[e.hash] == null ? null : () => onOpen(byHash[e.hash]!),
            ),
      ],
    );
  }
}
