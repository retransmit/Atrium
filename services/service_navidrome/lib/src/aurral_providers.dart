import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'aurral_api.dart';
import 'models/aurral_models.dart';

/// The Aurral API key carried on this instance's auth, or empty when the
/// instance is plain Navidrome or its owner has not pasted a key.
///
/// The key rides on [InstanceAuthUserPass] (the Subsonic u/p pair Aurral also
/// accepts) because secure storage already persists the whole auth object; an
/// empty string means "no Aurral surface here".
String aurralApiKey(Instance instance) {
  final InstanceAuth auth = instance.auth;
  // Trimmed so a whitespace-only key — an imported profile can carry one —
  // counts as absent here too. The connection tester already trims, and
  // both must agree on what "configured" means.
  if (auth is InstanceAuthUserPass) return auth.apiKey.trim();
  return '';
}

/// Whether this instance has an Aurral request surface to show. The Navidrome
/// home gates its Requests tab on this, so a plain Navidrome instance never
/// sees a tab that would only error.
final aurralRequestsConfiguredProvider =
    Provider.family<bool, Instance>((Ref ref, Instance instance) {
  return aurralApiKey(instance).isNotEmpty;
});

/// The Aurral private-API client for one instance. It rides the instance's
/// shared dio (base URL, proxy, TLS) like [navidromeClientProvider] does, but
/// authenticates with the `X-Api-Key` header per request instead of the
/// Subsonic u/p pair.
final aurralClientProvider = FutureProvider.family<AurralClient, Instance>(
    (Ref ref, Instance instance) async {
  final Dio dio = await ref.watch(instanceDioProvider(instance).future);
  return AurralClient(
    instance: instance,
    dio: dio,
    apiKey: aurralApiKey(instance),
  );
});

/// One page of the instance's Aurral request queue. [args] carries the
/// instance and the active filter chip id — empty string is the unfiltered
/// queue, otherwise the server narrows to that filter (searching,
/// downloading, queued).
final aurralQueueProvider =
    FutureProvider.family<AurralQueuePage, (Instance, String)>(
        (Ref ref, (Instance, String) args) async {
  final (Instance instance, String filter) = args;
  final AurralClient client =
      await ref.watch(aurralClientProvider(instance).future);
  return client.requestsQueue(filter: filter.isEmpty ? null : filter);
});

/// The instance's finished jobs: the server's history view, which the
/// request stripe never reads. The dashboard's recently-downloaded row
/// takes its completed, dated entries from here.
final aurralDownloadHistoryProvider =
    FutureProvider.family<AurralQueuePage, Instance>((
  Ref ref,
  Instance instance,
) async {
  final AurralClient client =
      await ref.watch(aurralClientProvider(instance).future);
  return client.requestsQueue(view: 'history');
});

/// The artists the user follows (monitors) on this instance.
final aurralFollowedArtistsProvider =
    FutureProvider.family<List<AurralArtist>, Instance>(
        (Ref ref, Instance instance) async {
  final AurralClient client =
      await ref.watch(aurralClientProvider(instance).future);
  return client.followedArtists();
});

/// The instance's upcoming album releases, from Aurral's release feed —
/// the same list the web UI's releases page shows for its Upcoming tab.
/// A plain Navidrome instance (no key) answers empty rather than erroring:
/// it has no release calendar, so the calendar simply shows nothing from
/// it. The feed is shown as the server answers it; whether to narrow it
/// to followed artists is a server-side control, not one this app adds.
///
/// The web page asks 24 at a time and infinite-scrolls for more; the
/// calendar takes the route's largest single page (100, months of
/// upcoming releases) in one request, so browsing a month forward does
/// not fall off the horizon.
final aurralUpcomingReleasesProvider =
    FutureProvider.family<List<AurralRelease>, Instance>(
        (Ref ref, Instance instance) async {
  if (aurralApiKey(instance).isEmpty) return const <AurralRelease>[];
  final AurralClient client =
      await ref.watch(aurralClientProvider(instance).future);
  return client.releases(limit: 100);
});

/// Aurral's unified search for one instance plus query string. The UI only
/// watches this once the query is non-empty and submitted, so an idle search
/// box never fires a request. Tracks in the result that are not yet in the
/// library are the ones the request option can act on.
final aurralSearchProvider =
    FutureProvider.family<AurralSearchResponse, (Instance, String)>(
        (Ref ref, (Instance, String) args) async {
  final (Instance instance, String query) = args;
  final AurralClient client =
      await ref.watch(aurralClientProvider(instance).future);
  return client.search(query);
});

/// An artist's Aurral monitoring state, by MusicBrainz id. The artist and
/// album screens watch this to show — and change — whether Aurral follows
/// the artist for new releases.
final aurralArtistMonitoringProvider =
    FutureProvider.family<AurralArtistMonitoring, (Instance, String)>(
        (Ref ref, (Instance, String) args) async {
  final (Instance instance, String mbid) = args;
  final AurralClient client =
      await ref.watch(aurralClientProvider(instance).future);
  return client.artistMonitoring(mbid);
});
