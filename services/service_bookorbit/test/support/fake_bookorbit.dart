import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';

/// A BookOrbit that answers from a table instead of a network.
///
/// Unlike the Subsonic fake, BookOrbit speaks plain REST, so answers are
/// keyed by `METHOD path` ('GET api/v1/libraries'). A login endpoint hands
/// out a token, and every other route demands it as a Bearer header: a
/// request without one, or with a stale one, gets a 401, which is exactly
/// what the session interceptor must survive.
class FakeBookOrbit implements HttpClientAdapter {
  FakeBookOrbit({this.token = 'test-token', this.loginRateLimited = false});

  /// The token the login endpoint hands out. Changing it mid-test simulates
  /// a server-side eviction: the old one then draws a 401.
  String token;

  /// How many logins the server has seen.
  int loginCount = 0;

  /// Set to make the login endpoint refuse, as a wrong password would.
  bool refuseLogin = false;

  /// Set to make the login endpoint answer 429, as its limiter would.
  bool loginRateLimited = false;

  /// The refresh credential the login endpoint hands out; null means the
  /// server sent none (as an older instance, or a web-kind login, would).
  String? refreshToken;

  /// How many refreshes the server has seen.
  int refreshCount = 0;

  /// Set to make the refresh endpoint refuse, as a revoked credential would.
  bool refuseRefresh = false;

  /// Routes that answer with a raw stream instead of a registered body -
  /// a silent endpoint, for the timeout paths.
  final Map<String, Stream<Uint8List>> _streams = <String, Stream<Uint8List>>{};

  /// Completes when the framework cancels a request, as the adapter's
  /// cancel future fires.
  final Completer<void> cancelled = Completer<void>();

  /// Keys ('METHOD path') that answer 500 whatever their registered body
  /// says: a server outage mid-test, for the failure paths.
  final Set<String> failing = <String>{};

  /// Requests in the order they arrived, as 'METHOD path'.
  final List<String> calls = <String>[];

  /// The query parameters of the last request per 'METHOD path', so a GET
  /// route's wire contract (page, size, ...) can be pinned, not just hit.
  final Map<String, Map<String, String>> lastQuery =
      <String, Map<String, String>>{};

  /// The body of the last request per 'METHOD path'.
  final Map<String, Map<String, dynamic>> lastBody =
      <String, Map<String, dynamic>>{};

  final Map<String, Object> _answers = <String, Object>{};

  void on(String method, String path, Object body) =>
      _answers['$method $path'] = body;

  void onStream(String method, String path, Stream<Uint8List> stream) =>
      _streams['$method $path'] = stream;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    // uri.path carries a leading slash; the registered keys do not.
    final String rawPath = options.uri.path;
    final String path =
        rawPath.startsWith('/') ? rawPath.substring(1) : rawPath;
    final String key = '${options.method} $path';
    calls.add(key);
    lastQuery[key] = options.queryParameters.map<String, String>(
      (String k, Object? v) => MapEntry(k, '$v'),
    );
    unawaited(
      cancelFuture?.then((_) {
        if (!cancelled.isCompleted) {
          cancelled.complete();
        }
      }),
    );
    if (requestStream != null) {
      final List<int> bytes = <int>[];
      await for (final Uint8List chunk in requestStream) {
        bytes.addAll(chunk);
      }
      if (bytes.isNotEmpty) {
        try {
          final Object? decoded = jsonDecode(utf8.decode(bytes));
          if (decoded is Map<String, dynamic>) {
            lastBody[key] = decoded;
          }
        } on FormatException {
          // Not JSON; the test does not care.
        }
      }
    }

    if (path == 'api/v1/auth/login') {
      loginCount++;
      if (loginRateLimited) {
        return _json(429, <String, dynamic>{
          'statusCode': 429,
          'message': 'Too Many Requests',
        });
      }
      if (refuseLogin) {
        // No message body: the interceptor then supplies its own wording.
        return _json(401, <String, dynamic>{'statusCode': 401});
      }
      return _json(200, <String, dynamic>{
        'accessToken': token,
        if (refreshToken != null) 'refreshToken': refreshToken,
      });
    }

    // The refresh route is public and carries its credential in the body,
    // not the header: a rotated access token must not block it.
    if (path == 'api/v1/auth/refresh') {
      refreshCount++;
      final Object? sent = lastBody[key]?['refreshToken'];
      if (refuseRefresh || refreshToken == null || sent != refreshToken) {
        return _json(401, <String, dynamic>{
          'statusCode': 401,
          'message': 'Unauthorized',
        });
      }
      // The credential rotates, and so does the access token.
      token = 'jwt-re...ount';
      refreshToken = 'jwt-refresh-rotated';
      return _json(200, <String, dynamic>{
        'accessToken': token,
        'refreshToken': refreshToken,
      });
    }

