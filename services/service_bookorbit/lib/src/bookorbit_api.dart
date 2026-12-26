import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'bookorbit_session.dart';
import 'models/bookorbit_models.dart';

export 'models/bookorbit_models.dart';

/// Turns one BookOrbit failure into one human-readable line.
///
/// The screens used to show `'$error'`, and for a [DioException] that is
/// Dio's own `toString()`, which carries no server reason: the user saw
/// "DioException [bad response]: null" where BookOrbit had explained
/// itself. NestJS sends refusals as `{"message": ...}` - a string, or a
/// list of validation messages - so prefer those, then the status code,
/// then whatever else there is.
String bookorbitErrorReason(Object error) {
  if (error is! DioException) {
    return '$error';
  }
  final String? said = _bodyMessage(error.response?.data);
  if (said != null && said.isNotEmpty) {
    return said;
  }
  final int? status = error.response?.statusCode;
  if (status == 401) {
    return 'BookOrbit refused the credentials. Check the sign-in.';
  }
  if (status == 403) {
    return 'BookOrbit answered 403: the account or API key may lack '
        'permission for this.';
  }
  if (status == 404) {
    return 'BookOrbit does not have that (404).';
  }
  if (status == 429) {
    return 'BookOrbit is rate-limiting. Wait a minute or two, then retry.';
  }
  if (status != null) {
    return 'BookOrbit answered $status.';
  }
  return 'Could not reach BookOrbit (${error.type.name}).';
}

String? _bodyMessage(Object? data) {
  if (data is Map) {
    final Object? message = data['message'] ?? data['error'];
    if (message is String && message.isNotEmpty) {
      return message;
    }
    if (message is List) {
      final String joined = message.whereType<String>().join(', ').trim();
      if (joined.isNotEmpty) {
        return joined;
      }
    }
  }
  if (data is String && data.isNotEmpty) {
    return data;
  }
  return null;
}

/// The BookOrbit REST client.
///
/// Every call rides a Dio built by [createBookOrbitDio], whose session
/// interceptor signs in before the first request, attaches the Bearer header,
/// and re-authenticates once when the server refuses an expired or evicted
/// token. Failures surface as the shared `NetworkException`s the rest of
/// Atrium shows one way, mapped by `NetworkException.fromDio`.
///
/// Verified against a live v3.13 instance (December 2026):
///  - `POST /books/query` answers **201**, not 200 (accepted either way);
///  - pagination is a `pagination` object; top-level `limit`/`offset` are
///    silently ignored;
///  - library filters match by library **name** inside a GroupRule;
///  - page size must stay at or below 20 or the server returns nothing;
///  - covers and thumbnails need the Bearer header; query-param auth is 401.
class BookOrbitApi {
  BookOrbitApi(this._dio);

  final Dio _dio;

  /// The server's largest accepted page. Asking for more returns empty.
  static const int maxPageSize = 20;

  /// The signed-in account. Doubles as the connection test.
  ///
  /// A portal that answers 200 with a login page must not pass for an
  /// account, so the shape is checked before the record is believed.
  Future<BookOrbitUser> me() async {
    final Response<dynamic> response =
        await _dio.get<dynamic>('api/v1/auth/me');
    final Object? data = response.data;
    if (data is! Map || data['id'] == null) {
      throw _unexpectedAnswer(response);
    }
    return BookOrbitUser.fromJson(_map(data));
  }

  // ------------------------------------------------------------- libraries

  /// Every library on the instance.
  ///
  /// Resolved by name at call time, never by a remembered id: ids drift
  /// between installs (the probe instance numbers its main library 6, but a
  /// fresh one numbers it differently).
  Future<List<BookOrbitLibrary>> libraries() async {
    final Response<dynamic> response =
        await _dio.get<dynamic>('api/v1/libraries');
    final Object? data = response.data;
    final List<BookOrbitLibrary> result = <BookOrbitLibrary>[];
    if (data is List) {
      for (final Object? entry in data) {
        if (entry is Map) {
          result.add(BookOrbitLibrary.fromJson(_map(entry)));
        }
      }
    } else if (data is Map && data['items'] is List) {
      for (final Object? entry in data['items'] as List) {
        if (entry is Map) {
          result.add(BookOrbitLibrary.fromJson(_map(entry)));
        }
      }
    }
    return result;
  }

