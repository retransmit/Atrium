import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:progress_indicator_m3e/progress_indicator_m3e.dart';

import 'models/rtorrent_torrent.dart';
import 'rtorrent_format.dart';

/// Where a row sits in its group, which decides its corners: the group reads
/// as one rounded block made of rows with small inner corners.
enum RtorrentRowPosition { first, middle, last, only }

RtorrentRowPosition rtorrentRowPosition(int index, int length) {
  if (length <= 1) return RtorrentRowPosition.only;
  if (index == 0) return RtorrentRowPosition.first;
  if (index == length - 1) return RtorrentRowPosition.last;
  return RtorrentRowPosition.middle;
}

/// The per-torrent actions a row's menu offers.
@immutable
class RtorrentRowActions {
  const RtorrentRowActions({
    required this.onStartStop,
    required this.onClose,
    required this.onRemove,
    required this.onRecheck,
    required this.onReannounce,
    required this.onPriority,
    required this.onLabel,
    required this.onSetLocation,
  });

  final VoidCallback onStartStop;
  final VoidCallback onClose;
  final VoidCallback onRemove;
  final VoidCallback onRecheck;
  final VoidCallback onReannounce;
  final VoidCallback onPriority;
  final VoidCallback onLabel;
  final VoidCallback onSetLocation;
}

const Radius _outer = Radius.circular(20);
const Radius _inner = Radius.circular(6);

BorderRadius _corners(RtorrentRowPosition p) => switch (p) {
      RtorrentRowPosition.only => const BorderRadius.all(_outer),
      RtorrentRowPosition.first => const BorderRadius.vertical(
          top: _outer,
          bottom: _inner,
        ),
      RtorrentRowPosition.last => const BorderRadius.vertical(
          top: _inner,
          bottom: _outer,
        ),
      RtorrentRowPosition.middle => const BorderRadius.all(_inner),
    };

/// One torrent in the list: name and label, an expressive progress bar, then
/// progress or ratio on the left and live speed on the right.
class RtorrentTorrentRow extends StatelessWidget {
  const RtorrentTorrentRow({
    required this.torrent,
    required this.position,
    required this.onTap,
    required this.actions,
    this.onLongPress,
    this.selecting = false,
    this.selected = false,
    super.key,
  });

  final RtorrentTorrent torrent;
  final RtorrentRowPosition position;
  final VoidCallback onTap;
  final RtorrentRowActions actions;

  /// Starts selecting with this row.
  final VoidCallback? onLongPress;

  /// The list is in selection mode: a check slot replaces the menu.
  final bool selecting;

  /// This row is one of the selected torrents.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme text = Theme.of(context).textTheme;
    final RtorrentTorrent t = torrent;
    final Color color = rtStatusColor(scheme, t);
    final bool done = t.isComplete;
    final bool moving = t.downRate > 0 || t.upRate > 0;
    final String eta = rtFmtEta(t);
    final BorderRadius corners = _corners(position);

