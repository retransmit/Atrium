import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:progress_indicator_m3e/progress_indicator_m3e.dart';

import 'models/rtorrent_detail.dart';
import 'models/rtorrent_times.dart';
import 'models/rtorrent_torrent.dart';
import 'rtorrent_actions.dart';
import 'rtorrent_api.dart';
import 'rtorrent_files_tab.dart';
import 'rtorrent_format.dart';
import 'rtorrent_info_tab.dart';
import 'rtorrent_peers_tab.dart';
import 'rtorrent_providers.dart';
import 'rtorrent_split_button.dart';
import 'rtorrent_torrent_row.dart';
import 'rtorrent_trackers_tab.dart';

/// One torrent: a title block, a hero card with progress, speeds and the main
/// action, then Info, Files, Peers and Trackers tabs.
///
/// The live scalars (status, speeds, progress) come from the list provider that
/// is already polling, so opening this screen does not start a second poll of
/// the same data.
class RtorrentDetailScreen extends ConsumerStatefulWidget {
  const RtorrentDetailScreen({
    required this.instance,
    required this.hash,
    required this.initialName,
    super.key,
  });

  final Instance instance;

  /// The infohash. rTorrent addresses everything by it, and it is stable across
  /// daemon restarts.
  final String hash;

  /// Shown until the list provider resolves, so the title is never empty.
  final String initialName;

  @override
  ConsumerState<RtorrentDetailScreen> createState() =>
      _RtorrentDetailScreenState();
}

class _RtorrentDetailScreenState extends ConsumerState<RtorrentDetailScreen> {
  RtorrentDetailArgs get _args => RtorrentDetailArgs(widget.instance, widget.hash);

  void _refresh() {
    ref.invalidate(rtorrentRawTorrentsProvider(widget.instance));
    ref.invalidate(rtorrentDetailProvider(_args));
    ref.invalidate(rtorrentTimesProvider(_args));
  }