  /// The instance's default request destinations, per media kind.
  ///
  /// An account whose requests are approved without review (superuser or
  /// `book_request_auto_approve`) must name a destination library when it
  /// files: nobody decides on the request afterwards, so there is no later
  /// point to pick one. The server resolves the defaults from its
  /// automation settings; the request sheet offers them as the
  /// pre-selection. An instance may refuse the route to a plain key - the
  /// caller treats a refusal as "no pre-selection", not as an error.
  Future<Map<String, int>> defaultDestinations() async {
    final Response<dynamic> response =
        await _dio.get<dynamic>('api/v1/book-requests/default-destinations');
    final Object? data = response.data;
    final Map<String, int> result = <String, int>{};
    if (data is Map) {
      for (final MapEntry<Object?, Object?> entry in data.entries) {
        final Object? destination = entry.value;
        if (destination is Map) {
          final Object? rawId = destination['libraryId'];
          final int? libraryId =
              rawId is int ? rawId : int.tryParse('${rawId ?? ''}');
          if (libraryId != null) {
            result['${entry.key}'] = libraryId;
          }
        }
      }
    }
    return result;
  }

  /// The instance's configured metadata providers, keyed by provider key
  /// for the labels a filed request's sources carry. An instance that
  /// refuses the route (or one that cannot be read) yields an empty map;
  /// callers fall back to the provider key itself.
  Future<Map<String, String>> metadataProviderLabels() async {
    try {
      final Response<dynamic> response =
          await _dio.get<dynamic>('api/v1/metadata-fetch/providers');
      final Object? data = response.data;
      final Map<String, String> labels = <String, String>{};
      if (data is List) {
        for (final Object? entry in data) {
          if (entry is Map && entry['key'] != null) {
            final String key = '${entry['key']}';
            final Object? label = entry['label'];
            labels[key] = label is String && label.isNotEmpty ? label : key;
          }
        }
      }
      return labels;
    } on DioException {
      return const <String, String>{};
    }
  }

  /// Streams the metadata providers' records for a title, the way the web
  /// request search does: every enabled provider answers with its own
  /// candidates over one SSE stream, and the stream ends when they are
  /// all done. `provider-status` events say a provider stopped early;
  /// they carry no record and are dropped, as is a malformed event. The
  /// optional `cache` marker on a candidate describes the answer, not the
  /// record, and never travels with it.
  Future<List<BookOrbitMetadataCandidate>> searchMetadataCandidates({
    required String title,
    String? author,
    String? mediaKind,
    List<String>? mediaKinds,
    CancelToken? cancelToken,
    Duration? idleTimeout,
    void Function(BookOrbitMetadataCandidate candidate)? onCandidate,
  }) async {
    // The request rides a request-scoped token: cancelling the stream
    // subscription alone does not abort the underlying HTTP request -
    // the adapter only aborts on the token's future - so the idle
    // timeout cancels this token, and the caller's cancellation is
    // forwarded to it.
    final CancelToken scoped = CancelToken();
    unawaited(
      cancelToken?.whenCancel.then((_) {
        if (!scoped.isCancelled) {
          scoped.cancel();
        }
      }),
    );
    final Response<ResponseBody> response = await _dio.get<ResponseBody>(
      'api/v1/metadata-fetch/stream',
      queryParameters: <String, dynamic>{
        'title': title,
        if (author != null && author.isNotEmpty) 'author': author,
        if (mediaKind != null && mediaKind.isNotEmpty) 'mediaKind': mediaKind,
        if (mediaKinds != null && mediaKinds.isNotEmpty)
          'mediaKinds': mediaKinds.join(','),
      },
      cancelToken: scoped,
      options: Options(responseType: ResponseType.stream),
    );
    final ResponseBody? body = response.data;
    if (body == null) {
      return const <BookOrbitMetadataCandidate>[];
    }
    final List<BookOrbitMetadataCandidate> found =
        <BookOrbitMetadataCandidate>[];
    String? eventName;
    // The stream may deliver the whole body as one chunk, so the decoded
    // text is split into lines before the events are read. The idle
    // timeout bounds the wait: Dio's receive timeout only starts once a
    // chunk arrives, so a server that answers with headers but never
    // sends a body would otherwise hang the sheet's search state.
    try {
      await for (final String line in utf8.decoder
          .bind(body.stream)
          .transform(const LineSplitter())
          .timeout(idleTimeout ?? const Duration(seconds: 20))) {
        if (line.startsWith('event:')) {
          eventName = line.substring('event:'.length).trim();
          continue;
        }
        if (!line.startsWith('data:')) {
          continue;
        }
        final String? data = eventName == 'provider-status'
            ? null
            : line.substring('data:'.length).trim();
        eventName = null;
        if (data == null || data.isEmpty) {
          continue;
        }
        try {
          final Object? payload = jsonDecode(data);
          if (payload is! Map) {
            continue;
          }
          final Object? row =
              payload['candidate'] is Map ? payload['candidate'] : payload;
          if (row is! Map || row['providerId'] == null) {
            continue;
          }
          final BookOrbitMetadataCandidate candidate =
              BookOrbitMetadataCandidate.fromJson(_map(row));
          found.add(candidate);
          onCandidate?.call(candidate);
        } on FormatException {
          // A malformed event is dropped, as the web client drops it.
        }
      }
    } on TimeoutException {
      // Headers arrived but the body never did: cancel the scoped token
      // so the adapter closes the response, then surface the stall.
      // Closing the sheet still cancels through the caller's token.
      scoped.cancel();
      throw DioException(
        requestOptions: response.requestOptions,
        type: DioExceptionType.connectionTimeout,
      );
    }
    return found;
  }

