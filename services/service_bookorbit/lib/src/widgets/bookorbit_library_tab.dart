import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bookorbit_api.dart';
import '../bookorbit_providers.dart';
import '../screens/bookorbit_collection_screen.dart';
import '../widgets/bookorbit_book_actions.dart';
import 'bookorbit_book_grid.dart';
import 'bookorbit_requests_tab.dart';

/// The library tab: a library filter over a paginated book grid.
class BookOrbitLibraryTab extends ConsumerStatefulWidget {
  const BookOrbitLibraryTab({required this.instance, super.key});

  final Instance instance;

  @override
  ConsumerState<BookOrbitLibraryTab> createState() =>
      BookOrbitLibraryTabState();
}

/// Public (not `_`) so widget tests can drive the load-more entry point
/// via `tester.state<BookOrbitLibraryTabState>()`.
class BookOrbitLibraryTabState extends ConsumerState<BookOrbitLibraryTab> {
  final List<BookOrbitBookSummary> _books = <BookOrbitBookSummary>[];
  // Resets the footer's stored indicator result when the query changes:
  // easy_refresh keeps a previous query's noMore until told to forget it,
  // which would strand the new query's pagination until a manual refresh.
  final EasyRefreshController _refreshController = EasyRefreshController();
  String? _libraryName;
  int _page = 0;
  int _total = 0;
  bool _loading = false;
  // The last query failed: distinct from "loaded, and there is nothing" -
  // a successful empty result must reach the grid's empty state, not its
  // error view.
  bool _queryFailed = false;
  // A refresh (reset) failed while books were already on screen: the grid
  // keeps showing them and a banner reports the failure, instead of the
  // refresh failing silently. The next successful refresh clears it - a
  // successful load-more never reloaded page 0, so it must not retire the
  // warning.
  bool _refreshFailed = false;
  // Bumped by every load: a completion whose generation no longer matches
  // belongs to a superseded query and must not touch the grid.
  int _generation = 0;
  // The grid opens on the newest shelf: recently added, newest first.
  String _sortField = 'addedAt';
  String _sortDir = 'desc';

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _refreshController.dispose();
    super.dispose();
  }

  Future<bool> _load({required bool reset}) async {
    // A reset preempts whatever is in flight - the user changed the
    // selection and the old query must not fill the grid under it - while
    // a load-more never doubles up on one already running.
    if (!reset && _loading) return true;
    final int generation = ++_generation;
    setState(() => _loading = true);
    try {
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      final int page = reset ? 0 : _page + 1;
      final BookOrbitBookPage result = await api.queryBooks(
        libraryName: _libraryName,
        page: page,
        sortField: _sortField,
        sortDir: _sortDir,
      );
      if (!mounted || generation != _generation) return true;
      setState(() {
        if (reset) {
          _books
            ..clear()
            ..addAll(result.items);
        } else {
          _books.addAll(result.items);
        }
        _page = page;
        _total = result.total;
        _queryFailed = false;
        if (reset) {
          // Only a refresh (page 0) retires the banner: a successful
          // load-more never reloaded it, so the warning must stay.
          _refreshFailed = false;
        }
      });
      return true;
    } on Object {
      // Keep the books and the page cursor exactly as they are so the user
      // can retry; record the failure so the grid shows it instead of
      // passing a failed query off as an empty library.
      if (mounted && generation == _generation) {
        setState(() {
          _queryFailed = true;
          if (reset) {
            // A failed refresh is the one failure the grid can show beside
            // books it already holds; a failed page is reported by the
            // footer through _loadMore's result.
            _refreshFailed = true;
          }
        });
      }
      return false;
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _refresh() {
    // The strip watches the collections provider, and nothing else
    // refreshes it while the tab is mounted: a shelf created on the web
    // - or a strip hidden by a failed list call - would stay as it was
    // until the tab is remounted.
    ref.invalidate(bookorbitCollectionsProvider(widget.instance));
    return _load(reset: true);
  }

  /// The footer's load-more entry point; public so widget tests can drive
  /// it (the test-mode EasyRefresh wrapper has no footer to pull).
  Future<IndicatorResult> loadMore() => _loadMore();

  Future<IndicatorResult> _loadMore() async {
    final int generation = _generation;
    final bool ok = await _load(reset: false);
    if (!mounted || _generation != generation + 1) {
      // The query was replaced under this load (a filter change preempts
      // it) or it never started: an obsolete callback must not report
      // noMore for the current query - easy_refresh keeps whatever result
      // it is handed, and a stale noMore strands the footer until the next
      // pull-to-refresh.
      return IndicatorResult.success;
    }
    if (!ok) {
      // Report the failed page so the footer says so and stays retryable,
      // instead of a silent success that strands the list mid-shelf.
      return IndicatorResult.fail;
    }
    return _books.length < _total
        ? IndicatorResult.success
        : IndicatorResult.noMore;
  }

  /// Files a request from the library pane: the same sheet the requests
  /// pane opens, so both panes carry the add action.
  Future<void> _addBook() async {
    final List<BookOrbitRequest>? created =
        await showBookOrbitNewRequestSheet(context, instance: widget.instance);
    if (created == null || created.isEmpty || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(bookOrbitRequestedWhat(created))),
    );
    // The filed request belongs to the requests pane, whose view filter
    // is unknown here, so the whole queue family refreshes.
    ref.invalidate(bookorbitRequestsProvider);
    ref.invalidate(bookorbitRequestSummaryProvider(widget.instance));
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<BookOrbitLibrary>> libraries =
        ref.watch(bookorbitLibrariesProvider(widget.instance));
    final BookOrbitApi? api =
        ref.watch(bookorbitApiProvider(widget.instance)).value;
    final ThemeData theme = Theme.of(context);

    // The add action floats over every state of the pane, the way the
    // Sonarr and Radarr panes carry theirs.
    return Stack(
      children: <Widget>[
        Column(
          children: <Widget>[
            _LibraryFilter(
              libraries: libraries,
              selected: _libraryName,
              sortField: _sortField,
              sortDir: _sortDir,
              onLibrary: (String? name) {
                setState(() {
                  _libraryName = name;
                  _books.clear();
                  _page = 0;
                  _total = 0;
                });
                _refreshController.resetFooter();
                _load(reset: true);
              },
              onSort: (String field, String dir) {
                setState(() {
                  _sortField = field;
                  _sortDir = dir;
                  _books.clear();
                  _page = 0;
                  _total = 0;
                });
                _refreshController.resetFooter();
                _load(reset: true);
              },
            ),
            _BookshelfStrip(
              instance: widget.instance,
              onOpen: (BookOrbitCollection collection) {
                pushScreen<void>(
                  context,
                  BookOrbitCollectionScreen(
                    instance: widget.instance,
                    collection: collection,
                  ),
                );
              },
            ),
            Expanded(
              child: EasyRefresh(
                header: const ClassicHeader(),
                controller: _refreshController,
                footer: _books.length < _total ? const ClassicFooter() : null,
                onRefresh: _refresh,
                onLoad: _books.length < _total ? _loadMore : null,
                child: BookOrbitBookGrid(
                  books: _books,
                  loading: _loading && _books.isEmpty,
                  error: _queryFailed
                      ? ErrorView(
                          title: 'No books loaded',
                          message:
                              'Pull down to load the library, or check the '
                              'instance connection.',
                          onRetry: _refresh,
                        )
                      : null,
                  failureBanner: _refreshFailed
                      ? BookOrbitRefreshFailureBanner(onRetry: _refresh)
                      : null,
                  theme: theme,
                  // The list response carries no trustworthy has-cover flag
                  // (its items ship no such field), so every book gets its
                  // cover URL; a book with no cover file 404s into the
                  // placeholder, which is the honest answer for it.
                  coverUrlFor: api == null
                      ? null
                      : (BookOrbitBookSummary book) => api.coverUrl(
                            book.id,
                            coverVersion: book.coverVersion,
                          ),
                  onTap: (BookOrbitBookSummary book) => showBookOrbitHandoffs(
                    context,
                    ref: ref,
                    instance: widget.instance,
                    bookId: book.id,
                    title: book.title,
                  ),
                  onLongPress: (BookOrbitBookSummary book) =>
                      showBookOrbitHandoffs(
                    context,
                    ref: ref,
                    instance: widget.instance,
                    bookId: book.id,
                    title: book.title,
                  ),
                ),
              ),
            ),
          ],
        ),
        Positioned(
          right: Insets.md,
          bottom: Insets.md,
          child: FloatingActionButton.extended(
            heroTag: 'bookorbit_library_add_book_fab',
            shape: const StadiumBorder(),
            backgroundColor: theme.colorScheme.primaryContainer,
            foregroundColor: theme.colorScheme.onPrimaryContainer,
            onPressed: _addBook,
            icon: const Icon(Icons.add),
            label: const Text('Add book'),
          ),
        ),
      ],
    );
  }
}

