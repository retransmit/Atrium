import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bookorbit_api.dart';
import '../bookorbit_providers.dart';
import '../widgets/bookorbit_book_actions.dart';
import '../widgets/bookorbit_book_grid.dart';

/// The books of one BookOrbit bookshelf (collection), in the shelf's own
/// order, paginated. Opened from the library tab's shelf strip.
class BookOrbitCollectionScreen extends ConsumerStatefulWidget {
  const BookOrbitCollectionScreen({
    required this.instance,
    required this.collection,
    super.key,
  });

  final Instance instance;
  final BookOrbitCollection collection;

  @override
  ConsumerState<BookOrbitCollectionScreen> createState() =>
      _BookOrbitCollectionScreenState();
}

class _BookOrbitCollectionScreenState
    extends ConsumerState<BookOrbitCollectionScreen> {
  final List<BookOrbitBookSummary> _books = <BookOrbitBookSummary>[];
  // Resets the footer's stored indicator result on refresh, the same way
  // the library tab does: easy_refresh keeps a previous query's noMore
  // until told to forget it.
  final EasyRefreshController _refreshController = EasyRefreshController();
  int _page = 0;
  int _total = 0;
  bool _loading = false;
  // The last query failed: distinct from "loaded, and there is nothing".
  bool _queryFailed = false;
  // A refresh failed while books were already on screen: the grid keeps
  // showing them and the banner reports the failure.
  bool _refreshFailed = false;
  // Bumped by every load: a completion whose generation no longer matches
  // belongs to a superseded query and must not touch the grid.
  int _generation = 0;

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
    if (!reset && _loading) return true;
    final int generation = ++_generation;
    setState(() => _loading = true);
    try {
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      final int page = reset ? 0 : _page + 1;
      final BookOrbitBookPage result = await api.collectionBooks(
        widget.collection.id,
        page: page,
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
          _refreshFailed = false;
        }
      });
      return true;
    } on Object {
      if (mounted && generation == _generation) {
        setState(() {
          _queryFailed = true;
          if (reset) {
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

  Future<void> _refresh() => _load(reset: true);

  Future<IndicatorResult> _loadMore() async {
    final int generation = _generation;
    final bool ok = await _load(reset: false);
    if (!mounted || _generation != generation + 1) {
      return IndicatorResult.success;
    }
    if (!ok) {
      return IndicatorResult.fail;
    }
    return _books.length < _total
        ? IndicatorResult.success
        : IndicatorResult.noMore;
  }

  @override
  Widget build(BuildContext context) {
    final BookOrbitApi? api =
        ref.watch(bookorbitApiProvider(widget.instance)).value;
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.collection.name)),
      body: EasyRefresh(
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
                  message: 'Pull down to load this bookshelf, or check the '
                      'instance connection.',
                  onRetry: _refresh,
                )
              : null,
          failureBanner: _refreshFailed
              ? BookOrbitRefreshFailureBanner(onRetry: _refresh)
              : null,
          theme: theme,
          emptyTitle: 'This bookshelf is empty',
          emptyMessage: 'Books added to "${widget.collection.name}" on the '
              'BookOrbit web app will appear here.',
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
          onLongPress: (BookOrbitBookSummary book) => showBookOrbitHandoffs(
            context,
            ref: ref,
            instance: widget.instance,
            bookId: book.id,
            title: book.title,
          ),
        ),
      ),
    );
  }
}