    final String left = done
        ? '${t.status.label} · ${rtFmtBytes(t.sizeBytes)} · '
            'ratio ${t.ratio.toStringAsFixed(2)}'
            '${t.uploadedTotal > 0 ? ' · ${rtFmtBytes(t.uploadedTotal)} up' : ''}'
        : '${(t.progress * 100).toStringAsFixed(0)}% · '
            '${rtFmtBytes(t.completedBytes)} of ${rtFmtBytes(t.sizeBytes)}';
    final TextStyle? meta =
        text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);

    return Padding(
      padding: EdgeInsets.only(
        bottom: position == RtorrentRowPosition.last ||
                position == RtorrentRowPosition.only
            ? 0
            : 2,
      ),
      child: Material(
        color: selected ? scheme.primaryContainer : scheme.surfaceContainer,
        borderRadius: corners,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Insets.md,
              Insets.sm,
              Insets.xxs,
              Insets.sm,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              t.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodyLarge
                                  ?.copyWith(fontWeight: FontWeight.w500),
                            ),
                          ),
                          if (t.label.isNotEmpty) ...<Widget>[
                            const SizedBox(width: Insets.xs),
                            Flexible(
                              flex: 0,
                              child: _LabelChip(label: t.label),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: Insets.xs),
                      // A finished torrent keeps a full bar so the list says
                      // "done" at a glance; its ratio is in the line below. A
                      // ratio bar read as an empty, unstarted torrent. The
                      // wave is spent only on torrents shifting bytes.
                      LinearProgressIndicatorM3E(
                        value: done ? 1 : t.progress,
                        shape: moving
                            ? ProgressM3EShape.wavy
                            : ProgressM3EShape.flat,
                        size: LinearProgressM3ESize.s,
                        activeColor: color,
                        trackColor: scheme.surfaceContainerHighest,
                      ),
                      const SizedBox(height: Insets.xs),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              t.hasError ? t.message : left,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.hasError
                                  ? meta?.copyWith(color: scheme.error)
                                  : meta,
                            ),
                          ),
                          if (t.downRate > 0) ...<Widget>[
                            Icon(Icons.south, size: 12, color: color),
                            Flexible(
                              child: Text(
                                eta == '-'
                                    ? rtFmtRate(t.downRate)
                                    : '${rtFmtRate(t.downRate)} · $eta',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: meta?.copyWith(color: color),
                              ),
                            ),
                          ] else if (t.upRate > 0) ...<Widget>[
                            Icon(Icons.north, size: 12, color: color),
                            Flexible(
                              child: Text(
                                rtFmtRate(t.upRate),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: meta?.copyWith(color: color),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (selecting)
                  Semantics(
                    selected: selected,
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Icon(
                        selected
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: selected ? scheme.primary : scheme.outline,
                      ),
                    ),
                  )
                else
                  RtorrentRowMenu(
                    isStopped: t.state == 0,
                    isOpen: t.isOpen,
                    actions: actions,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LabelChip extends StatelessWidget {
  const _LabelChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 110),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: scheme.onTertiaryContainer),
          ),
        ),
      ),
    );
  }
}

/// A row's overflow menu of per-torrent actions.
class RtorrentRowMenu extends StatelessWidget {
  const RtorrentRowMenu({
    required this.isStopped,
    required this.isOpen,
    required this.actions,
    super.key,
  });

  final bool isStopped;
  final bool isOpen;
  final RtorrentRowActions actions;

  static PopupMenuItem<String> _item(
    String value,
    IconData icon,
    String label,
  ) {
    return PopupMenuItem<String>(
      value: value,
      child: ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Torrent actions',
      useRootNavigator: true,
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        _item(
          'startStop',
          isStopped ? Icons.play_arrow : Icons.pause,
          isStopped ? 'Start' : 'Stop',
        ),
        // Closing frees the file handles, which is rTorrent's own step between
        // stopped and removed. Only worth offering while the torrent is open.
        if (isOpen) _item('close', Icons.eject_outlined, 'Close'),
        _item('recheck', Icons.fact_check_outlined, 'Check hash'),
        _item('reannounce', Icons.campaign_outlined, 'Ask tracker for peers'),
        const PopupMenuDivider(),
        _item('priority', Icons.low_priority, 'Priority'),
        _item('label', Icons.label_outline, 'Label'),
        _item('location', Icons.drive_file_move_outline, 'Set location'),
        const PopupMenuDivider(),
        _item('remove', Icons.delete_outline, 'Remove'),
      ],
      onSelected: (String value) {
        switch (value) {
          case 'startStop':
            actions.onStartStop();
          case 'close':
            actions.onClose();
          case 'recheck':
            actions.onRecheck();
          case 'reannounce':
            actions.onReannounce();
          case 'priority':
            actions.onPriority();
          case 'label':
            actions.onLabel();
          case 'location':
            actions.onSetLocation();
          case 'remove':
            actions.onRemove();
        }
      },
    );
  }
}