  /// Runs an action; true when it went through.
  Future<bool> _try(Future<void> Function(RtorrentApi api) action) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final RtorrentApi api =
          await ref.read(rtorrentApiProvider(widget.instance).future);
      await action(api);
      return true;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Action failed: $e')));
      return false;
    } finally {
      if (mounted) _refresh();
    }
  }

  Future<void> _run(Future<void> Function(RtorrentApi api) action) async {
    await _try(action);
  }

  Future<void> _remove(RtorrentTorrent t) async {
    if (!await confirmRtorrentRemove(context, t)) return;
    final bool removed = await _try((RtorrentApi api) => api.erase(t.hash));
    if (removed && mounted) await Navigator.of(context).maybePop();
  }

  Future<void> _priority(RtorrentTorrent t) async {
    final int? p = await pickRtorrentPriority(context, t.priority);
    if (p == null) return;
    await _run((RtorrentApi api) => api.setPriority(t.hash, p));
  }

  RtorrentRowActions _actions(RtorrentTorrent t) => RtorrentRowActions(
        onStartStop: () => _run(
          (RtorrentApi api) => t.state == 0 ? api.start(t.hash) : api.stop(t.hash),
        ),
        onClose: () => _run((RtorrentApi api) => api.close(t.hash)),
        onRemove: () => _remove(t),
        onRecheck: () => _run((RtorrentApi api) => api.recheck(t.hash)),
        onReannounce: () => _run((RtorrentApi api) => api.reannounce(t.hash)),
        onPriority: () => _priority(t),
        onLabel: () => runRtorrentLabel(context, ref, widget.instance, t, _run),
        onSetLocation: () =>
            runRtorrentSetLocation(context, ref, widget.instance, t, _run),
      );

  Future<void> _copy(String text) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(const SnackBar(content: Text('Copied')));
  }

  Widget _copyMenu(RtorrentTorrent? t) {
    final String name = t?.name ?? widget.initialName;
    return PopupMenuButton<String>(
      tooltip: 'Copy',
      icon: const Icon(Icons.copy_all_outlined),
      useRootNavigator: true,
      itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'name', child: Text('Name')),
        PopupMenuItem<String>(value: 'hash', child: Text('Hash')),
        PopupMenuItem<String>(value: 'magnet', child: Text('Magnet link')),
      ],
      onSelected: (String v) => _copy(switch (v) {
        'name' => name,
        'hash' => widget.hash,
        _ => rtorrentMagnet(widget.hash, name),
      },),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<RtorrentTorrent?> torrentValue =
        ref.watch(rtorrentTorrentProvider(_args));
    final RtorrentTorrent? torrent = torrentValue.value;

    // Once the list has loaded without this hash, the torrent was removed
    // (here, in the list, or in ruTorrent). Say so rather than show stale data,
    // and stop polling its details: the server has nothing to give for it.
    if (torrentValue.hasValue && torrent == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.initialName, maxLines: 1)),
        body: const EmptyView(
          icon: Icons.delete_sweep_outlined,
          title: 'Torrent removed',
          message: 'It is no longer in rTorrent.',
        ),
      );
    }

    final AsyncValue<RtorrentDetail> detail =
        ref.watch(rtorrentDetailProvider(_args));
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        body: NestedScrollView(
          headerSliverBuilder: (BuildContext context, bool scrolled) => <Widget>[
            SliverAppBar(
              pinned: true,
              actions: <Widget>[_copyMenu(torrent)],
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Insets.lg,
                  0,
                  Insets.lg,
                  Insets.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _TitleBlock(
                      name: torrent?.name ?? widget.initialName,
                      torrent: torrent,
                      fileCount: detail.value?.files.length,
                    ),
                    if (torrent != null) ...<Widget>[
                      const SizedBox(height: Insets.md),
                      _Hero(torrent: torrent, actions: _actions(torrent)),
                    ],
                  ],
                ),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _TabsHeader(color: scheme.surface),
            ),
          ],
          body: AsyncValueView<RtorrentDetail>(
            value: detail,
            onRetry: () => ref.invalidate(rtorrentDetailProvider(_args)),
            data: (RtorrentDetail d) => TabBarView(
              children: <Widget>[
                if (torrent == null)
                  const SizedBox.shrink()
                else
                  RtorrentInfoTab(
                    torrent: torrent,
                    // Times are optional extras; a failed fetch shows dashes.
                    times: ref.watch(rtorrentTimesProvider(_args)).value ??
                        const RtorrentTimes(),
                    now: DateTime.now(),
                  ),
                RtorrentFilesTab(
                  instance: widget.instance,
                  hash: widget.hash,
                  detail: d,
                ),
                RtorrentPeersTab(detail: d),
                RtorrentTrackersTab(
                  instance: widget.instance,
                  hash: widget.hash,
                  detail: d,
                  now: DateTime.now(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A magnet link that re-adds this torrent elsewhere; trackers are not
/// included, so peers come from DHT.
String rtorrentMagnet(String hash, String name) =>
    'magnet:?xt=urn:btih:$hash&dn=${Uri.encodeQueryComponent(name)}';

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.name,
    required this.torrent,
    required this.fileCount,
  });

  final String name;
  final RtorrentTorrent? torrent;
  final int? fileCount;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final RtorrentTorrent? t = torrent;
    final String status = t == null
        ? ''
        : fileCount == null
            ? t.status.label
            : '${t.status.label} · $fileCount ${fileCount == 1 ? 'file' : 'files'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
        if (t != null) ...<Widget>[
          const SizedBox(height: Insets.sm),
          Row(
            children: <Widget>[
              if (t.label.isNotEmpty) ...<Widget>[
                Flexible(
                  flex: 0,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.tertiaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        child: Text(
                          t.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium
                              ?.copyWith(color: scheme.onTertiaryContainer),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Insets.sm),
              ],
              Expanded(
                child: Text(
                  t.hasError ? t.message : status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: t.hasError ? scheme.error : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.torrent, required this.actions});

  final RtorrentTorrent torrent;
  final RtorrentRowActions actions;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final RtorrentTorrent t = torrent;
    final bool done = t.isComplete;
    final bool moving = t.downRate > 0 || t.upRate > 0;
    final String eta = rtFmtEta(t);
    final TextStyle? meta =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Insets.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: <Widget>[
                Text(
                  '${(t.progress * 100).floor()}%',
                  style: theme.textTheme.displaySmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: Insets.sm),
                Expanded(
                  child: Text(
                    '${rtFmtBytes(t.completedBytes)} of ${rtFmtBytes(t.sizeBytes)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: meta,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Insets.md),
            LinearProgressIndicatorM3E(
              value: done ? 1 : t.progress,
              shape: moving ? ProgressM3EShape.wavy : ProgressM3EShape.flat,
              activeColor: rtStatusColor(scheme, t),
              trackColor: scheme.surfaceContainerHighest,
            ),
            const SizedBox(height: Insets.md),
            Row(
              children: <Widget>[
                Icon(Icons.south, size: 16, color: scheme.primary),
                const SizedBox(width: Insets.xxs),
                Flexible(
                  child: Text(
                    rtFmtRate(t.downRate),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: meta,
                  ),
                ),
                const SizedBox(width: Insets.md),
                Icon(Icons.north, size: 16, color: scheme.tertiary),
                const SizedBox(width: Insets.xxs),
                Flexible(
                  child: Text(
                    rtFmtRate(t.upRate),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: meta,
                  ),
                ),
                const SizedBox(width: Insets.md),
                // Every part can shrink, so real rates and a long ETA still
                // fit a small phone at large text.
                Expanded(
                  child: eta == '-'
                      ? const SizedBox.shrink()
                      : Text(
                          '$eta left',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: meta,
                        ),
                ),
              ],
            ),
            const SizedBox(height: Insets.lg),
            RtorrentSplitButton(torrent: t, actions: actions),
          ],
        ),
      ),
    );
  }
}

/// The tab bar, pinned under the app bar once the hero scrolls away.
class _TabsHeader extends SliverPersistentHeaderDelegate {
  const _TabsHeader({required this.color});

  final Color color;

  static const TabBar _tabs = TabBar(
    tabs: <Widget>[
      Tab(text: 'Info'),
      Tab(text: 'Files'),
      Tab(text: 'Peers'),
      Tab(text: 'Trackers'),
    ],
  );

  @override
  double get minExtent => _tabs.preferredSize.height;

  @override
  double get maxExtent => _tabs.preferredSize.height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      Material(color: color, child: _tabs);

  @override
  bool shouldRebuild(_TabsHeader old) => old.color != color;
}
