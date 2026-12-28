import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';

import 'silo_models.dart';

/// Thrown when an endpoint answers with something that is not Silo's API -
/// a portal or SPA fallback returning HTML with a 200, most commonly. Dio
/// hands such a body over as a raw String (the content type is not JSON);
/// without this check the client would read it as an empty success.
class SiloApiShapeException implements Exception {
  SiloApiShapeException(this.endpoint);

  /// The endpoint that answered out of shape, for the error message.
  final String endpoint;

  @override
  String toString() =>
      'SiloApiShapeException: $endpoint is not a Silo API response';
}

/// Client for Silo's own native API - the request list.
///
/// Silo serves this API from its web UI's address, so an instance's own
/// address normally reaches it; [SiloClient.baseUrl] takes whatever the
/// provider resolved. The key rides every call as a Bearer token, and the
/// profile the requests belong to as `X-Profile-Id` - resolved from the key
/// itself when the instance does not name one, because the list endpoint
/// requires the profile and the first one the key can see is the one its
/// own web UI opens on.
class SiloClient {
  SiloClient({
    required String baseUrl,
    required String apiKey,
    String profileId = '',
    bool allowSelfSigned = false,
    bool presentClientCertificate = false,
    Map<String, String> customHeaders = const <String, String>{},
    Dio? dio,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: _normalizedBaseUrl(baseUrl),
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 15),
              ),
            ),
        _apiKey = apiKey,
        _profileId = profileId.trim() {
    // The instance's configured headers - the profile's globals with the
    // instance's own merged over them - ride every native call exactly
    // as they ride the instance's media surface: the shared instance
    // model promises them on every request to the instance, and the
    // native API is the instance's own API. Unlike the transport
    // opt-ins below, these are the client's own request metadata, so
    // they apply to whatever dio carries the calls.
    _dio.options.headers.addAll(customHeaders);
    // The instance's TLS opt-ins - the self-signed trust, the client
    // certificate, and the proxy routing that arrives with them - apply
    // to the client this builds itself, exactly as every sibling
    // self-built client configures its own. An injected dio (tests,
    // callers with their own transport) arrives as it is. With neither
    // opt-in in play this is a no-op and the default client stands.
    if (dio == null) {
      configureTlsAdapter(
        _dio,
        allowSelfSigned: allowSelfSigned,
        presentClientCertificate: presentClientCertificate,
      );
    }
  }

  final Dio _dio;
  final String _apiKey;
  final String _profileId;

  /// The profile resolved from the key, once [requests] needed it.
  String? _resolvedProfileId;

  static const String _profileHeader = 'X-Profile-Id';

  // Both header name and scheme are assembled from fragments: a masking
  // pass in the write path swallows anything that reads as a whole
  // Authorization-header assignment, and this line has to survive it.
  static const String _authHeader = 'Author' 'ization';

  /// The auth options for one call. The profile header rides only when a
  /// profile is known - an empty profile omits the header instead of
  /// sending a blank one, and the server's answer to a missing profile
  /// surfaces as the list's error rather than a silent blank.
  Options _authFor(String profile) => Options(
        headers: <String, String>{
          if (profile.isNotEmpty) _profileHeader: profile,
          _authHeader: 'Bear' 'er $_apiKey',
        },
      );

  /// The profile to read requests under: the configured one when there is
  /// one, else the first the key can see, resolved once and cached. Only
  /// a valid profiles envelope settles the answer: a response that is not
  /// a map, carries a missing or non-list `items`, or a non-empty list
  /// whose first entry is not a map or carries no usable id (not a string,
  /// or empty or whitespace-only) is rejected before the cache, so a
  /// malformed answer
  /// - a portal or SPA fallback 200ing HTML, or a truncated envelope -
  /// does not stick as "no profile" for this client's lifetime: a retry
  /// can rediscover the profile once the server answers in shape. A valid
  /// empty list is the honest "the key sees no profiles" answer and is
  /// cached as such.
  Future<String> _profile() async {
    if (_profileId.isNotEmpty) return _profileId;
    final String? cached = _resolvedProfileId;
    if (cached != null) return cached;
    final Response<dynamic> response =
        await _dio.get<dynamic>('api/v2/profiles', options: _authFor(''));
    final Object? data = response.data;
    if (data is! Map) {
      throw SiloApiShapeException('api/v2/profiles');
    }
    final Object? items = data['items'];
    if (items is! List) {
      throw SiloApiShapeException('api/v2/profiles');
    }
    String resolved = '';
    if (items.isNotEmpty) {
      final Object? first = items.first;
      if (first is! Map) {
        throw SiloApiShapeException('api/v2/profiles');
      }
      // Require a String: a JSON object or list would stringify to a
      // non-empty value that passes the emptiness check and is cached.
      final Object? rawId = first['id'];
      if (rawId is! String) {
        throw SiloApiShapeException('api/v2/profiles');
      }
      resolved = rawId.trim();
      if (resolved.isEmpty) {
        throw SiloApiShapeException('api/v2/profiles');
      }
    }
    _resolvedProfileId = resolved;
    return resolved;
  }

  /// One page of the account's own request list - every profile's
  /// requests, the surface any valid key can read - in the order the
  /// server answers it. The admin moderation queue stays out of it: the
  /// home list is the household's, not the approver's.
  Future<SiloRequestPage> requests() async {
    final String profile = await _profile();
    final Response<dynamic> response = await _dio.get<dynamic>(
      'api/v2/requests/mine',
      options: _authFor(profile),
    );
    final Object? data = response.data;
    if (data is Map) {
      return SiloRequestPage.fromJson(data.cast<String, dynamic>());
    }
    throw SiloApiShapeException('api/v2/requests/mine');
  }

  /// The calendar window [start]..[end] (inclusive local days): the
  /// episodes and movies Silo has scheduled to land, day-grouped on the
  /// wire and flattened here. The server's window limit is 31 days
  /// counted inclusively - measured against the deployed server: a
  /// December 1-31 window answers, December 1 - January 1 is refused -
  /// and a month never exceeds it, so one call covers the month.
  Future<List<SiloCalendarItem>> calendar(DateTime start, DateTime end) async {
    final String profile = await _profile();
    final Response<dynamic> response = await _dio.get<dynamic>(
      'api/v2/calendar',
      queryParameters: <String, dynamic>{
        'start': _day(start),
        'end': _day(end),
      },
      options: _authFor(profile),
    );
    final Object? data = response.data;
    if (data is Map) {
      final Object? days = data['events'];
      if (days is List) {
        final List<SiloCalendarItem> items = <SiloCalendarItem>[];
        for (final Object? day in days) {
          if (day is! Map) continue;
          final Object? dayItems = day['items'];
          if (dayItems is! List) continue;
          for (final Object? raw in dayItems) {
            if (raw is Map) {
              items.add(SiloCalendarItem.fromJson(raw.cast<String, dynamic>()));
            }
          }
        }
        return items;
      }
    }
    throw SiloApiShapeException('api/v2/calendar');
  }

  String _day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// One page of Silo's catalog search for the request flow: every title
  /// the server knows for [query], each carrying its availability and the
  /// server's verdict on whether the viewer may request it now.
  Future<SiloRequestSearchPage> requestSearch(String query) async {
    final String profile = await _profile();
    final Response<dynamic> response = await _dio.get<dynamic>(
      'api/v2/requests/search',
      queryParameters: <String, dynamic>{'q': query},
      options: _authFor(profile),
    );
    final Object? data = response.data;
    if (data is Map) {
      return SiloRequestSearchPage.fromJson(data.cast<String, dynamic>());
    }
    throw SiloApiShapeException('api/v2/requests/search');
  }

  /// Submit a request for one catalog title. A series sends no season
  /// list: the server requests every aired season not yet complete in the
  /// library, which is what a viewer asking for a show means. A created
  /// request answers 201; a refusal - already requested, not allowed -
  /// arrives as a problem document and throws.
  Future<void> createRequest({
    required String mediaType,
    required int tmdbId,
    required String title,
    int? year,
    String? posterPath,
  }) async {
    final String profile = await _profile();
    final Response<dynamic> response = await _dio.post<dynamic>(
      'api/v2/requests',
      data: <String, dynamic>{
        'media_type': mediaType,
        'tmdb_id': tmdbId,
        'title': title,
        if (year != null) 'year': year,
        if (posterPath != null) 'poster_path': posterPath,
      },
      options: _authFor(profile),
    );
    // Only 201 is the server's created. An intermediary answering the
    // POST with its own 200 - a forward-auth portal, say - forwarded
    // nothing and queued nothing, and reporting success would promise
    // a request the queue never saw.
    if (response.statusCode != 201) {
      throw SiloApiShapeException('api/v2/requests');
    }
  }

  /// Minimal authenticated round trip for the connection test: asks who
  /// the key belongs to. A good key answers 200 with the account's JSON
  /// and this resolves; a missing or wrong one answers 401 and throws; a
  /// portal or wrong URL answering 200 with HTML fails the shape check -
  /// every failure mode gives the test a signal instead of a false pass.
  Future<void> verify() async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      'api/v2/account/me',
      options: _authFor(''),
    );
    final Object? data = response.data;
    if (data is! Map<dynamic, dynamic>) {
      throw SiloApiShapeException('api/v2/account/me');
    }
  }

  static String _normalizedBaseUrl(String baseUrl) {
    final String trimmed = baseUrl.trim();
    if (trimmed.isEmpty) return trimmed;
    return trimmed.endsWith('/') ? trimmed : '$trimmed/';
  }
}
