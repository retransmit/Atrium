import 'package:core_models/core_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/technitium_query_log.dart';
import 'technitium_api.dart';
import 'technitium_providers.dart';

/// Reads one page of the query log under a filter and a search. A seam so
/// tests can stand in for the server.
typedef TechnitiumQueryLogLoader = Future<TechnitiumQueryLogPage> Function({
  required int page,
  required String filter,
  required String search,
});

final technitiumQueryLogLoaderProvider =
    Provider.autoDispose.family<TechnitiumQueryLogLoader, Instance>(
  (Ref ref, Instance instance) => ({
    required int page,
    required String filter,
    required String search,
  }) async {
    final TechnitiumApi api =
        await ref.read(technitiumApiProvider(instance).future);
    return api.getQueryLogs(
      pageNumber: page,
      filter: filter,
      domain: search.isNotEmpty ? search : null,
    );
  },
);

/// What the Query log tab has to show: the entries read so far, newest
/// first, and whether older ones can still be read.
class TechnitiumQueryLogState {
  const TechnitiumQueryLogState({
    this.entries = const <TechnitiumQueryEntry>[],
    this.totalEntries = 0,
    this.nextPage = 1,
    this.loading = false,
    this.loadingMore = false,
    this.reachedEnd = false,
    this.error,
  });

  final List<TechnitiumQueryEntry> entries;

  /// How many queries the server holds under the filter and search.
  final int totalEntries;

  /// The page the next read asks for.
  final int nextPage;

  /// Whether the list is being read from the top.
  final bool loading;

  /// Whether older entries are being read.
  final bool loadingMore;

  /// Whether the last page has been read.
  final bool reachedEnd;

  /// Why the last read failed, or null. With [entries] empty the log could
  /// not be read at all; otherwise only the older entries could not.
  final Object? error;

  /// Whether older entries should be read as the end of the list comes into
  /// view. Not after a failure: that waits for Retry.
  bool get wantsMore =>
      !loading && !loadingMore && !reachedEnd && error == null;
}

/// The query log of an instance, read a page at a time as the list is
/// scrolled. A new filter or search starts again from the top.
final technitiumQueryLogProvider = NotifierProvider.autoDispose
    .family<TechnitiumQueryLog, TechnitiumQueryLogState, Instance>(
  TechnitiumQueryLog.new,
);

class TechnitiumQueryLog extends Notifier<TechnitiumQueryLogState> {
  TechnitiumQueryLog(this.instance);

  final Instance instance;

  /// Counts reads; the answer to any but the latest is dropped, since the
  /// filter or search changed under it.
  int _read = 0;

  @override
  TechnitiumQueryLogState build() {
    // Watched, so a new filter or search rebuilds this and starts over.
    ref.watch(technitiumQueryLogFilterProvider(instance));
    ref.watch(technitiumQueryLogSearchProvider(instance));
    ref.onDispose(() => _read++);
    Future<void>.microtask(() => _readPage(top: true));
    return const TechnitiumQueryLogState(loading: true);
  }

  /// Reads the newest entries again; what is shown stays until they arrive.
  Future<void> reload() {
    if (!ref.mounted) return Future<void>.value();
    state = TechnitiumQueryLogState(
      entries: state.entries,
      totalEntries: state.totalEntries,
      nextPage: state.nextPage,
      loading: true,
      reachedEnd: state.reachedEnd,
    );
    return _readPage(top: true);
  }

  /// Reads the next page of older entries. Also the Retry after a failure.
  Future<void> loadMore() {
    if (!ref.mounted ||
        state.loading ||
        state.loadingMore ||
        state.reachedEnd) {
      return Future<void>.value();
    }
    state = TechnitiumQueryLogState(
      entries: state.entries,
      totalEntries: state.totalEntries,
      nextPage: state.nextPage,
      loadingMore: true,
    );
    return _readPage(top: false);
  }

  Future<void> _readPage({required bool top}) async {
    if (!ref.mounted) return;
    final int read = ++_read;
    final int page = top ? 1 : state.nextPage;
    final TechnitiumQueryLogLoader load =
        ref.read(technitiumQueryLogLoaderProvider(instance));
    try {
      final TechnitiumQueryLogPage answer = await load(
        page: page,
        filter: ref.read(technitiumQueryLogFilterProvider(instance)),
        search: ref.read(technitiumQueryLogSearchProvider(instance)),
      );
      if (!ref.mounted || read != _read) return;
      final List<TechnitiumQueryEntry> before =
          top ? const <TechnitiumQueryEntry>[] : state.entries;
      // New queries push older ones down, so a later page can begin with
      // entries already shown. Those are skipped by their row number.
      final Set<int> seen = <int>{
        for (final TechnitiumQueryEntry e in before)
          if (e.rowNumber > 0) e.rowNumber,
      };
      final List<TechnitiumQueryEntry> added = <TechnitiumQueryEntry>[
        for (final TechnitiumQueryEntry e in answer.entries)
          if (e.rowNumber == 0 || !seen.contains(e.rowNumber)) e,
      ];
      state = TechnitiumQueryLogState(
        entries: <TechnitiumQueryEntry>[...before, ...added],
        totalEntries: answer.totalEntries,
        nextPage: page + 1,
        reachedEnd: answer.entries.isEmpty || page >= answer.totalPages,
      );
    } on Object catch (error) {
      if (!ref.mounted || read != _read) return;
      state = TechnitiumQueryLogState(
        entries: top ? const <TechnitiumQueryEntry>[] : state.entries,
        totalEntries: state.totalEntries,
        nextPage: top ? 1 : state.nextPage,
        error: error,
      );
    }
  }
}
