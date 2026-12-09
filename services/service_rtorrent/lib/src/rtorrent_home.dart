import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'models/rtorrent_torrent.dart';
import 'rtorrent_add_sheet.dart';
import 'rtorrent_api.dart';
import 'rtorrent_detail_screen.dart';
import 'rtorrent_filter_row.dart';
import 'rtorrent_providers.dart';
import 'rtorrent_speed_history.dart';
import 'rtorrent_speed_tiles.dart';
import 'rtorrent_torrent_row.dart';

/// rTorrent's per-instance screen: the torrent list plus global controls.
///
/// Owns its whole scaffold (app bar, search, Add button) rather than sitting
/// inside the shell's generic one, so the list can have a large title and,
/// later, its own bottom bar.
class RtorrentHome extends ConsumerStatefulWidget {
  const RtorrentHome({required this.instance, this.drawer, super.key});

  final Instance instance;

  /// The app's services drawer. The shell passes it; tests leave it out.
  final Widget? drawer;

  @override
  ConsumerState<RtorrentHome> createState() => _RtorrentHomeState();
}

class _RtorrentHomeState extends ConsumerState<RtorrentHome> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _search = TextEditingController();
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _showSavedSearch();
    _dropGoneLabelAfterFrame();
  }

  @override
  void didUpdateWidget(RtorrentHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The app reuses this screen when the user opens another rTorrent
    // instance, so the search bar has to follow that instance's filter.
    if (oldWidget.instance != widget.instance) {
      _showSavedSearch();
      _dropGoneLabelAfterFrame();
    }
  }

  /// The list may already be loaded (the dashboard polls it too), and a
  /// listener only hears later loads, so check what is there once the first
  /// frame is up. Providers cannot be written while building.
  void _dropGoneLabelAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _dropGoneLabel(
        ref.read(rtorrentRawTorrentsProvider(widget.instance)).value,
      );
    });
  }

  /// A label whose last torrent went away is dropped from the filter, so it
  /// does not quietly come back when a torrent with that label shows up.
  void _dropGoneLabel(List<RtorrentTorrent>? list) {
    if (list == null) return;
    final RtorrentFilter current =
        ref.read(rtorrentFilterProvider(widget.instance));
    final RtorrentFilter applied = effectiveRtorrentFilter(current, list);
    if (applied.label != current.label) {
      ref.read(rtorrentFilterProvider(widget.instance).notifier).state =
          current.copyWith(label: applied.label);
    }
  }

  /// The filter outlives this screen, so a search left running when the user
  /// went elsewhere is still narrowing the list. Show it rather than filter
  /// silently.
  void _showSavedSearch() {
    final String query = ref.read(rtorrentFilterProvider(widget.instance)).query;
    _search.text = query;
    _searching = query.isNotEmpty;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setQuery(String query) {
    ref
        .read(rtorrentFilterProvider(widget.instance).notifier)
        .update((RtorrentFilter f) => f.copyWith(query: query));
  }

  void _closeSearch() {
    _search.clear();
    _setQuery('');
    setState(() => _searching = false);
  }

  void _onBack() {
    final ScaffoldState? scaffold = _scaffoldKey.currentState;
    if (scaffold?.isDrawerOpen ?? false) {
      scaffold!.closeDrawer();
      return;
    }
    if (_searching) {
      _closeSearch();
      return;
    }
    context.goNamed(AtriumRoutes.dashboardName);
  }

  Widget _appBar() {
    if (_searching) {
      return SliverAppBar(
        pinned: true,
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: 'Close search',
          icon: const Icon(Icons.arrow_back),
          onPressed: _closeSearch,
        ),
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: Insets.md),
          child: SearchBar(
            controller: _search,
            autoFocus: true,
            hintText: 'Search torrents',
            elevation: const WidgetStatePropertyAll<double>(0),
            constraints: const BoxConstraints(minHeight: 48, maxHeight: 48),
            onChanged: _setQuery,
          ),
        ),
      );
    }
    return SliverAppBar.large(
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Flexible(
            child: Text(widget.instance.name, overflow: TextOverflow.ellipsis),
          ),
          if (widget.instance.kind.isBeta) ...<Widget>[
            const SizedBox(width: Insets.sm),
            const BetaBadge(),
          ],
        ],
      ),
      actions: <Widget>[
        IconButton(
          tooltip: 'Search',
          icon: const Icon(Icons.search),
          onPressed: () => setState(() => _searching = true),
        ),
        _SortButton(instance: widget.instance),
      ],
    );
  }

  void _refresh() {
    // The raw provider owns the fetch; invalidating only the derived filtered
    // one would re-filter stale data without going back to the server.
    ref.invalidate(rtorrentRawTorrentsProvider(widget.instance));
    ref.invalidate(rtorrentGlobalProvider(widget.instance));
  }

  Future<void> _run(Future<void> Function(RtorrentApi api) action) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final RtorrentApi api =
          await ref.read(rtorrentApiProvider(widget.instance).future);
      await action(api);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Action failed: $e')));
    } finally {
      if (mounted) _refresh();
    }
  }

  Future<void> _confirmRemove(RtorrentTorrent t) async {
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Remove torrent'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(t.name),
            const SizedBox(height: Insets.md),
            // Said plainly because it is the one place rTorrent differs from
            // every other client Atrium talks to: there is no delete-with-data.
            Text(
              'rTorrent cannot delete the downloaded files. They stay in\n'
              '${t.directory}\n'
              'until you remove them on the server.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (go != true) return;
    await _run((RtorrentApi api) => api.erase(t.hash));
  }

  Future<void> _pickPriority(RtorrentTorrent t) async {
    final int? priority = await showDialog<int>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('Priority'),
        children: <Widget>[
          for (final (int value, String label) in const <(int, String)>[
            (0, 'Off'),
            (1, 'Low'),
            (2, 'Normal'),
            (3, 'High'),
          ])
            ListTile(
              selected: value == t.priority,
              title: Text(label),
              trailing:
                  value == t.priority ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop(value),
            ),
        ],
      ),
    );
    if (priority == null || priority == t.priority) return;
    await _run((RtorrentApi api) => api.setPriority(t.hash, priority));
  }

  void _openDetail(RtorrentTorrent t) {
    // pushScreen, not Navigator.push: a page pushed onto the branch navigator
    // is absent from GoRouter's route table and is dropped on the next shell
    // rebuild, which polling triggers constantly.
    pushScreen<void>(
      context,
      RtorrentDetailScreen(
        instance: widget.instance,
        hash: t.hash,
        initialName: t.name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<RtorrentTorrent>> torrents =
        ref.watch(rtorrentTorrentsProvider(widget.instance));
    // The speed tiles scroll away with the list and are rebuilt when they
    // come back; holding the history here keeps the graph's samples meanwhile.
    ref.listen(rtorrentSpeedHistoryProvider(widget.instance), (_, __) {});
    ref.listen<AsyncValue<List<RtorrentTorrent>>>(
      rtorrentRawTorrentsProvider(widget.instance),
      (_, AsyncValue<List<RtorrentTorrent>> next) {
        if (next is AsyncData<List<RtorrentTorrent>>) _dropGoneLabel(next.value);
      },
    );
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawerEdgeDragWidth: widget.drawer != null ? 32 : null,
        drawer: widget.drawer,
        floatingActionButton: FloatingActionButton(
          tooltip: 'Add torrent',
          onPressed: () => showRtorrentAddSheet(context, widget.instance),
          child: const Icon(Icons.add),
        ),
        body: EasyRefresh(
          // The indicator is drawn at the locator under the app bar, where the
          // pull opens its gap. Left in its default spot it painted over the
          // toolbar while the gap opened lower down.
          header: const ClassicHeader(position: IndicatorPosition.locator),
          onRefresh: () async => _refresh(),
          child: CustomScrollView(
            slivers: <Widget>[
              _appBar(),
              const HeaderLocator.sliver(),
              // Polls reload the list every few seconds. Keeping the data on
              // screen while they do stops the body (and the speed graph's
              // history, which lives only while the tiles are mounted) from
              // being torn down on every poll.
              ...torrents.when(
                skipLoadingOnReload: true,
                data: _content,
                loading: () => <Widget>[
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: AsyncValueView<List<RtorrentTorrent>>(
                      value: torrents,
                      onRetry: _refresh,
                      data: (_) => const SizedBox.shrink(),
                    ),
                  ),
                ],
                error: (Object e, StackTrace s) => <Widget>[
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: AsyncValueView<List<RtorrentTorrent>>(
                      value: torrents,
                      onRetry: _refresh,
                      data: (_) => const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(List<RtorrentTorrent> list) {
    final int total =
        ref.watch(rtorrentRawTorrentsProvider(widget.instance)).value?.length ??
            list.length;
    return <Widget>[
      SliverPadding(
        // The same gap above and below the filter row keeps the header
        // evenly spaced.
        padding: const EdgeInsets.fromLTRB(
          Insets.md,
          Insets.sm,
          Insets.md,
          Insets.md,
        ),
        sliver: SliverList.list(
          children: <Widget>[
            RtorrentSpeedTiles(instance: widget.instance, run: _run),
            const SizedBox(height: Insets.md),
            RtorrentFilterRow(instance: widget.instance),
          ],
        ),
      ),
      if (list.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: total == 0
              ? const EmptyView(
                  icon: Icons.download_done_outlined,
                  title: 'No torrents',
                  message: 'Nothing here yet. Use Add to start one.',
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const EmptyView(
                      icon: Icons.filter_alt_off_outlined,
                      title: 'Nothing matches',
                      message: 'No torrent fits the current filters.',
                    ),
                    TextButton(
                      onPressed: () {
                        ref
                            .read(
                              rtorrentFilterProvider(widget.instance).notifier,
                            )
                            .state = const RtorrentFilter();
                        if (_searching) _closeSearch();
                      },
                      child: const Text('Clear filters'),
                    ),
                  ],
                ),
        )
      else
        SliverPadding(
          // Room at the bottom so the last row can scroll clear of the Add
          // button.
          padding: const EdgeInsets.fromLTRB(Insets.md, 0, Insets.md, 96),
          sliver: SliverList.builder(
            itemCount: list.length,
            itemBuilder: (BuildContext context, int i) {
              final RtorrentTorrent t = list[i];
              return RtorrentTorrentRow(
                key: ValueKey<String>(t.hash),
                torrent: t,
                position: rtorrentRowPosition(i, list.length),
                onTap: () => _openDetail(t),
                actions: RtorrentRowActions(
                  onStartStop: () => _run(
                    (RtorrentApi api) =>
                        t.state == 0 ? api.start(t.hash) : api.stop(t.hash),
                  ),
                  onClose: () => _run((RtorrentApi api) => api.close(t.hash)),
                  onRemove: () => _confirmRemove(t),
                  onRecheck: () =>
                      _run((RtorrentApi api) => api.recheck(t.hash)),
                  onReannounce: () =>
                      _run((RtorrentApi api) => api.reannounce(t.hash)),
                  onPriority: () => _pickPriority(t),
                ),
              );
            },
          ),
        ),
    ];
  }
}

/// Sort field and direction, as one app-bar menu: the fields as checked items,
/// then a direction toggle.
class _SortButton extends ConsumerWidget {
  const _SortButton({required this.instance});

  final Instance instance;

  static const String _direction = 'direction';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RtorrentSortField field =
        ref.watch(rtorrentSortFieldProvider(instance));
    final bool descending =
        ref.watch(rtorrentSortDescendingProvider(instance));
    return PopupMenuButton<Object>(
      tooltip: 'Sort',
      icon: const Icon(Icons.sort),
      useRootNavigator: true,
      itemBuilder: (BuildContext context) => <PopupMenuEntry<Object>>[
        for (final RtorrentSortField f in RtorrentSortField.values)
          CheckedPopupMenuItem<Object>(
            value: f,
            checked: f == field,
            child: Text(f.displayName),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<Object>(
          value: _direction,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              descending ? Icons.arrow_downward : Icons.arrow_upward,
            ),
            title: Text(descending ? 'Descending' : 'Ascending'),
          ),
        ),
      ],
      onSelected: (Object value) {
        if (value is RtorrentSortField) {
          ref.read(rtorrentSortFieldProvider(instance).notifier).state = value;
        } else if (value == _direction) {
          ref.read(rtorrentSortDescendingProvider(instance).notifier).state =
              !descending;
        }
      },
    );
  }
}


