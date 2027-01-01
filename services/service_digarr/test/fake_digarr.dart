import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// One item as `GET recommendations` sends it.
Map<String, dynamic> recommendation(
  int id, {
  String? name,
  double score = 0.5,
  String kind = 'artist',
  String? albumTitle,
  String? albumId = 'bbbbbbbb-0000-4000-8000-000000000001',
  List<Object?>? genres,
  String? imageUrl,
}) =>
    <String, dynamic>{
      'id': id,
      'score': score,
      'kind': kind,
      'recommendedReleaseGroupId': kind == 'album' ? albumId : null,
      'recommendedReleaseGroupTitle': albumTitle,
      'artist': <String, dynamic>{
        'name': name ?? 'Artist $id',
        'genres': genres,
        'imageUrl': imageUrl,
      },
    };

/// Answers a [Dio] from a function and keeps what was asked.
class FakeDigarr implements HttpClientAdapter {
  FakeDigarr(this.answer);

  final FutureOr<(int, Object?)> Function(RequestOptions request) answer;
  final List<RequestOptions> requests = <RequestOptions>[];

  Dio get dio => Dio(BaseOptions(baseUrl: 'http://digarr.test/'))
    ..httpClientAdapter = this;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (int status, Object? body) = await answer(options);
    return ResponseBody.fromString(
      body is String ? body : jsonEncode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[
          if (body is String)
            'text/html'
          else if (status >= 400)
            'application/problem+json'
          else
            Headers.jsonContentType,
        ],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// A Digarr with a list of pending recommendations and a scan.
class FakeDigarrServer extends FakeDigarr {
  FakeDigarrServer(this.pending) : super((RequestOptions _) => (500, null));

  List<Map<String, dynamic>> pending;
  bool scanning = false;

  /// What an approval answers, by recommendation. Anything else is added.
  final Map<int, (int, Map<String, dynamic>)> approvals =
      <int, (int, Map<String, dynamic>)>{};

  /// When set, decisions wait for it before they answer.
  Completer<void>? hold;

  /// The total a page claims, when it is not the number pending.
  int? total;

  /// Runs once a page is made up and before it is sent, so what it changes
  /// is missing from that page.
  Future<void> Function()? beforePage;

  @override
  FutureOr<(int, Object?)> Function(RequestOptions request) get answer =>
      _answer;

  Future<(int, Object?)> _answer(RequestOptions request) async {
    final String path = request.uri.path;
    if (path.endsWith('/pipeline/status')) {
      return (200, <String, dynamic>{'running': scanning});
    }
    if (path.endsWith('/pipeline/run')) {
      scanning = true;
      return (202, <String, dynamic>{'status': 'started'});
    }
    if (request.method == 'PATCH') {
      await hold?.future;
      final int id = int.parse(request.uri.pathSegments.last);
      final (int, Map<String, dynamic>) reply = approvals[id] ??
          (
            200,
            <String, dynamic>{
              'status': 'added_to_lidarr',
              'targetActions': <String, dynamic>{'lidarr-1': 'added'},
            },
          );
      if (reply.$1 < 400) {
        pending = <Map<String, dynamic>>[
          for (final Map<String, dynamic> item in pending)
            if (item['id'] != id) item,
        ];
      }
      return reply;
    }
    final int limit = int.parse(request.uri.queryParameters['limit']!);
    final int offset = int.parse(request.uri.queryParameters['offset']!);
    final Map<String, dynamic> page = <String, dynamic>{
      'items': pending.skip(offset).take(limit).toList(),
      'total': total ?? pending.length,
    };
    await beforePage?.call();
    return (200, page);
  }
}
