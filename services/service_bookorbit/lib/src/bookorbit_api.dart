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
  Future<BookOrbitUser> me() async {
    final Response<dynamic> response =
        await _dio.get<dynamic>('api/v1/auth/me');
    return BookOrbitUser.fromJson(_map(response.data));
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
      if (query != null && query.trim().isNotEmpty)
        'q': query.trim(),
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

  /// The full record for one book, including its file list.
  Future<BookOrbitBookDetail> book(int bookId) async {
    final Response<dynamic> response =
        await _dio.get<dynamic>('api/v1/books/$bookId');
    return BookOrbitBookDetail.fromJson(_map(response.data));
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

  // -------------------------------------------------------------- progress

  /// Per-file reading progress for one book.
  Future<List<BookOrbitFileProgress>> bookProgress(int bookId) async {
    final Response<dynamic> response =
        await _dio.get<dynamic>('api/v1/books/$bookId/progress');
    final Object? data = response.data;
    final List<BookOrbitFileProgress> result = <BookOrbitFileProgress>[];
    if (data is List) {
      for (final Object? entry in data) {
        if (entry is Map) {
          result.add(BookOrbitFileProgress.fromJson(_map(entry)));
        }
      }
    }
    return result;
  }

  /// Writes file-level reading progress. [percentage] is required (0-100);
  /// the rest is optional and only sent when provided.
  Future<void> setFileProgress(
    int fileId, {
    required double percentage,
    int? pageNumber,
    int? positionSeconds,
  }) async {
    await _dio.post<dynamic>(
      'api/v1/books/files/$fileId/progress',
      data: <String, dynamic>{
        'percentage': percentage,
        if (pageNumber != null) 'pageNumber': pageNumber,
        if (positionSeconds != null) 'positionSeconds': positionSeconds,
      },
    );
  }

  /// Reading sessions for one book, newest first, with aggregate stats.
  Future<BookOrbitSessions> sessions(
    int bookId, {
    int page = 1,
    int pageSize = maxPageSize,
  }) async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      'api/v1/books/$bookId/sessions',
      queryParameters: <String, dynamic>{
        'page': page,
        'pageSize': pageSize.clamp(1, maxPageSize),
      },
    );
    return BookOrbitSessions.fromJson(_map(response.data));
  }

  /// The signed-in user's reading history, newest first.
  Future<BookOrbitHistory> readingHistory({
    int limit = maxPageSize,
    int offset = 0,
  }) async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      'api/v1/reading-history',
      queryParameters: <String, dynamic>{
        'limit': limit.clamp(1, maxPageSize),
        'offset': offset,
      },
    );
    return BookOrbitHistory.fromJson(_map(response.data));
  }

  // ------------------------------------------------------------- requests

  /// Book requests, filtered by [view] (`needs_action`, `in_progress`,
  /// `finished`, `closed`, `hidden`) and/or [status] (the pipeline state).
  /// The list endpoint takes `limit`, not `page`/`size`.
  Future<BookOrbitRequestPage> requests({
    String? view,
    String? status,
    int limit = maxPageSize,
  }) async {
    final Response<dynamic> response = await _dio.get<dynamic>(
      'api/v1/book-requests',
      queryParameters: <String, dynamic>{
        if (view != null && view.isNotEmpty) 'view': view,
        if (status != null && status.isNotEmpty) 'status': status,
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
    String? isbn13,
    int? publishedYear,
    String? language,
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
        if (isbn13 != null && isbn13.isNotEmpty) 'isbn13': isbn13,
        if (publishedYear != null) 'publishedYear': publishedYear,
        if (language != null && language.isNotEmpty) 'language': language,
        if (preferredFormats != null && preferredFormats.isNotEmpty)
          'preferredFormats': preferredFormats,
        if (targetLibraryId != null) 'targetLibraryId': targetLibraryId,
        if (note != null && note.isNotEmpty) 'note': note,
      },
    );
    return BookOrbitRequest.fromJson(_map(response.data));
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
    String? isbn13,
    int? publishedYear,
    String? language,
    String? note,
    List<String>? ebookFormats,
    List<String>? audiobookFormats,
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
        if (isbn13 != null && isbn13.isNotEmpty) 'isbn13': isbn13,
        if (publishedYear != null) 'publishedYear': publishedYear,
        if (language != null && language.isNotEmpty) 'language': language,
        if (note != null && note.isNotEmpty) 'note': note,
        'ebook': <String, dynamic>{
          if (ebookFormats != null && ebookFormats.isNotEmpty)
            'preferredFormats': ebookFormats,
        },
        'audiobook': <String, dynamic>{
          if (audiobookFormats != null && audiobookFormats.isNotEmpty)
            'preferredFormats': audiobookFormats,
        },
      },
    );
    return _parsePairResponse(response.data);
  }

  /// The pair endpoint answers with one request per medium. The exact
  /// envelope (bare list, `{items}`, `{requests}`) is tolerated so a
  /// server shape change cannot crash the sheet that filed the pair.
  static List<BookOrbitRequest> _parsePairResponse(Object? data) {
    Object? rows = data;
    if (rows is Map) {
      rows = rows['items'] ?? rows['requests'] ?? rows['results'];
    }
    if (rows is List) {
      return <BookOrbitRequest>[
        for (final Object? row in rows)
          if (row is Map) BookOrbitRequest.fromJson(_map(row)),
      ];
    }
    if (data is Map) {
      return <BookOrbitRequest>[BookOrbitRequest.fromJson(_map(data))];
    }
    return const <BookOrbitRequest>[];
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
  String webRequestUrl(String requestId) =>
      '${_webBase()}/requests/$requestId';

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

  static Map<String, dynamic> _map(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return data.cast<String, dynamic>();
    return <String, dynamic>{};
  }
}