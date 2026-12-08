import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:progress_indicator_m3e/progress_indicator_m3e.dart';

import 'models/rtorrent_detail.dart';
import 'models/rtorrent_torrent.dart';
import 'rtorrent_actions.dart';
import 'rtorrent_api.dart';
import 'rtorrent_format.dart';
import 'rtorrent_providers.dart';
import 'rtorrent_split_button.dart';
import 'rtorrent_torrent_row.dart';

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
    final AsyncValue<RtorrentDetail> detail =
        ref.watch(rtorrentDetailProvider(_args));

    // Once the list has loaded without this hash, the torrent was removed
    // (here, in the list, or in ruTorrent). Say so rather than show stale data.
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
                _OverviewTab(torrent: torrent, detail: d),
                _FilesTab(instance: widget.instance, hash: widget.hash, detail: d),
                _PeersTab(detail: d),
                _TrackersTab(detail: d),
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
                Flexible(child: Text(rtFmtRate(t.downRate), maxLines: 1, style: meta)),
                const SizedBox(width: Insets.md),
                Icon(Icons.north, size: 16, color: scheme.tertiary),
                const SizedBox(width: Insets.xxs),
                Flexible(child: Text(rtFmtRate(t.upRate), maxLines: 1, style: meta)),
                const Spacer(),
                if (eta != '-') Text('$eta left', maxLines: 1, style: meta),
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

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({required this.torrent, required this.detail});

  final RtorrentTorrent? torrent;
  final RtorrentDetail detail;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final RtorrentTorrent? t = torrent;
    return ListView(
      padding: Insets.page,
      children: <Widget>[
        if (t != null) ...<Widget>[
          LinearProgressIndicatorM3E(
            value: t.progress,
            shape: (t.downRate > 0 || t.upRate > 0)
                ? ProgressM3EShape.wavy
                : ProgressM3EShape.flat,
            activeColor: rtStatusColor(scheme, t),
            trackColor: scheme.surfaceContainerHighest,
          ),
          const SizedBox(height: Insets.md),
          _KeyValue('Status', t.status.label),
          _KeyValue('Progress', '${(t.progress * 100).toStringAsFixed(1)}%'),
          _KeyValue('Remaining', rtFmtBytes(t.leftBytes)),
          _KeyValue('Down', rtFmtRate(t.downRate)),
          _KeyValue('Up', rtFmtRate(t.upRate)),
          _KeyValue('Uploaded', rtFmtBytes(t.uploadedTotal)),
          _KeyValue('Ratio', t.ratio.toStringAsFixed(3)),
          _KeyValue(
            'Peers',
            '${t.peersComplete} seeds, ${t.peersConnected} connected',
          ),
          if (rtFmtEta(t) != '-') _KeyValue('ETA', rtFmtEta(t)),
          _KeyValue('Priority', t.priorityLabel),
          // The three flags are shown as they are rather than folded away: on
          // rTorrent "stopped", "closed" and "inactive" are genuinely different
          // states, and the single status line above cannot say all three.
          _KeyValue('Started', t.state == 1 ? 'Yes' : 'No'),
          _KeyValue('Open', t.isOpen ? 'Yes' : 'No'),
          _KeyValue('Active', t.isActive ? 'Yes' : 'No'),
          _KeyValue('Directory', t.directory),
          _KeyValue('Hash', t.hash),
        ],
        _KeyValue('Files', '${detail.files.length}'),
        _KeyValue('Trackers', '${detail.trackers.length}'),
      ],
    );
  }
}

class _FilesTab extends ConsumerStatefulWidget {
  const _FilesTab({
    required this.instance,
    required this.hash,
    required this.detail,
  });

  final Instance instance;
  final String hash;
  final RtorrentDetail detail;

  @override
  ConsumerState<_FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends ConsumerState<_FilesTab> {
  bool _busy = false;

  Future<void> _setPriority(int index, int priority) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final RtorrentApi api =
          await ref.read(rtorrentApiProvider(widget.instance).future);
      await api.setFilePriority(widget.hash, index, priority);
      ref.invalidate(
        rtorrentDetailProvider(
          RtorrentDetailArgs(widget.instance, widget.hash),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not update: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<RtorrentFile> files = widget.detail.files;
    if (files.isEmpty) {
      return const EmptyView(
        icon: Icons.insert_drive_file_outlined,
        title: 'No files',
        message: 'rTorrent has no file list for this torrent yet.',
      );
    }
    return ListView.builder(
      padding: Insets.page,
      itemCount: files.length,
      itemBuilder: (BuildContext context, int i) {
        final RtorrentFile f = files[i];
        return ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(f.displayName),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const SizedBox(height: Insets.xxs),
              LinearProgressIndicatorM3E(
                value: f.progress,
                // A file's own progress never animates, so it stays flat.
                shape: ProgressM3EShape.flat,
                size: LinearProgressM3ESize.s,
              ),
              const SizedBox(height: Insets.xxs),
              Text(
                '${(f.progress * 100).toStringAsFixed(0)}% - '
                '${rtFmtBytes(f.sizeBytes)} - ${f.priorityLabel} priority',
              ),
            ],
          ),
          // Three states, not a checkbox: rTorrent distinguishes high from
          // normal, which a tick box cannot express.
          trailing: PopupMenuButton<int>(
            enabled: !_busy,
            icon: const Icon(Icons.more_vert),
            initialValue: f.priority,
            itemBuilder: (BuildContext context) => const <PopupMenuEntry<int>>[
              PopupMenuItem<int>(value: 0, child: Text('Skip')),
              PopupMenuItem<int>(value: 1, child: Text('Normal')),
              PopupMenuItem<int>(value: 2, child: Text('High')),
            ],
            onSelected: (int p) => _setPriority(i, p),
          ),
        );
      },
    );
  }
}

class _PeersTab extends StatelessWidget {
  const _PeersTab({required this.detail});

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
    return ListView.builder(
      padding: Insets.page,
      itemCount: detail.peers.length,
      itemBuilder: (BuildContext context, int i) {
        final RtorrentPeer p = detail.peers[i];
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            p.isEncrypted ? Icons.lock_outline : Icons.lock_open_outlined,
          ),
          title: Text(p.address),
          subtitle: Text(
            '${p.client.isEmpty ? 'Unknown client' : p.client} - '
            '${(p.progress * 100).toStringAsFixed(0)}%',
          ),
          trailing: Text(
            '${rtFmtRate(p.downRate)}\n${rtFmtRate(p.upRate)}',
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        );
      },
    );
  }
}

class _TrackersTab extends StatelessWidget {
  const _TrackersTab({required this.detail});

  final RtorrentDetail detail;

  @override
  Widget build(BuildContext context) {
    if (detail.trackers.isEmpty) {
      return const EmptyView(
        icon: Icons.dns_outlined,
        title: 'No trackers',
        message: 'This torrent announces to no trackers.',
      );
    }
    return ListView.builder(
      padding: Insets.page,
      itemCount: detail.trackers.length,
      itemBuilder: (BuildContext context, int i) {
        final RtorrentTracker tr = detail.trackers[i];
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            tr.isEnabled ? Icons.check_circle_outline : Icons.block_outlined,
          ),
          title: Text(tr.url, maxLines: 2),
          // rTorrent exposes no per-tracker seed/peer counts, so the group
          // (its name for a tier) and the enabled flag are all there is.
          subtitle: Text(
            'Tier ${tr.group}${tr.isEnabled ? '' : ' - disabled'}',
          ),
        );
      },
    );
  }
}

class _KeyValue extends StatelessWidget {
  const _KeyValue(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Insets.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}