  // ----------------------------------------------------------------- books

  /// One page of the book query.
  ///
  /// [libraryName] filters through a GroupRule on the library name field.
  /// [sortField] must be one the server allows (checked against its sort
  /// builder): `title`, `author`, `series`, `seriesIndex`, `addedAt`,
  /// `lastReadAt`, `fileSize`, `readProgress`. [sortDir] is `asc` or `desc`.
  Future<BookOrbitBookPage> queryBooks({
    String? libraryName,
    int page = 0,
    int size = maxPageSize,
    String sortField = 'title',
    String sortDir = 'asc',
    String? query,
  }) async {
    final int capped = size.clamp(1, maxPageSize);
    final Map<String, dynamic> body = <String, dynamic>{
      'pagination': <String, int>{'page': page, 'size': capped},
      'sort': <Map<String, String>>[
        <String, String>{'field': sortField, 'dir': sortDir},
      ],
      if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
      if (libraryName != null && libraryName.isNotEmpty)
        'filter': <String, dynamic>{
          'type': 'group',
          'join': 'AND',
          'rules': <Map<String, dynamic>>[
            <String, dynamic>{
              'type': 'rule',
              'field': 'library',
              'operator': 'includesAny',
              'value': <String>[libraryName],
            },
          ],
        },
    };
    final Response<dynamic> response =
        await _dio.post<dynamic>('api/v1/books/query', data: body);
    return BookOrbitBookPage.fromJson(_map(response.data));
  }

  // --------------------------------------------------------- bookshelves

  /// The viewer's bookshelves (collections), in the order the server
  /// returns them. The list endpoint sends a plain array of collections.
  Future<List<BookOrbitCollection>> collections() async {
    final Response<dynamic> response =
        await _dio.get<dynamic>('api/v1/collections');
    final Object? data = response.data;
    final List<BookOrbitCollection> result = <BookOrbitCollection>[];
    if (data is List) {
      for (final Object? entry in data) {
        if (entry is Map) {
          result.add(BookOrbitCollection.fromJson(_map(entry)));
        }
      }
    }
    return result;
  }

