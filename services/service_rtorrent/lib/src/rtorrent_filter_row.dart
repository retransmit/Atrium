import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/rtorrent_torrent.dart';
import 'rtorrent_format.dart';
import 'rtorrent_providers.dart';

/// The list's filters in one scrolling row: a status button that opens a menu
/// of every status with its count, then one chip per label.
class RtorrentFilterRow extends ConsumerWidget {
  const RtorrentFilterRow({required this.instance, super.key});

  final Instance instance;

  /// Menu value for "All statuses"; statuses use their enum index.
  static const int _all = -1;

  void _update(WidgetRef ref, RtorrentFilter Function(RtorrentFilter) change) {
    ref.read(rtorrentFilterProvider(instance).notifier).update(change);
  }

  Future<void> _openMenu(
    BuildContext context,
    WidgetRef ref,
    Map<RtorrentStatus, int> counts,
    int total,
    RtorrentStatus? selected,
  ) async {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final RenderBox button = context.findRenderObject()! as RenderBox;
    final RenderBox overlay = Navigator.of(context, rootNavigator: true)
        .overlay!
        .context
        .findRenderObject()! as RenderBox;
    final Offset topLeft =
        button.localToGlobal(Offset.zero, ancestor: overlay);
    final int? picked = await showMenu<int>(
      context: context,
      useRootNavigator: true,
      position: RelativeRect.fromRect(
        topLeft & button.size,
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<int>>[
        CheckedPopupMenuItem<int>(
          value: _all,
          checked: selected == null,
          child: _MenuRow(label: 'All statuses', count: total),
        ),
        for (final RtorrentStatus s in RtorrentStatus.values)
          CheckedPopupMenuItem<int>(
            value: s.index,
            checked: selected == s,
            child: _MenuRow(
              label: s.label,
              count: counts[s] ?? 0,
              dot: rtStatusTint(scheme, s),
            ),
          ),
      ],
    );
    if (picked == null) return;
    _update(
      ref,
      (RtorrentFilter f) => picked == _all
          ? f.copyWith(clearStatus: true)
          : f.copyWith(status: RtorrentStatus.values[picked]),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<RtorrentTorrent> all =
        ref.watch(rtorrentRawTorrentsProvider(instance)).value ??
            const <RtorrentTorrent>[];
    final RtorrentFilter filter =
        effectiveRtorrentFilter(ref.watch(rtorrentFilterProvider(instance)), all);
    final Map<RtorrentStatus, int> counts = rtorrentStatusCounts(all);
    final RtorrentStatus? status = filter.status;
    final List<String> labels = rtorrentLabels(all);
    final bool anyUnlabelled = all.any((RtorrentTorrent t) => t.label.isEmpty);

    final String buttonText = status == null
        ? 'All statuses · ${all.length}'
        : '${status.label} · ${counts[status] ?? 0}';

    Widget chip(String text, String value) => Padding(
          padding: const EdgeInsets.only(left: Insets.xs),
          child: FilterChip(
            label: Text(text),
            selected: filter.label == value,
            onSelected: (bool on) =>
                _update(ref, (RtorrentFilter f) => f.copyWith(label: on ? value : '')),
          ),
        );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          Builder(
            builder: (BuildContext buttonContext) => FilledButton.tonal(
              style: FilledButton.styleFrom(
                backgroundColor: status == null
                    ? scheme.surfaceContainerHighest
                    : scheme.secondaryContainer,
                foregroundColor: status == null
                    ? scheme.onSurface
                    : scheme.onSecondaryContainer,
                padding: const EdgeInsets.symmetric(horizontal: Insets.md),
              ),
              onPressed: () => _openMenu(
                buttonContext,
                ref,
                counts,
                all.length,
                status,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (status != null) ...<Widget>[
                    _Dot(color: rtStatusTint(scheme, status)),
                    const SizedBox(width: Insets.xs),
                  ],
                  Text(buttonText),
                  const SizedBox(width: Insets.xxs),
                  const Icon(Icons.arrow_drop_down, size: 20),
                ],
              ),
            ),
          ),
          // Labels come from ruTorrent writing d.custom1, so a plain rTorrent
          // has none and no chips are built.
          if (labels.isNotEmpty) ...<Widget>[
            for (final String l in labels) chip(l, l),
            if (anyUnlabelled) chip('No label', rtorrentNoLabel),
          ],
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.label, required this.count, this.dot});

  final String label;
  final int count;
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Row(
      children: <Widget>[
        if (dot != null) ...<Widget>[
          _Dot(color: dot!),
          const SizedBox(width: Insets.sm),
        ],
        Expanded(child: Text(label)),
        const SizedBox(width: Insets.md),
        Text(
          '$count',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}
