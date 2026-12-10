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

  /// The drawn height shared by the status button and the label chips, so
  /// the row reads as one set of pills.
  static const double _pillHeight = 40;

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
      // Anchored to the button's bottom edge so the menu drops below it
      // instead of covering it.
      position: RelativeRect.fromRect(
        Rect.fromLTWH(
          topLeft.dx,
          topLeft.dy + button.size.height,
          button.size.width,
          0,
        ),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<int>>[
        PopupMenuItem<int>(
          value: _all,
          child: _MenuRow(
            label: 'All statuses',
            count: total,
            selected: selected == null,
          ),
        ),
        for (final RtorrentStatus s in RtorrentStatus.values)
          PopupMenuItem<int>(
            value: s.index,
            child: _MenuRow(
              label: s.label,
              count: counts[s] ?? 0,
              dot: rtStatusTint(scheme, s),
              selected: selected == s,
            ),
          ),
      ],
    );
    // A failed poll can take the row away while the menu is still open;
    // its ref is gone then, so the pick is dropped.
    if (picked == null || !context.mounted) return;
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
          child: SizedBox(
            height: _pillHeight,
            child: FilterChip(
            label: Text(text),
            selected: filter.label == value,
            // The fill already marks the pick, and a checkmark would widen
            // the chip and shove the rest of the row sideways.
            showCheckmark: false,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const StadiumBorder(),
            side: BorderSide.none,
            backgroundColor: scheme.surfaceContainerHighest,
            selectedColor: scheme.secondaryContainer,
            labelStyle: TextStyle(
              color: filter.label == value
                  ? scheme.onSecondaryContainer
                  : scheme.onSurface,
            ),
            padding: const EdgeInsets.symmetric(horizontal: Insets.xs),
            labelPadding: const EdgeInsets.symmetric(horizontal: Insets.sm),
            visualDensity: VisualDensity.standard,
            onSelected: (bool on) =>
                _update(ref, (RtorrentFilter f) => f.copyWith(label: on ? value : '')),
            ),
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
                padding: const EdgeInsets.symmetric(horizontal: Insets.lg),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: const Size(0, _pillHeight),
                maximumSize: const Size(double.infinity, _pillHeight),
                shape: const StadiumBorder(),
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
  const _MenuRow({
    required this.label,
    required this.count,
    required this.selected,
    this.dot,
  });

  final String label;
  final int count;
  final bool selected;
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    // One fixed slot ahead of every name, holding the check, the status dot
    // or nothing, so all the names start in the same column.
    return Row(
      children: <Widget>[
        SizedBox(
          width: 20,
          child: Center(
            child: selected
                ? Icon(Icons.check, size: 18, color: scheme.primary)
                : dot == null
                    ? null
                    : _Dot(color: dot!),
          ),
        ),
        const SizedBox(width: Insets.md),
        Expanded(
          child: Text(
            label,
            style: selected
                ? TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)
                : null,
          ),
        ),
        const SizedBox(width: Insets.lg),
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