  /// One page of a bookshelf's books, in the shelf's own order (the server
  /// sorts by collection order). [size] is capped at [maxPageSize]: the
  /// shared query builder returns no items at all when a page size far
  /// exceeds the number of matches. A portal that answers 200 with a
  /// login page must not pass for a page of books, so the envelope is
  /// checked before the items are believed.
  Future<BookOrbitBookPage> collectionBooks(
    int collectionId, {
    int page = 0,
    int size = maxPageSize,
  }) async {
    final int capped = size.clamp(1, maxPageSize);
    final Response<dynamic> response = await _dio.get<dynamic>(
      'api/v1/collections/$collectionId/books',
      queryParameters: <String, dynamic>{'page': page, 'size': capped},
    );
    final Object? data = response.data;
    if (data is! Map || data['items'] is! List) {
      throw _unexpectedAnswer(response);
    }
    return BookOrbitBookPage.fromJson(_map(data));
  }

  /// Free-text search. Returns book summaries; the search endpoint does not
  /// send `seriesIndex`, and caps results around ten.
  Future<List<BookOrbitBookSummary>> search(String query) async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      'api/v1/books/search',
      queryParameters: <String, dynamic>{'q': query},
    );
    final Object? data = response.data;
    final List<BookOrbitBookSummary> result = <BookOrbitBookSummary>[];
    if (data is List) {
      for (final Object? entry in data) {
        if (entry is Map) {
          result.add(BookOrbitBookSummary.fromJson(_map(entry)));
        }
      }
    }
    return result;
  }

  // ------------------------------------------------------------- requests

  /// Book requests, filtered by [view] (`needs_action`, `in_progress`,
  /// `finished`, `closed`, `hidden`) and/or [status] (the pipeline state).
  /// With no view the list is the whole queue minus rows the viewer has
  /// hidden. Ordering is explicit ([sortBy] over [sortDir], e.g.
  /// `createdAt` desc) so callers are not at the mercy of the endpoint's
  /// default. The list endpoint takes `limit`, not `page`/`size`.
  Future<BookOrbitRequestPage> requests({
    String? view,
    String? status,
    String? sortBy,
    String? sortDir,
    int limit = maxPageSize,
  }) async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      'api/v1/book-requests',
      queryParameters: <String, dynamic>{
        if (view != null && view.isNotEmpty) 'view': view,
        if (status != null && status.isNotEmpty) 'status': status,
        if (sortBy != null && sortBy.isNotEmpty) 'sortBy': sortBy,
        if (sortDir != null && sortDir.isNotEmpty) 'sortDir': sortDir,
        'limit': limit.clamp(1, maxPageSize),
      },
    );
    return BookOrbitRequestPage.fromJson(_map(response.data));
  }

  /// The request counters shown on the requests tab.
  Future<BookOrbitRequestSummary> requestSummary() async {
    final Response<dynamic> response =
        await _dio.get<dynamic>('api/v1/book-requests/summary');
    return BookOrbitRequestSummary.fromJson(_map(response.data));
  }

  /// Files a new request. [mediaKind] is `ebook` or `audiobook`; [title] is
  /// required and at most 500 characters. The rest is optional.
  Future<BookOrbitRequest> createRequest({
    required String mediaKind,
    required String title,
    String? subtitle,
    List<String>? authors,
    String? seriesName,
    int? seriesIndex,
    String? isbn10,
    String? isbn13,
    int? publishedYear,
    String? language,
    String? coverUrl,
    String? providerKey,
    String? providerId,
    List<BookOrbitMetadataSource>? metadataSources,
    List<String>? preferredFormats,
    int? targetLibraryId,
    String? note,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      'api/v1/book-requests',
      data: <String, dynamic>{
        'mediaKind': mediaKind,
        'title': title,
        if (subtitle != null && subtitle.isNotEmpty) 'subtitle': subtitle,
        if (authors != null && authors.isNotEmpty) 'authors': authors,
        if (seriesName != null && seriesName.isNotEmpty)
          'seriesName': seriesName,
        if (seriesIndex != null) 'seriesIndex': seriesIndex,
        if (isbn10 != null && isbn10.isNotEmpty) 'isbn10': isbn10,
        if (isbn13 != null && isbn13.isNotEmpty) 'isbn13': isbn13,
        if (publishedYear != null) 'publishedYear': publishedYear,
        if (language != null && language.isNotEmpty) 'language': language,
        if (coverUrl != null && coverUrl.isNotEmpty) 'coverUrl': coverUrl,
        if (providerKey != null && providerKey.isNotEmpty)
          'providerKey': providerKey,
        if (providerId != null && providerId.isNotEmpty)
          'providerId': providerId,
        if (metadataSources != null && metadataSources.isNotEmpty)
          'metadataSources': metadataSources
              .map((BookOrbitMetadataSource source) => source.toJson())
              .toList(),
        if (preferredFormats != null && preferredFormats.isNotEmpty)
          'preferredFormats': preferredFormats,
        if (targetLibraryId != null) 'targetLibraryId': targetLibraryId,
        if (note != null && note.isNotEmpty) 'note': note,
      },
    );
    final Object? data = response.data;
    // The server answers `{request, subscribed}` - the filed record is
    // nested one level down. A flat record is tolerated too, so a shape
    // change on either side cannot strand the sheet that filed it.
    final Object? record =
        data is Map && data['request'] is Map ? data['request'] : data;
    if (record is! Map || record['id'] == null) {
      throw _unexpectedAnswer(response);
    }
    return BookOrbitRequest.fromJson(_map(record));
  }

  /// Files one work as both media kinds at once, through the server's pair
  /// endpoint. A book that exists in only one format still gets both halves,
  /// so whichever medium exists can fulfill it. Each half may carry its own
  /// [preferredFormats]; the answer is one request per medium.
  Future<List<BookOrbitRequest>> createRequestPair({
    required String title,
    String? subtitle,
    List<String>? authors,
    String? seriesName,
    int? seriesIndex,
    String? isbn10,
    String? isbn13,
    int? publishedYear,
    String? language,
    String? coverUrl,
    String? providerKey,
    String? providerId,
    List<BookOrbitMetadataSource>? metadataSources,
    String? note,
    List<String>? ebookFormats,
    List<String>? audiobookFormats,
    int? targetLibraryId,
  }) async {
    final Response<dynamic> response = await _dio.post<dynamic>(
      'api/v1/book-requests/pairs',
      data: <String, dynamic>{
        'title': title,
        if (subtitle != null && subtitle.isNotEmpty) 'subtitle': subtitle,
        if (authors != null && authors.isNotEmpty) 'authors': authors,
        if (seriesName != null && seriesName.isNotEmpty)
          'seriesName': seriesName,
        if (seriesIndex != null) 'seriesIndex': seriesIndex,
        if (isbn10 != null && isbn10.isNotEmpty) 'isbn10': isbn10,
        if (isbn13 != null && isbn13.isNotEmpty) 'isbn13': isbn13,
        if (publishedYear != null) 'publishedYear': publishedYear,
        if (language != null && language.isNotEmpty) 'language': language,
        if (coverUrl != null && coverUrl.isNotEmpty) 'coverUrl': coverUrl,
        if (providerKey != null && providerKey.isNotEmpty)
          'providerKey': providerKey,
        if (providerId != null && providerId.isNotEmpty)
          'providerId': providerId,
        if (metadataSources != null && metadataSources.isNotEmpty)
          'metadataSources': metadataSources
              .map((BookOrbitMetadataSource source) => source.toJson())
              .toList(),
        if (note != null && note.isNotEmpty) 'note': note,
        'ebook': <String, dynamic>{
          if (ebookFormats != null && ebookFormats.isNotEmpty)
            'preferredFormats': ebookFormats,
          if (targetLibraryId != null) 'targetLibraryId': targetLibraryId,
        },
        'audiobook': <String, dynamic>{
          if (audiobookFormats != null && audiobookFormats.isNotEmpty)
            'preferredFormats': audiobookFormats,
          if (targetLibraryId != null) 'targetLibraryId': targetLibraryId,
        },
      },
    );
    final List<BookOrbitRequest> created = _parsePairResponse(response.data);
    // The sheet reports success from this list, so an empty or shapeless
    // answer is a portal page, not a filed request.
    if (created.isEmpty || created.any((BookOrbitRequest r) => r.id.isEmpty)) {
      throw _unexpectedAnswer(response);
    }
    return created;
  }

  /// The pair endpoint answers with one request per medium: the server
  /// nests each half as `{ebook: {request, subscribed}, audiobook: {...}}`.
  /// Bare lists and `{items}`/`{requests}` envelopes are tolerated too, so
  /// a server shape change cannot crash the sheet that filed the pair.
  static List<BookOrbitRequest> _parsePairResponse(Object? data) {
    final List<Object?> rows = <Object?>[];
    if (data is Map) {
      for (final Object? half in <Object?>[data['ebook'], data['audiobook']]) {
        if (half is Map) {
          rows.add(half['request'] is Map ? half['request'] : half);
        }
      }
      if (rows.isEmpty) {
        final Object? listed =
            data['items'] ?? data['requests'] ?? data['results'];
        if (listed is List) {
          rows.addAll(listed);
        }
      }
      if (rows.isEmpty && data['id'] != null) {
        rows.add(data);
      }
    } else if (data is List) {
      rows.addAll(data);
    }
    return <BookOrbitRequest>[
      for (final Object? row in rows)
        if (row is Map) BookOrbitRequest.fromJson(_map(row)),
    ];
  }

  /// Cancels a request that has not finished yet.
  Future<void> cancelRequest(String requestId) async {
    await _dio.post<dynamic>('api/v1/book-requests/$requestId/cancel');
  }

  // ---------------------------------------------------------- web handoff

  /// The web UI's requests page: approvals, decisions, and the rest of
  /// request management that does not live in the app.
  String webRequestsUrl() => '${_webBase()}/requests';

  /// One request's page in the web UI - where an admin approves it and
  /// where the engine's own status reasons are explained.
  String webRequestUrl(String requestId) => '${_webBase()}/requests/$requestId';

  /// The release picker for one request. Atrium deliberately does not
  /// rebuild it: the web client owns release selection.
  String webReleasesUrl(String requestId) =>
      '${_webBase()}/requests/$requestId/releases';

  /// A book's detail page in the web UI - the browser-side counterpart of
  /// the app's own book screen.
  String webBookUrl(int bookId) => '${_webBase()}/book/$bookId';

  String _webBase() {
    final String base = _dio.options.baseUrl;
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  // ---------------------------------------------------------------- cover

  /// The cover image URL for a book.
  ///
  /// Covers refuse query-parameter auth, so this URL only renders through
  /// [AtriumNetworkImage], which carries the session's Bearer header (see
  /// [BookOrbitSessionInterceptor]). [coverVersion] busts the disk cache
  /// when the cover changes.
  String coverUrl(int bookId, {String? coverVersion}) {
    final String base = _dio.options.baseUrl;
    final String normalized =
        base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    // The route's query DTO whitelists exactly medium/strict/size/t and the
    // server runs forbidNonWhitelisted, so any other parameter is a 400.
    // `t` is the version string: sending it flips the response to
    // immutable caching, and a replaced cover (new version) becomes a new
    // URL - which is what busts the on-disk cache.
    final String version = (coverVersion == null || coverVersion.isEmpty)
        ? ''
        : '?t=${Uri.encodeComponent(coverVersion)}';
    return '$normalized/api/v1/books/$bookId/cover$version';
  }

  /// The book's row thumbnail — the shape BookOrbit's own web client uses
  /// for request rows. [medium] ('ebook' or 'audio') is a preference: the
  /// server serves the best cover it has when the preferred medium is
  /// missing. Same auth as the cover route.
  String thumbnailUrl(int bookId, {String? medium}) {
    final String base = _dio.options.baseUrl;
    final String normalized =
        base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final String query = (medium == null || medium.isEmpty)
        ? ''
        : '?medium=${Uri.encodeComponent(medium)}';
    return '$normalized/api/v1/books/$bookId/thumbnail$query';
  }

  /// A 200 that is not a BookOrbit record - a forward-auth portal's page,
  /// usually. Reported as the failure it is instead of an empty success.
  static DioException _unexpectedAnswer(Response<dynamic> response) =>
      DioException(
        requestOptions: response.requestOptions,
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: response.requestOptions,
          statusCode: response.statusCode,
          data: <String, String>{
            'message': 'BookOrbit answered with something that is not a '
                'BookOrbit record.',
          },
        ),
      );

  static Map<String, dynamic> _map(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return data.cast<String, dynamic>();
    return <String, dynamic>{};
  }
}
