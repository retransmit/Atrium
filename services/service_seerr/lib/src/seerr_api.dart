import 'dart:async';

import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'models/seerr_counts.dart';
import 'models/seerr_discover.dart';
import 'models/seerr_issue.dart';
import 'models/seerr_request.dart';
import 'models/seerr_service.dart';
import 'seerr_session.dart';

/// Thin client over the Seerr / Jellyseerr API.
///
/// Auth is either an `X-Api-Key` header (added by `core_networking`'s
/// [AuthInterceptor]) or a user's own session, which the Dio from
/// `createSeerrDio` signs in for. This client does not care which.
class SeerrApi {
  SeerrApi(
    this._dio, {
    bool? cacheImages = true,
    this.probeTimeout = const Duration(seconds: 3),
    this.retryAfter = const Duration(seconds: 30),
  }) : _cacheImages = cacheImages;

  /// A client whose artwork follows the server's Image Caching setting, read
  /// from its public settings. Until that read succeeds, artwork comes from
  /// the image proxy, as it always did, and asking for artwork reads it again,
  /// at most once every [retryAfter].
  ///
  /// Every Seerr screen waits for this, so a server that accepts the read and
  /// then stalls is given [probeTimeout], not the client's full timeout.
  static Future<SeerrApi> connect(
    Dio dio, {
    Duration probeTimeout = const Duration(seconds: 3),
    Duration retryAfter = const Duration(seconds: 30),
  }) async {
    final SeerrApi api = SeerrApi(
      dio,
      cacheImages: null,
      probeTimeout: probeTimeout,
      retryAfter: retryAfter,
    );
    await api._readSettings();
    return api;
  }

  final Dio _dio;

  /// How long the Image Caching read may take before the proxy is kept.
  final Duration probeTimeout;

  /// How long to wait before reading Image Caching again after a failed read.
  final Duration retryAfter;

  /// The server's Image Caching setting, or null while it is not known.
  bool? _cacheImages;

  /// Called when a later read finds Image Caching off, which moves artwork
  /// from the proxy to TMDB, so screens already showing proxy URLs rebuild.
  VoidCallback? onCacheImagesChanged;
  Future<void>? _reading;
  DateTime? _lastRead;

  /// Whether the server's Image Caching is on, so its `/imageproxy` serves
  /// artwork. Off, that proxy answers 404 for everything. Taken as on while
  /// the setting is not known.
  bool get cacheImages => _cacheImages ?? true;

  /// The Image Caching read in flight, if any.
  @visibleForTesting
  Future<void>? get settingsRead => _reading;

  Future<void> _readSettings() {
    return _reading ??= () async {
      _lastRead = DateTime.now();
      final CancelToken cancel = CancelToken();
      try {
        // Public, so it neither waits on nor depends on a sign-in.
        final Response<dynamic> resp = await _dio
            .get<dynamic>(
              '$_base/settings/public',
              cancelToken: cancel,
              options: Options(extra: <String, dynamic>{seerrNoSession: true}),
            )
            .timeout(probeTimeout);
        final Object? data = resp.data;
        if (data is Map) {
          // A server without the flag predates Image Caching; keep the proxy.
          final bool? before = _cacheImages;
          _cacheImages = data['cacheImages'] != false;
          if (before == null && _cacheImages == false) {
            onCacheImagesChanged?.call();
          }
        }
      } on Object {
        // Not reachable, too slow, or not Seerr's answer; asked again later.
        cancel.cancel();
      } finally {
        _reading = null;
      }
    }();
  }

  void _readSettingsAgain() {
    final DateTime? last = _lastRead;
    if (_reading != null ||
        (last != null && DateTime.now().difference(last) < retryAfter)) {
      return;
    }
    unawaited(_readSettings());
  }

  static const String _base = 'api/v1';

  /// Poster or backdrop URL for a TMDB image path.
  ///
  /// With Image Caching on, Seerr serves the artwork from `/imageproxy`, which
  /// sits outside its API and takes no credentials, and TMDB never hears from
  /// the device. With it off that proxy answers 404, so the picture comes
  /// straight from `image.tmdb.org`, as Seerr's own web UI does then.
  ///
  /// The proxy's base comes from the Dio, so it follows whichever of the
  /// instance's URLs the current network resolved to. Null for a null or empty
  /// [path], which the caller renders as a placeholder.
  String? imageUrl(String? path, {String size = 'w342'}) {
    if (path == null || path.isEmpty) {
      return null;
    }
    if (_cacheImages == null) {
      _readSettingsAgain();
    }
    final String rel = path.startsWith('/') ? path : '/$path';
    if (!cacheImages) {
      return 'https://image.tmdb.org/t/p/$size$rel';
    }
    final Uri base = Uri.parse(_dio.options.baseUrl);
    return base.resolve('imageproxy/tmdb/t/p/$size$rel').toString();
  }

