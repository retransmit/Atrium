import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:progress_indicator_m3e/progress_indicator_m3e.dart';

import 'models/rtorrent_detail.dart';
import 'rtorrent_format.dart';

/// Connected peers: who they are, how much they have, and the rates both ways.
class RtorrentPeersTab extends StatelessWidget {
  const RtorrentPeersTab({required this.detail, super.key});

  final RtorrentDetail detail;

  @override
  Widget build(BuildContext context) {
    if (detail.peers.isEmpty) {
      return const EmptyView(
        icon: Icons.people_outline,
        title: 'No peers',
        message: 'Nothing is connected right now.',
      );
    }
    final ThemeData theme = Theme.of(context);
    final TextStyle? meta =
        theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return ListView.separated(
      padding: const EdgeInsets.all(Insets.lg),
      itemCount: detail.peers.length,
      separatorBuilder: (_, __) => const SizedBox(height: Insets.md),
      itemBuilder: (BuildContext context, int i) {
        final RtorrentPeer p = detail.peers[i];
        return Row(
          children: <Widget>[
            Icon(
              p.isEncrypted ? Icons.lock_outline : Icons.lock_open_outlined,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: Insets.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(p.address, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(
                    p.client.isEmpty ? 'Unknown client' : p.client,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: meta,
                  ),
                  const SizedBox(height: Insets.xs),
                  LinearProgressIndicatorM3E(
                    value: p.progress,
                    shape: ProgressM3EShape.flat,
                    size: LinearProgressM3ESize.s,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Insets.md),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text('${(p.progress * 100).toStringAsFixed(0)}%', style: meta),
                Text('↓ ${rtFmtRate(p.downRate)}', style: meta),
                Text('↑ ${rtFmtRate(p.upRate)}', style: meta),
              ],
            ),
          ],
        );
      },
    );
  }
}