class _LibraryFilter extends StatelessWidget {
  const _LibraryFilter({
    required this.libraries,
    required this.selected,
    required this.sortField,
    required this.sortDir,
    required this.onLibrary,
    required this.onSort,
  });

  final AsyncValue<List<BookOrbitLibrary>> libraries;
  final String? selected;
  final String sortField;
  final String sortDir;
  final ValueChanged<String?> onLibrary;
  final void Function(String field, String dir) onSort;

  @override
  Widget build(BuildContext context) {
    final List<BookOrbitLibrary> items =
        libraries.value ?? const <BookOrbitLibrary>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.lg,
        Insets.sm,
        Insets.lg,
        0,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  ChoiceChip(
                    label: const Text('All libraries'),
                    selected: selected == null,
                    onSelected: (_) => onLibrary(null),
                  ),
                  for (final BookOrbitLibrary library in items)
                    Padding(
                      padding: const EdgeInsets.only(left: Insets.sm),
                      child: ChoiceChip(
                        label: Text(library.name),
                        selected: selected == library.name,
                        onSelected: (_) => onLibrary(library.name),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: Insets.sm),
          PopupMenuButton<String>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            onSelected: (String value) {
              final List<String> parts = value.split(':');
              onSort(parts[0], parts[1]);
            },
            itemBuilder: (BuildContext context) =>
                const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'title:asc',
                child: Text('Title A-Z'),
              ),
              PopupMenuItem<String>(
                value: 'title:desc',
                child: Text('Title Z-A'),
              ),
              PopupMenuItem<String>(
                value: 'author:asc',
                child: Text('Author A-Z'),
              ),
              PopupMenuItem<String>(
                value: 'addedAt:desc',
                child: Text('Recently added'),
              ),
              PopupMenuItem<String>(
                value: 'series:asc',
                child: Text('Series A-Z'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A horizontal strip of the instance's bookshelves (collections), shown
/// above the library grid. Hidden entirely when the instance has none or
/// the list has not loaded or failed, so an empty, stale, or failing
/// strip never pushes the grid down.
class _BookshelfStrip extends ConsumerWidget {
  const _BookshelfStrip({required this.instance, required this.onOpen});

  final Instance instance;
  final ValueChanged<BookOrbitCollection> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<BookOrbitCollection>> shelves =
        ref.watch(bookorbitCollectionsProvider(instance));
    // A failed refresh leaves the previous list in the error state (the
    // provider's value survives as stale); the strip hides instead of
    // showing shelves the server may no longer hold.
    if (shelves.hasError) return const SizedBox.shrink();
    final List<BookOrbitCollection> collections =
        shelves.value ?? const <BookOrbitCollection>[];
    if (collections.isEmpty) return const SizedBox.shrink();
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Insets.page.left,
        Insets.sm,
        Insets.page.right,
        Insets.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: Insets.xs, bottom: Insets.xs),
            child: Text('Bookshelves', style: theme.textTheme.titleSmall),
          ),
          SizedBox(
            height: 88,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.zero,
              itemCount: collections.length,
              separatorBuilder: (_, __) => const SizedBox(width: Insets.sm),
              itemBuilder: (BuildContext context, int index) {
                final BookOrbitCollection collection = collections[index];
                return _ShelfTile(
                  collection: collection,
                  onTap: () => onOpen(collection),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// One bookshelf tile: an icon, the shelf name and its book count.
class _ShelfTile extends StatelessWidget {
  const _ShelfTile({required this.collection, required this.onTap});

  final BookOrbitCollection collection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return SizedBox(
      width: 160,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(Insets.sm),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.collections_bookmark, size: 18, color: cs.primary),
                  const SizedBox(width: Insets.xs),
                  Expanded(
                    child: Text(
                      collection.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                collection.bookCount == 1
                    ? '1 book'
                    : '${collection.bookCount} books',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
