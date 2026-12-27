import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';

import 'models/aurral_models.dart';

AurralArtist _artistFrom(Map<dynamic, dynamic> raw) =>
    AurralArtist.fromJson(raw.cast<String, dynamic>());

/// Client for Aurral's private `/api` surface — the request queue and the
/// followed (monitored) artists.
///
/// Aurral serves this private API from the same host as its Subsonic
/// endpoint, so the client rides the instance's shared [Dio] (same base URL,
/// proxy and TLS handling as [NavidromeClient]) but authenticates differently:
/// an `X-Api-Key` header per request instead of the Subsonic u/p pair, and it
/// reads plain JSON with real HTTP status codes rather than the Subsonic
/// envelope. The package's [SubsonicErrorInterceptor] only rejects on a
/// `subsonic-response` envelope, so it leaves these responses alone.
///
/// The key is optional: a Navidrome instance (or an Aurral one whose owner has
/// not pasted a key) simply has no [apiKey], and the caller gates the requests
/// surface on it being present.
class AurralClient {
  AurralClient({
    required this.instance,
    required this.dio,
    required this.apiKey,
  });

  final Instance instance;
  final Dio dio;
  final String apiKey;

  static const String _apiKeyHeader = 'X-Api-Key';

  Options get _auth =>
      Options(headers: <String, String>{_apiKeyHeader: apiKey});

  /// One page of the request queue. [view] selects the server-side view
  /// (`queue` by default); [filter] narrows within it to one status chip —
  /// searching, downloading, queued, review or failed — which the server
  /// expects as its `status` parameter. Empty or null shows the whole view.
  Future<AurralQueuePage> requestsQueue({
    String view = 'queue',
    int limit = 50,
    String? filter,
  }) async {
    final Response<dynamic> response = await dio.get<dynamic>(
      'api/requests/page',
      queryParameters: <String, dynamic>{
        'view': view,
        'limit': limit,
        if (filter != null && filter.isNotEmpty) 'status': filter,
      },
      options: _auth,
    );
    final Object? data = response.data;
    if (data is Map) {
      return AurralQueuePage.fromJson(data.cast<String, dynamic>());
    }
    return const AurralQueuePage();
  }

  /// The artists the user follows (monitors), in library order.
  ///
  /// The endpoint lists the whole library; the followed ones are the subset
  /// with [AurralArtist.monitored] set. A high [limit] covers a large library
  /// in one round trip.
  Future<List<AurralArtist>> followedArtists({int limit = 1000}) async {
    final Response<dynamic> response = await dio.get<dynamic>(
      'api/library/artists',
      queryParameters: <String, dynamic>{'limit': limit},
      options: _auth,
    );
    final Object? data = response.data;
    final List<dynamic> list = switch (data) {
      final List<dynamic> l => l,
      final Map<dynamic, dynamic> m when m['items'] is List =>
        m['items'] as List<dynamic>,
      _ => const <dynamic>[],
    };
    return list
        .whereType<Map<dynamic, dynamic>>()
        .map(_artistFrom)
        .where((AurralArtist artist) => artist.monitored)
        .toList();
  }

  /// Minimal authenticated round trip for the connection-test screen: asks
  /// for a single library artist and ignores the body. A good key answers 200
  /// and this resolves; a missing or wrong one answers 401 and throws, which
  /// is the signal the test reads. The Subsonic query params the shared
  /// AuthInterceptor tacks onto the dio are ignored by Aurral, which reads
  /// only the X-Api-Key header.
  Future<void> verifyApiKey() async {
    await dio.get<dynamic>(
      'api/library/artists',
      queryParameters: <String, dynamic>{'limit': 1},
      options: _auth,
    );
  }

  /// Absolute web URL for a queue item's server-relative [href] (for example
  /// `/album/<mbid>`), for handing a row off to the Aurral web UI. Returns
  /// null when there is nothing to hand off to.
  ///
  /// The external URL wins when set: a browser handoff should use the address
  /// reachable from wherever the phone is, and the external URL is the one
  /// an off-LAN browser can reach.
  String? webUrl(String? href) {
    if (href == null || href.isEmpty) return null;
    final String base = instance.externalUrl.trim().isNotEmpty
        ? instance.externalUrl.trim()
        : instance.localUrl.trim();
    if (base.isEmpty) return null;
    final String cleanBase =
        base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final String path = href.startsWith('/') ? href : '/$href';
    return '$cleanBase$path';
  }

