import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bookorbit_api.dart';
import 'bookorbit_session.dart';

/// A refusal BookOrbit answered is final enough to show at once: a 4xx -
/// wrong credentials, a missing permission, a limiter that clears on its
/// own - must not spin behind retries while the reason never reaches the
/// screen. Only the network level (no answer at all) earns a short backoff;
/// everything else, including a 5xx outage and any plain error, goes
/// straight to the error row, where the user can retry deliberately.
Duration? bookorbitTransientRetry(int retryCount, Object error) {
  if (error is DioException && error.response?.statusCode == null) {
    // No answer: the request never reached a speaking server.
    return retryCount < 5
        ? Duration(milliseconds: 200 * (1 << retryCount))
        : null;
  }
  return null;
}

/// An [BookOrbitApi] for an instance.
///
/// Not autoDispose, so the JWT session outlives the screens that use it: a
/// re-login costs one rate-limited login call, and screens come and go far
/// more often than tokens expire.
final bookorbitApiProvider = FutureProvider.family<BookOrbitApi, Instance>((
  Ref ref,
  Instance instance,
) async {
  final Dio dio =
      await createBookOrbitDio(ref.watch(dioFactoryProvider), instance);
  ref.onDispose(() => dio.close(force: true));
  return BookOrbitApi(dio);
});

/// The signed-in account, for the header and the connection test.
final bookorbitMeProvider = FutureProvider.family<BookOrbitUser, Instance>((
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
final bookorbitBooksProvider =
    FutureProvider.autoDispose.family<BookOrbitBookPage, BookOrbitBooksArgs>((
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

/// The viewer's bookshelves (collections) for one instance.
///
/// [bookorbitTransientRetry] rather than the container default: a server
/// too old to know `/collections` answers 404, and retrying a 404 ten
/// times with backoff only delays the strip staying hidden.
final bookorbitCollectionsProvider =
    FutureProvider.autoDispose.family<List<BookOrbitCollection>, Instance>(
  (Ref ref, Instance instance) async {
    final BookOrbitApi api =
        await ref.watch(bookorbitApiProvider(instance).future);
    return api.collections();
  },
  retry: bookorbitTransientRetry,
);

/// Arguments for [bookorbitCollectionBooksProvider]: one shelf plus a page.
typedef BookOrbitCollectionBooksArgs = ({
  Instance instance,
  int collectionId,
  int page,
});

/// One page of a bookshelf's books. autoDispose, like the library grid: the
/// collection screen accumulates pages in its own state instead.
final bookorbitCollectionBooksProvider = FutureProvider.autoDispose
    .family<BookOrbitBookPage, BookOrbitCollectionBooksArgs>(
  (Ref ref, BookOrbitCollectionBooksArgs args) async {
    final BookOrbitApi api =
        await ref.watch(bookorbitApiProvider(args.instance).future);
    return api.collectionBooks(args.collectionId, page: args.page);
  },
  retry: bookorbitTransientRetry,
);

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

/// Recent request activity for the dashboard widget: the newest requests
/// across every status, ordered server-side so the fetched page holds the
/// newest rows rather than the oldest. The board's pull-to-refresh drives
/// updates; the widget does not poll in the background.
final bookorbitRecentActivityProvider =
    FutureProvider.autoDispose.family<BookOrbitRequestPage, Instance>(
  (Ref ref, Instance instance) async {
    final BookOrbitApi api =
        await ref.watch(bookorbitApiProvider(instance).future);
    return api.requests(sortBy: 'createdAt', sortDir: 'desc');
  },
  retry: bookorbitTransientRetry,
);

/// Recently added books for the dashboard widget: the library's newest
/// additions by add-time. Sourced from the book query rather than the
/// request pipeline, so a book that entered the library outside the request
/// flow - uploaded or added directly - still shows here. The server sorts
/// by addedAt; the widget re-sorts the rows merged across instances by the
/// same stamp.
final bookorbitRecentlyAddedProvider =
    FutureProvider.autoDispose.family<BookOrbitBookPage, Instance>(
  (Ref ref, Instance instance) async {
    final BookOrbitApi api =
        await ref.watch(bookorbitApiProvider(instance).future);
    return api.queryBooks(sortField: 'addedAt', sortDir: 'desc');
  },
  retry: bookorbitTransientRetry,
);