  Future<List<SeerrRequest>> getRequests({
    int take = 30,
    int skip = 0,
    String sort = 'added',
    String? filter,
  }) async {
    try {
      final Map<String, dynamic> query = <String, dynamic>{
        'take': take,
        'skip': skip,
        'sort': sort,
      };
      if (filter != null) query['filter'] = filter;
      final Response<dynamic> resp = await _dio.get<dynamic>(
        '$_base/request',
        queryParameters: query,
      );
      return SeerrRequestPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  /// All requests (the `/request` endpoint caps each page, so a single call
  /// would only ever return one page). A safety cap stops runaway paging on
  /// very large libraries.
  ///
  /// Unfiltered calls read the total from `/request/count` first and fetch
  /// every page concurrently - on large instances (~1500 requests = 15 pages)
  /// serial paging made every load and refresh wait out 15 round trips.
  /// Filtered calls, and unfiltered ones whose count the server answers
  /// without a usable total, keep the serial short-page loop: the counts
  /// endpoint has no per-filter total for every filter value, and without a
  /// total the page count is unknown. A count of 0 takes the loop too - a
  /// reply without `total` reads as 0, and the loop settles a truly empty
  /// server in one request. A count that cannot reach the server throws.
  ///
  /// [ownOnly] is for a user who sees only their own requests. The count is
  /// of every request on the server, while `/request` answers such a user
  /// with theirs alone, so sizing the pages from it would fetch every page
  /// the owner would. Their few requests take the loop instead.
  Future<List<SeerrRequest>> getAllRequests({
    String sort = 'added',
    String? filter,
    bool ownOnly = false,
  }) async {
    const int pageSize = 100;
    const int maxItems = 2000;
    final int? total =
        filter != null || ownOnly ? null : await _requestTotal();
    if (total != null) {
      final List<List<SeerrRequest>> pages = await Future.wait(
        <Future<List<SeerrRequest>>>[
          for (int skip = 0;
              skip < total && skip < maxItems;
              skip += pageSize)
            getRequests(take: pageSize, skip: skip, sort: sort),
        ],
      );
      return <SeerrRequest>[for (final List<SeerrRequest> p in pages) ...p];
    }
    final List<SeerrRequest> all = <SeerrRequest>[];
    int skip = 0;
    while (true) {
      final List<SeerrRequest> page = await getRequests(
        take: pageSize,
        skip: skip,
        sort: sort,
        filter: filter,
      );
      all.addAll(page);
      if (page.length < pageSize || all.length >= maxItems) {
        break;
      }
      skip += pageSize;
    }
    return all;
  }

  /// The total from `/request/count`, or null when the server answered
  /// without a usable one (no count endpoint, a 401/403, a 5xx, an odd body,
  /// a 0). A count that times out or cannot connect throws instead: every
  /// page would fail the same way, and after a timeout only at the end of a
  /// second full wait.
  Future<int?> _requestTotal() async {
    try {
      final int total = (await getRequestCounts()).total;
      return total > 0 ? total : null;
    } catch (e) {
      if (e is NetworkTimeoutException ||
          e is NetworkUnreachableException ||
          e is NetworkTlsException ||
          e is NetworkCancelledException) {
        rethrow;
      }
      return null;
    }
  }

  /// The user the instance acts as: the signed-in account, or for an API key
  /// Seerr's owner.
  Future<SeerrUser> me() async {
    try {
      final Response<dynamic> resp = await _dio.get<dynamic>('$_base/auth/me');
      return SeerrUser.fromJson(resp.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<SeerrCounts> getRequestCounts() async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/request/count');
      return SeerrCounts.fromJson(resp.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<SeerrRequest> createRequest({
    required String mediaType,
    required int mediaId,
    bool is4k = false,
    int? serverId,
    int? profileId,
    String? rootFolder,
  }) async {
    try {
      final Map<String, dynamic> data = <String, dynamic>{
        'mediaType': mediaType,
        'mediaId': mediaId,
        'is4k': is4k,
        if (serverId != null) 'serverId': serverId,
        if (profileId != null) 'profileId': profileId,
        if (rootFolder != null && rootFolder.isNotEmpty)
          'rootFolder': rootFolder,
      };
      if (mediaType.toLowerCase() == 'tv') {
        data['seasons'] = 'all';
      }
      final Response<dynamic> resp = await _dio.post<dynamic>(
        '$_base/request',
        data: data,
      );
      return SeerrRequest.fromJson(resp.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  /// Radarr (movie) or Sonarr (tv) servers configured in Seerr. Used to offer
  /// quality-profile / root-folder choices when requesting.
  Future<List<SeerrServer>> getServers(String mediaType) async {
    final String svc = mediaType.toLowerCase() == 'tv' ? 'sonarr' : 'radarr';
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/service/$svc');
      final List<dynamic> list = (resp.data as List<dynamic>?) ?? <dynamic>[];
      return list
          .map((dynamic e) => SeerrServer.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  /// Quality profiles + root folders for one [serverId].
  Future<SeerrServerDetails> getServerDetails(
    String mediaType,
    int serverId,
  ) async {
    final String svc = mediaType.toLowerCase() == 'tv' ? 'sonarr' : 'radarr';
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/service/$svc/$serverId');
      return SeerrServerDetails.fromJson(resp.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<void> deleteRequest(int requestId) async {
    try {
      await _dio.delete<dynamic>('$_base/request/$requestId');
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<void> retryRequest(int requestId) =>
      _post('$_base/request/$requestId/retry');

  Future<void> approve(int requestId) =>
      _post('$_base/request/$requestId/approve');

  Future<void> decline(int requestId) =>
      _post('$_base/request/$requestId/decline');

  Future<void> _post(String path) async {
    try {
      await _dio.post<dynamic>(path);
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  // --- Issues ---

  Future<List<SeerrIssue>> getIssues({
    int take = 100,
    int skip = 0,
    String filter = 'all',
  }) async {
    try {
      final Response<dynamic> resp = await _dio.get<dynamic>(
        '$_base/issue',
        queryParameters: <String, dynamic>{
          'take': take,
          'skip': skip,
          'sort': 'added',
          'filter': filter,
        },
      );
      return SeerrIssuePage.fromJson(resp.data as Map<String, dynamic>).results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<SeerrIssue> getIssue(int id) async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/issue/$id');
      return SeerrIssue.fromJson(resp.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  /// [mediaId] is the internal Seerr media DB id ([SeerrMedia.id]), not the
  /// TMDB id.
  Future<SeerrIssue> createIssue({
    required int issueType,
    required String message,
    required int mediaId,
  }) async {
    try {
      final Response<dynamic> resp = await _dio.post<dynamic>(
        '$_base/issue',
        data: <String, dynamic>{
          'issueType': issueType,
          'message': message,
          'mediaId': mediaId,
        },
      );
      return SeerrIssue.fromJson(resp.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<void> addIssueComment(int issueId, String message) async {
    try {
      await _dio.post<dynamic>(
        '$_base/issue/$issueId/comment',
        data: <String, dynamic>{'message': message},
      );
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<void> setIssueStatus(int issueId, {required bool resolved}) =>
      _post('$_base/issue/$issueId/${resolved ? 'resolved' : 'open'}');

  // --- Seerr / Discover Endpoints ---

  Future<SeerrDiscoverResult> getMediaDetails(
    String mediaType,
    int tmdbId,
  ) async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/$mediaType/$tmdbId');
      final Map<String, dynamic> data = resp.data as Map<String, dynamic>;
      // The endpoints return full details but include mediaInfo. mediaType is not always set by default.
      data['mediaType'] ??= mediaType;
      return SeerrDiscoverResult.fromJson(data);
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrDiscoverResult>> search(String query) async {
    try {
      final Response<dynamic> resp = await _dio.get<dynamic>(
        '$_base/search?query=${Uri.encodeComponent(query)}',
      );
      return SeerrDiscoverPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrDiscoverResult>> discoverMovies() async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/discover/movies');
      return SeerrDiscoverPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrGenre>> getMovieGenres() async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/genres/movie');
      final List<dynamic> list = resp.data as List<dynamic>;
      return list
          .map((dynamic e) => SeerrGenre.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrDiscoverResult>> getMoviesByGenre(int genreId) async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/discover/movies/genre/$genreId');
      return SeerrDiscoverPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrDiscoverResult>> getUpcomingMovies() async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/discover/movies/upcoming');
      return SeerrDiscoverPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrDiscoverResult>> discoverTvShows() async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/discover/tv');
      return SeerrDiscoverPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrGenre>> getTvGenres() async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/genres/tv');
      final List<dynamic> list = resp.data as List<dynamic>;
      return list
          .map((dynamic e) => SeerrGenre.fromJson(e as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrDiscoverResult>> getTvShowsByGenre(int genreId) async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/discover/tv/genre/$genreId');
      return SeerrDiscoverPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrDiscoverResult>> getUpcomingTvShows() async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/discover/tv/upcoming');
      return SeerrDiscoverPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrDiscoverResult>> getTrending() async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/discover/trending');
      return SeerrDiscoverPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrDiscoverResult>> getRecommendations(
    String mediaType,
    int tmdbId,
  ) async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/$mediaType/$tmdbId/recommendations');
      return SeerrDiscoverPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  Future<List<SeerrDiscoverResult>> getSimilar(
    String mediaType,
    int tmdbId,
  ) async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/$mediaType/$tmdbId/similar');
      return SeerrDiscoverPage.fromJson(resp.data as Map<String, dynamic>)
          .results;
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  /// The signed-in user's watchlist.
  ///
  /// Entries are bare: a title, a media type and a `tmdbId`. For a user
  /// without a Plex token they are rows of Seerr's own watchlist table, whose
  /// `id` is the row's number rather than the title's, so the TMDB id is read
  /// from `tmdbId` and anything without one is dropped.
  ///
  /// No shape carries artwork, so each entry is filled from its movie or TV
  /// details, as Seerr's own web page does per card. An entry whose details
  /// cannot be read stays in the row with only its title.
  Future<List<SeerrDiscoverResult>> getWatchlist() async {
    try {
      final Response<dynamic> resp =
          await _dio.get<dynamic>('$_base/discover/watchlist');
      final Map<String, dynamic> data = resp.data as Map<String, dynamic>;
      final List<dynamic> raw =
          (data['results'] as List<dynamic>?) ?? <dynamic>[];
      final List<SeerrDiscoverResult> bare = <SeerrDiscoverResult>[];
      for (final dynamic e in raw) {
        if (e is! Map<String, dynamic>) continue;
        final Object? tmdbId = e['tmdbId'] ?? e['id'];
        if (tmdbId is! int) continue;
        bare.add(
          SeerrDiscoverResult(
            id: tmdbId,
            mediaType: e['mediaType'] as String? ?? 'movie',
            title: e['title'] as String?,
          ),
        );
      }
      return Future.wait(bare.map(_withDetails));
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }

  /// Puts a title on the signed-in user's Seerr watchlist. Seerr answers
  /// 409 when it is already there, which counts as done.
  Future<void> addToWatchlist({
    required int tmdbId,
    required String mediaType,
    String? title,
  }) async {
    try {
      await _dio.post<dynamic>(
        '$_base/watchlist',
        data: <String, dynamic>{
          'tmdbId': tmdbId,
          'mediaType': mediaType,
          if (title != null) 'title': title,
        },
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 409) return;
      throw NetworkException.fromDio(e);
    }
  }

  /// Takes a title off the signed-in user's Seerr watchlist.
  Future<void> removeFromWatchlist({
    required int tmdbId,
    required String mediaType,
  }) async {
    try {
      await _dio.delete<dynamic>(
        '$_base/watchlist/$tmdbId',
        queryParameters: <String, dynamic>{'mediaType': mediaType},
      );
    } on DioException catch (e) {
      // Already gone, e.g. removed from another device: the goal is met.
      if (e.response?.statusCode == 404) return;
      throw NetworkException.fromDio(e);
    }
  }

  Future<SeerrDiscoverResult> _withDetails(SeerrDiscoverResult item) async {
    try {
      final SeerrDiscoverResult full =
          await getMediaDetails(item.mediaType, item.id);
      return full.copyWith(id: item.id, mediaType: item.mediaType);
    } on Object {
      return item;
    }
  }
}