  /// Aurral's unified search across its library and metadata sources. Tracks
  /// that are not already in the library can be requested with [requestTrack].
  Future<AurralSearchResponse> search(String query, {int limit = 20}) async {
    final Response<dynamic> response = await dio.get<dynamic>(
      'api/search/unified',
      queryParameters: <String, dynamic>{'q': query, 'limit': limit},
      options: _auth,
    );
    final Object? data = response.data;
    if (data is Map) {
      return AurralSearchResponse.fromJson(data.cast<String, dynamic>());
    }
    return const AurralSearchResponse();
  }

  /// Requests a track that is not in the library as a new download. Reports
  /// whether Aurral queued it, found it already owned, or already had it
  /// pending.
  Future<AurralTrackRequestResult> requestTrack(AurralSearchTrack track) async {
    final Response<dynamic> response = await dio.post<dynamic>(
      'api/library/downloads/track',
      data: <String, dynamic>{
        'artistName': track.artistName,
        'trackName': track.title,
        if (track.albumTitle != null && track.albumTitle!.isNotEmpty)
          'albumName': track.albumTitle,
        if (track.albumMbid != null) 'albumMbid': track.albumMbid,
        if (track.trackMbid != null) 'trackMbid': track.trackMbid,
        if (track.artistMbid != null) 'artistMbid': track.artistMbid,
        if (track.releaseYear != null) 'releaseYear': track.releaseYear,
        if (track.durationMs != null) 'durationMs': track.durationMs,
        if (track.libraryTrackId != null)
          'libraryTrackId': track.libraryTrackId,
      },
      options: _auth,
    );
    final Object? data = response.data;
    if (data is Map) {
      return AurralTrackRequestResult.fromJson(data.cast<String, dynamic>());
    }
    return const AurralTrackRequestResult();
  }

  /// Requests a whole album that is not in the library. Aurral queues a
  /// download job per track it sets out to fetch. [AurralSearchAlbum.isRequestable]
  /// gates on the album and artist ids this endpoint requires.
  Future<AurralAlbumRequestResult> requestAlbum(AurralSearchAlbum album) async {
    final Response<dynamic> response = await dio.post<dynamic>(
      'api/library/albums/request',
      data: <String, dynamic>{
        'albumMbid': album.id,
        'albumName': album.title,
        'artistMbid': album.artistMbid,
        'artistName': album.artistName,
      },
      options: _auth,
    );
    final Object? data = response.data;
    if (data is Map) {
      return AurralAlbumRequestResult.fromJson(data.cast<String, dynamic>());
    }
    return const AurralAlbumRequestResult();
  }

  /// An artist's Aurral monitoring state, by MusicBrainz id. [added] is false
  /// when Aurral does not hold the artist in its library at all.
  Future<AurralArtistMonitoring> artistMonitoring(String artistMbid) async {
    final Response<dynamic> response = await dio.get<dynamic>(
      'api/library/artists/$artistMbid/monitoring',
      options: _auth,
    );
    final Object? data = response.data;
    if (data is Map) {
      return AurralArtistMonitoring.fromJson(data.cast<String, dynamic>());
    }
    return const AurralArtistMonitoring();
  }

  /// Turns an artist's Aurral monitoring on or off and returns the fresh
  /// state. Monitoring an artist Aurral does not have yet adds them to its
  /// library, so this is a write with a side effect, not only a flag flip.
  Future<AurralArtistMonitoring> setArtistMonitoring(
    String artistMbid, {
    required bool monitored,
  }) async {
    final Response<dynamic> response = await dio.put<dynamic>(
      'api/library/artists/$artistMbid',
      data: <String, dynamic>{
        'monitoring': <String, dynamic>{'monitored': monitored},
      },
      options: _auth,
    );
    final Object? data = response.data;
    if (data is Map) {
      return AurralArtistMonitoring.fromJson(data.cast<String, dynamic>());
    }
    return AurralArtistMonitoring(monitored: monitored);
  }
}
