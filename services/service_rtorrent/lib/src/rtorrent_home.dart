import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'models/rtorrent_torrent.dart';
import 'rtorrent_actions.dart';
import 'rtorrent_activity_tab.dart';
import 'rtorrent_add_sheet.dart';
import 'rtorrent_api.dart';
import 'rtorrent_bulk_actions.dart';
import 'rtorrent_detail_screen.dart';
import 'rtorrent_filter_row.dart';
import 'rtorrent_providers.dart';
import 'rtorrent_selection_bar.dart';
import 'rtorrent_settings_tab.dart';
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

  /// The bottom bar's tab: 0 Torrents, 1 Activity, 2 Settings.
  int _tab = 0;

  /// Settings is kept once opened, so coming back does not fetch it again.
  bool _settingsOpened = false;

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
      final List<RtorrentTorrent>? list =
          ref.read(rtorrentRawTorrentsProvider(widget.instance)).value;
      _dropGoneLabel(list);
      if (list != null) {
        final Set<String> kept = pruneRtorrentSelection(_selected, list);
        if (!identical(kept, _selected)) _setSelection(kept);
      }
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
    if (_tab != 0) {
      setState(() => _tab = 0);
      return;
    }
    if (_selected.isNotEmpty) {
      _clearSelection();
      return;
    }
    if (_searching) {
      _closeSearch();
      return;
    }
    context.goNamed(AtriumRoutes.dashboardName);
  }

  Set<String> get _selected =>
      ref.read(rtorrentSelectionProvider(widget.instance));

  void _setSelection(Set<String> hashes) =>
      ref.read(rtorrentSelectionProvider(widget.instance).notifier).state =
          hashes;

  void _clearSelection() => _setSelection(const <String>{});

  void _toggle(RtorrentTorrent t) =>
      _setSelection(toggleRtorrentSelection(_selected, t.hash));

  /// Adds every torrent the current filters show to the selection.
  void _selectAll() {
    final List<RtorrentTorrent> visible =
        ref.read(rtorrentTorrentsProvider(widget.instance)).value ??
            const <RtorrentTorrent>[];
    _setSelection(<String>{
      ..._selected,
      for (final RtorrentTorrent t in visible) t.hash,
    });
  }

  Widget _selectionBar(int count) => SliverAppBar(
        pinned: true,
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: 'Clear selection',
          icon: const Icon(Icons.close),
          onPressed: _clearSelection,
        ),
        title: Text('$count selected'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Select all',
            icon: const Icon(Icons.select_all),
            onPressed: _selectAll,
          ),
        ],
      );

  Widget _appBar() {
    final int selected =
        ref.watch(rtorrentSelectionProvider(widget.instance)).length;
    if (selected > 0) return _selectionBar(selected);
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
      // A batch says how many of its calls failed; anything else is one
      // failure.
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e is RtorrentBatchException ? '$e' : 'Action failed: $e',
          ),
        ),
      );
    } finally {
      if (mounted) _refresh();
    }
  }

  /// A bulk action is on its way; more taps on the bar are ignored until it
  /// is back, so a slow server does not get the same batch twice.
  bool _bulkRunning = false;

  /// Runs [action] on every selected torrent, then ends the selection.
  Future<void> _bulk(
    Future<void> Function(RtorrentApi api, List<String> hashes) action,
  ) async {
    if (_bulkRunning) return;
    _bulkRunning = true;
    try {
      final List<String> hashes = _selected.toList();
      await _run((RtorrentApi api) => action(api, hashes));
      if (mounted) _clearSelection();
    } finally {
      _bulkRunning = false;
    }
  }

  /// The selected torrents, read from the whole list so ones a filter hides
  /// are included.
  List<RtorrentTorrent> _selectedTorrents() {
    final Set<String> picked = _selected;
    return <RtorrentTorrent>[
      for (final RtorrentTorrent t
          in ref.read(rtorrentRawTorrentsProvider(widget.instance)).value ??
              const <RtorrentTorrent>[])
        if (picked.contains(t.hash)) t,
    ];
  }

  Future<void> _bulkLabel() async {
    final List<RtorrentTorrent> all =
        ref.read(rtorrentRawTorrentsProvider(widget.instance)).value ??
            const <RtorrentTorrent>[];
    final String? label = await pickRtorrentLabelForMany(
      context,
      _selectedTorrents(),
      rtorrentLabels(all),
    );
    if (label == null || !mounted) return;
    await _bulk((RtorrentApi api, List<String> h) => api.setLabelAll(h, label));
  }

  Future<void> _bulkRemove() async {
    if (!await confirmRtorrentRemoveMany(context, _selectedTorrents())) return;
    if (!mounted) return;
    await _bulk((RtorrentApi api, List<String> h) => api.eraseAll(h));
  }

  Future<void> _confirmRemove(RtorrentTorrent t) async {
    if (!await confirmRtorrentRemove(context, t)) return;
    await _run((RtorrentApi api) => api.erase(t.hash));
  }

  Future<void> _pickPriority(RtorrentTorrent t) async {
    final int? priority = await pickRtorrentPriority(context, t.priority);
    if (priority == null) return;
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
        if (next is! AsyncData<List<RtorrentTorrent>>) return;
        _dropGoneLabel(next.value);
        final Set<String> kept = pruneRtorrentSelection(_selected, next.value);
        if (!identical(kept, _selected)) _setSelection(kept);
      },
    );
    final bool selecting =
        ref.watch(rtorrentSelectionProvider(widget.instance)).isNotEmpty;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawerEdgeDragWidth: widget.drawer != null ? 32 : null,
        drawer: widget.drawer,
        // Activity and Settings have a plain bar; Torrents draws its own large
        // one in the scroll view.
        appBar: _tab == 0
            ? null
            : AppBar(title: Text(_tab == 1 ? 'Activity' : 'Settings')),
        floatingActionButton: selecting || _tab != 0
            ? null
            : FloatingActionButton(
                tooltip: 'Add torrent',
                onPressed: () => showRtorrentAddSheet(context, widget.instance),
                child: const Icon(Icons.add),
              ),
        bottomNavigationBar: selecting
            ? RtorrentSelectionBar(
                onStart: () => _bulk((RtorrentApi api, List<String> h) => api.startAll(h)),
                onStop: () => _bulk((RtorrentApi api, List<String> h) => api.stopAll(h)),
                onRecheck: () =>
                    _bulk((RtorrentApi api, List<String> h) => api.recheckAll(h)),
                onLabel: _bulkLabel,
                onRemove: _bulkRemove,
              )
            : NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (int i) => setState(() {
                  _tab = i;
                  if (i == 2) _settingsOpened = true;
                }),
                destinations: const <NavigationDestination>[
                  NavigationDestination(
                    icon: Icon(Icons.swap_vert),
                    label: 'Torrents',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.history),
                    label: 'Activity',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings),
                    label: 'Settings',
                  ),
                ],
              ),
        // Torrents stays mounted so its scroll position survives a visit to
        // another tab; Settings stays once opened (it does not poll);
        // Activity is only built while shown, so it never polls offstage.
        body: IndexedStack(
          index: _tab,
          children: <Widget>[
            _torrentsBody(torrents),
            if (_tab == 1)
              RtorrentActivityTab(instance: widget.instance, onOpen: _openDetail)
            else
              const SizedBox.shrink(),
            if (_settingsOpened)
              RtorrentSettingsTab(instance: widget.instance)
            else
              const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }

  Widget _torrentsBody(AsyncValue<List<RtorrentTorrent>> torrents) =>
      EasyRefresh(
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
        );

  List<Widget> _content(List<RtorrentTorrent> list) {
    final Set<String> selection =
        ref.watch(rtorrentSelectionProvider(widget.instance));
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
                selecting: selection.isNotEmpty,
                selected: selection.contains(t.hash),
                onTap: () =>
                    selection.isNotEmpty ? _toggle(t) : _openDetail(t),
                onLongPress: () => _toggle(t),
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
                  onLabel: () =>
                      runRtorrentLabel(context, ref, widget.instance, t, _run),
                  onSetLocation: () => runRtorrentSetLocation(
                    context,
                    ref,
                    widget.instance,
                    t,
                    _run,
                  ),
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


