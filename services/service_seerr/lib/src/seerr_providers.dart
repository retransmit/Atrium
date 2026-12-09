import 'dart:async';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/seerr_counts.dart';
import 'models/seerr_discover.dart';
import 'models/seerr_issue.dart';
import 'models/seerr_request.dart';
import 'models/seerr_service.dart';
import 'seerr_api.dart';
import 'seerr_permissions.dart';
import 'seerr_session.dart';

/// An [SeerrApi] for an instance.
///
/// An API key instance rides a plain factory Dio; a signed-in one gets the
/// session-keeping Dio from [createSeerrDio]. Not autoDispose, so the session
/// outlives the screens that use it.
final seerrApiProvider = FutureProvider.family<SeerrApi, Instance>((
  Ref ref,
  Instance instance,
) async {
  final Dio dio = await createSeerrDio(ref.watch(dioFactoryProvider), instance);
  ref.onDispose(() => dio.close(force: true));
  // Reads whether the server caches artwork, so posters come from the right
  // place when Image Caching is off. A read that only succeeds later
  // rebuilds whatever already drew proxy URLs.
  final SeerrApi api = await SeerrApi.connect(dio);
  api.onCacheImagesChanged = ref.notifyListeners;
  return api;
});

/// Who the instance acts as, and so what it may do.
///
/// Screens hide what this user cannot do. While it loads, or if it fails,
/// they read it as null and hide nothing, leaving Seerr to refuse.
final seerrMeProvider = FutureProvider.family<SeerrUser, Instance>((
  Ref ref,
  Instance instance,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
  return api.me();
});

/// Whether the instance's user sees everyone's requests. True when that is
/// unknown, which keeps the owner's fast path.
Future<bool> _seesAllRequests(Ref ref, Instance instance) async {
  try {
    final SeerrUser me = await ref.watch(seerrMeProvider(instance).future);
    return me.canViewAllRequests;
  } on Object {
    return true;
  }
}

final seerrRequestCountsProvider =
    FutureProvider.family<SeerrCounts, Instance>((
  Ref ref,
  Instance instance,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
  return api.getRequestCounts();
});

/// All requests, refreshed every 10s while watched. Refresh goes through
/// [PollingRef.polled], so the next cycle is armed only after the current
/// multi-page fetch settles - a blind timer here used to restart slow fetches
/// from page 0 forever on large instances.
final seerrRequestsProvider =
    FutureProvider.autoDispose.family<List<SeerrRequest>, Instance>((
  Ref ref,
  Instance instance,
) {
  return ref.polled(const Duration(seconds: 10), () async {
    final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
    return api.getAllRequests(ownOnly: !await _seesAllRequests(ref, instance));
  });
});

final seerrTrendingProvider =
    FutureProvider.family<List<SeerrDiscoverResult>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
  return api.getTrending();
});

final seerrUpcomingMoviesProvider =
    FutureProvider.family<List<SeerrDiscoverResult>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
  return api.getUpcomingMovies();
});

final seerrUpcomingTvProvider =
    FutureProvider.family<List<SeerrDiscoverResult>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
  return api.getUpcomingTvShows();
});

final seerrDiscoverMoviesProvider =
    FutureProvider.family<List<SeerrDiscoverResult>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
  return api.discoverMovies();
});

final seerrDiscoverTvProvider =
    FutureProvider.family<List<SeerrDiscoverResult>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
  return api.discoverTvShows();
});

final seerrMovieGenresProvider =
    FutureProvider.family<List<SeerrGenre>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
  return api.getMovieGenres();
});

final seerrTvGenresProvider =
    FutureProvider.family<List<SeerrGenre>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
  return api.getTvGenres();
});

typedef SeerrSearchArgs = ({Instance instance, String query});

final seerrSearchProvider = FutureProvider.autoDispose
    .family<List<SeerrDiscoverResult>, SeerrSearchArgs>((
  Ref ref,
  SeerrSearchArgs args,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(args.instance).future);
  return api.search(args.query);
});

