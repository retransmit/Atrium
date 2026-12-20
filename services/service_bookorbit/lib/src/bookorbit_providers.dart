import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bookorbit_api.dart';
import 'bookorbit_session.dart';

/// An [BookOrbitApi] for an instance.
///
/// Not autoDispose, so the JWT session outlives the screens that use it: a
/// re-login costs one rate-limited login call, and screens come and go far
/// more often than tokens expire.
final bookorbitApiProvider =
    FutureProvider.family<BookOrbitApi, Instance>((
  Ref ref,
  Instance instance,
) async {
  final Dio dio =
      await createBookOrbitDio(ref.watch(dioFactoryProvider), instance);
  ref.onDispose(() => dio.close(force: true));
  return BookOrbitApi(dio);
});

/// The signed-in account, for the header and the connection test.
final bookorbitMeProvider =
    FutureProvider.family<BookOrbitUser, Instance>((
  Ref ref,
  Instance instance,
) async {
  final BookOrbitApi api =
      await ref.watch(bookorbitApiProvider(instance).future);
  return api.me();
});

/// Every library on the instance.
final bookorbitLibrariesProvider =
    FutureProvider.family<List<BookOrbitLibrary>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final BookOrbitApi api =
      await ref.watch(bookorbitApiProvider(instance).future);
  return api.libraries();
});

/// Arguments for [bookorbitBooksProvider]: one instance plus the query page.
typedef BookOrbitBooksArgs = ({
  Instance instance,
  String? libraryName,
  int page,
  String sortField,
  String sortDir,
  String query,
});

/// One page of books. autoDispose: every page watched is one query, and the
/// library screen accumulates pages in its own state instead.
final bookorbitBooksProvider = FutureProvider.autoDispose
    .family<BookOrbitBookPage, BookOrbitBooksArgs>((
  Ref ref,
  BookOrbitBooksArgs args,
) async {
  final BookOrbitApi api =
      await ref.watch(bookorbitApiProvider(args.instance).future);
  return api.queryBooks(
    libraryName: args.libraryName,
    page: args.page,
    sortField: args.sortField,
    sortDir: args.sortDir,
    query: args.query,
  );
});

/// One book's full record.
final bookorbitBookProvider =
    FutureProvider.autoDispose.family<BookOrbitBookDetail, (Instance, int)>((
  Ref ref,
  (Instance, int) args,
) async {
  final BookOrbitApi api = await ref.watch(bookorbitApiProvider(args.$1).future);
  return api.book(args.$2);
});

/// Per-file reading progress for one book.
final bookorbitBookProgressProvider =
    FutureProvider.autoDispose
        .family<List<BookOrbitFileProgress>, (Instance, int)>((
  Ref ref,
  (Instance, int) args,
) async {
  final BookOrbitApi api = await ref.watch(bookorbitApiProvider(args.$1).future);
  return api.bookProgress(args.$2);
});

/// Reading sessions for one book.
final bookorbitSessionsProvider =
    FutureProvider.autoDispose
        .family<BookOrbitSessions, (Instance, int)>((
  Ref ref,
  (Instance, int) args,
) async {
  final BookOrbitApi api = await ref.watch(bookorbitApiProvider(args.$1).future);
  return api.sessions(args.$2);
});

/// Arguments for [bookorbitSearchProvider].
typedef BookOrbitSearchArgs = ({Instance instance, String query});

/// Free-text search results for one query.
final bookorbitSearchProvider = FutureProvider.autoDispose
    .family<List<BookOrbitBookSummary>, BookOrbitSearchArgs>((
  Ref ref,
  BookOrbitSearchArgs args,
) async {
  final BookOrbitApi api =
      await ref.watch(bookorbitApiProvider(args.instance).future);
  return api.search(args.query);
});

/// The signed-in user's reading history, one page.
final bookorbitHistoryProvider = FutureProvider.autoDispose
    .family<BookOrbitHistory, (Instance, int)>((
  Ref ref,
  (Instance, int) args,
) async {
  final BookOrbitApi api = await ref.watch(bookorbitApiProvider(args.$1).future);
  return api.readingHistory(offset: args.$2);
});

/// Arguments for [bookorbitRequestsProvider]: one instance plus the view.
typedef BookOrbitRequestsArgs = ({Instance instance, String view});

/// Book requests for one view, refreshed every 10s while watched. Refresh
/// goes through [PollingRef.polled], so the next cycle is armed only after
/// the current fetch settles.
final bookorbitRequestsProvider = FutureProvider.autoDispose
    .family<BookOrbitRequestPage, BookOrbitRequestsArgs>((
  Ref ref,
  BookOrbitRequestsArgs args,
) {
  return ref.polled(const Duration(seconds: 10), () async {
    final BookOrbitApi api =
        await ref.watch(bookorbitApiProvider(args.instance).future);
    return api.requests(view: args.view);
  });
});

/// The request counters.
final bookorbitRequestSummaryProvider =
    FutureProvider.autoDispose.family<BookOrbitRequestSummary, Instance>((
  Ref ref,
  Instance instance,
) {
  return ref.polled(const Duration(seconds: 10), () async {
    final BookOrbitApi api =
        await ref.watch(bookorbitApiProvider(instance).future);
    return api.requestSummary();
  });
});