    // Every other route wants the current token.
    final String? header = options.headers['Authorization'] as String?;
    if (header != 'Bearer $token') {
      return _json(401, <String, dynamic>{
        'statusCode': 401,
        'message': 'Unauthorized',
      });
    }

    if (failing.contains(key)) {
      return _json(500, <String, dynamic>{
        'statusCode': 500,
        'message': 'Internal Server Error',
      });
    }

    final Stream<Uint8List>? stream = _streams[key];
    if (stream != null) {
      return ResponseBody(
        stream,
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['text/event-stream'],
        },
      );
    }

    final Object? answer = _answers[key];
    if (answer == null) {
      return _json(404, <String, dynamic>{
        'statusCode': 404,
        'message': 'Cannot $key',
      });
    }
    return _json(200, answer);
  }

  ResponseBody _json(int status, Object body) => ResponseBody.fromString(
        // A String answer is returned raw: the SSE search stream is
        // text/event-stream, not a JSON document.
        body is String ? body : jsonEncode(body),
        status,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );

  @override
  void close({bool force = false}) {}
}

Dio fakeBookOrbitDio(FakeBookOrbit fake) =>
    Dio(BaseOptions(baseUrl: 'http://bookorbit.test/'))
      ..httpClientAdapter = fake;

const Instance bookorbitTestInstance = Instance(
  id: 'bookorbit-1',
  name: 'BookOrbit',
  kind: ServiceKind.bookorbit,
  localUrl: 'http://bookorbit.test',
  externalUrl: '',
  urlMode: UrlMode.forceLocal,
  auth: InstanceAuth.userPass(username: 'demo', password: 'demo'),
);

/// A library list as `GET api/v1/libraries` answers it.
Map<String, dynamic> librariesJson() => <String, dynamic>{
      'items': <Map<String, dynamic>>[
        <String, dynamic>{'id': 6, 'name': 'Audio and Books', 'bookCount': 10},
        <String, dynamic>{'id': 7, 'name': 'Comics', 'bookCount': 2},
      ],
    };

/// A collection list as `GET api/v1/collections` answers it: a plain array
/// of bookshelves (the server sends it unenveloped).
List<Map<String, dynamic>> collectionsJson() => <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 1,
        'name': 'Reading now',
        'icon': 'book-open',
        'description': 'In progress',
        'isPublic': false,
        'isOwner': true,
        'displayOrder': 0,
        'bookCount': 2,
      },
      <String, dynamic>{
        'id': 2,
        'name': 'Favorites',
        'icon': 'star',
        'description': null,
        'isPublic': true,
        'isOwner': true,
        'displayOrder': 1,
        'bookCount': 1,
      },
    ];

/// One query page as `POST api/v1/books/query` answers it (with a 201).
Map<String, dynamic> booksQueryJson({
  required List<Map<String, dynamic>> items,
  int total = 1,
}) =>
    <String, dynamic>{'items': items, 'total': total};

Map<String, dynamic> bookJson({
  int id = 10085,
  String title = '11/22/63',
  List<String> authors = const <String>['Stephen King'],
}) =>
    <String, dynamic>{
      'id': id,
      'title': title,
      'authors': authors,
      'status': 'present',
      'libraryId': 6,
      'hasCover': false,
      'coverVersion': '',
    };

/// A request list as `GET api/v1/book-requests` answers it.
Map<String, dynamic> requestsJson() => <String, dynamic>{
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 424,
          'title': "Break 'em Up",
          'mediaKind': 'ebook',
          'status': 'approved',
          'authors': <String>['Zephyr Teachout'],
          'targetLibraryId': 6,
          'targetLibraryName': 'Audio and Books',
          'createdAt': '2026-12-01T10:00:00.000Z',
        },
      ],
      'total': 1,
    };

/// One request item as the list answers it, with room for the status
/// fields the card shows (reason, progress, release, indexer).
Map<String, dynamic> requestJson({
  int id = 424,
  String title = "Break 'em Up",
  String mediaKind = 'ebook',
  String status = 'approved',
  Map<String, dynamic> extra = const <String, dynamic>{},
}) =>
    <String, dynamic>{
      'id': id,
      'title': title,
      'mediaKind': mediaKind,
      'status': status,
      'authors': <String>['Zephyr Teachout'],
      'targetLibraryId': 6,
      'targetLibraryName': 'Audio and Books',
      'createdAt': '2026-12-01T10:00:00.000Z',
      ...extra,
    };

Map<String, dynamic> requestSummaryJson() => <String, dynamic>{
      'pending': 0,
      'active': 6,
      'mine': 6,
      'mineTotal': 317,
      'allTotal': 317,
    };