typedef SeerrGenreArgs = ({Instance instance, int genreId, bool isMovie});

final seerrItemsByGenreProvider =
    FutureProvider.family<List<SeerrDiscoverResult>, SeerrGenreArgs>((
  Ref ref,
  SeerrGenreArgs args,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(args.instance).future);
  if (args.isMovie) {
    return api.getMoviesByGenre(args.genreId);
  } else {
    return api.getTvShowsByGenre(args.genreId);
  }
});

typedef SeerrMediaDetailsArgs = ({
  Instance instance,
  String mediaType,
  int tmdbId
});

/// Details for one title. autoDispose with a short keep-alive: every request
/// row watches its own entry, so a permanent family would accumulate one
/// cached response per title ever scrolled past, for the app's lifetime.
final seerrMediaDetailsProvider = FutureProvider.autoDispose
    .family<SeerrDiscoverResult, SeerrMediaDetailsArgs>((
  Ref ref,
  SeerrMediaDetailsArgs args,
) async {
  final link = ref.keepAlive();
  final Timer timer = Timer(const Duration(minutes: 5), link.close);
  ref.onDispose(timer.cancel);
  final SeerrApi api = await ref.watch(seerrApiProvider(args.instance).future);
  return api.getMediaDetails(args.mediaType, args.tmdbId);
});

typedef SeerrServersArgs = ({Instance instance, String mediaType});

/// Radarr (movie) / Sonarr (tv) servers configured in Seerr, for the request
/// options sheet.
final seerrServersProvider =
    FutureProvider.autoDispose.family<List<SeerrServer>, SeerrServersArgs>((
  Ref ref,
  SeerrServersArgs args,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(args.instance).future);
  return api.getServers(args.mediaType);
});

typedef SeerrServerDetailsArgs = ({
  Instance instance,
  String mediaType,
  int serverId
});

/// Quality profiles + root folders for a chosen server.
final seerrServerDetailsProvider = FutureProvider.autoDispose
    .family<SeerrServerDetails, SeerrServerDetailsArgs>((
  Ref ref,
  SeerrServerDetailsArgs args,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(args.instance).future);
  return api.getServerDetails(args.mediaType, args.serverId);
});

typedef SeerrIssuesArgs = ({Instance instance, String filter});

/// Reported issues ('all' / 'open' / 'resolved'), polled every 10s while
/// watched.
final seerrIssuesProvider =
    FutureProvider.autoDispose.family<List<SeerrIssue>, SeerrIssuesArgs>((
  Ref ref,
  SeerrIssuesArgs args,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(args.instance).future);

  final link = ref.keepAlive();
  final timer = Timer(const Duration(seconds: 10), () {
    link.close();
    ref.invalidateSelf();
  });
  ref.onDispose(timer.cancel);

  return api.getIssues(filter: args.filter);
});

typedef SeerrIssueDetailArgs = ({Instance instance, int id});

/// One issue with its comment thread.
final seerrIssueDetailProvider =
    FutureProvider.autoDispose.family<SeerrIssue, SeerrIssueDetailArgs>((
  Ref ref,
  SeerrIssueDetailArgs args,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(args.instance).future);
  return api.getIssue(args.id);
});

final seerrRecommendationsProvider = FutureProvider.autoDispose
    .family<List<SeerrDiscoverResult>, SeerrMediaDetailsArgs>((
  Ref ref,
  SeerrMediaDetailsArgs args,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(args.instance).future);
  return api.getRecommendations(args.mediaType, args.tmdbId);
});

final seerrSimilarProvider = FutureProvider.autoDispose
    .family<List<SeerrDiscoverResult>, SeerrMediaDetailsArgs>((
  Ref ref,
  SeerrMediaDetailsArgs args,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(args.instance).future);
  return api.getSimilar(args.mediaType, args.tmdbId);
});

final seerrWatchlistProvider =
    FutureProvider.autoDispose.family<List<SeerrDiscoverResult>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final SeerrApi api = await ref.watch(seerrApiProvider(instance).future);
  return api.getWatchlist();
});
