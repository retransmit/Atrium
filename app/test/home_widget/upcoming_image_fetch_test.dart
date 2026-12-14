import 'dart:typed_data';

import 'package:atrium/src/home_widget/upcoming_load.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records the requests a client makes and answers each with an image.
class _Recorder implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];

  /// Where a URL redirects to; anything else answers with an image.
  final Map<String, String> redirects = <String, String>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String? to = redirects[options.uri.toString()];
    if (to != null) {
      return ResponseBody.fromBytes(<int>[], 302, headers: <String, List<String>>{
        'location': <String>[to],
      });
    }
    return ResponseBody.fromBytes(<int>[1, 2, 3], 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Recorder ownAdapter;
  late _Recorder bareAdapter;
  late Dio own;
  late Dio bare;

  setUp(() {
    ownAdapter = _Recorder();
    bareAdapter = _Recorder();
    own = Dio(BaseOptions(
      baseUrl: 'https://lidarr.home.test:8686/',
      headers: <String, String>{'X-Api-Key': 'secret'},
    ))
      ..httpClientAdapter = ownAdapter;
    bare = Dio()..httpClientAdapter = bareAdapter;
  });

  test('art on the instance goes through its own client', () async {
    final Uint8List? bytes = await fetchUpcomingArtwork(
      'https://lidarr.home.test:8686/api/v1/mediacover/albums/3/cover.jpg',
      own: own,
      bare: bare,
    );
    expect(bytes, <int>[1, 2, 3]);
    expect(ownAdapter.requests, hasLength(1));
    expect(bareAdapter.requests, isEmpty);
  });

  test('art from anywhere else never gets the key or headers', () async {
    for (final String url in <String>[
      'https://imagecache.lidarr.audio/v1/caa/abc/250.jpg',
      'http://lidarr.home.test:8686/api/v1/mediacover/1.jpg',
      'https://lidarr.home.test:9999/cover.jpg',
    ]) {
      await fetchUpcomingArtwork(url, own: own, bare: bare);
    }
    expect(ownAdapter.requests, isEmpty);
    expect(bareAdapter.requests, hasLength(3));
    for (final RequestOptions r in bareAdapter.requests) {
      expect(r.headers.keys.map((String k) => k.toLowerCase()),
          isNot(contains('x-api-key')));
    }
  });

  test('a redirect off the server is followed without the key', () async {
    const String start =
        'https://lidarr.home.test:8686/api/v1/mediacover/albums/3/cover.jpg';
    const String away = 'https://cdn.example.test/cover.jpg';
    ownAdapter.redirects[start] = away;
    final Uint8List? bytes =
        await fetchUpcomingArtwork(start, own: own, bare: bare);
    expect(bytes, <int>[1, 2, 3]);
    expect(ownAdapter.requests.map((RequestOptions r) => r.uri.toString()),
        <String>[start]);
    expect(bareAdapter.requests.map((RequestOptions r) => r.uri.toString()),
        <String>[away]);
  });

  test('a redirect loop gives up', () async {
    const String a = 'https://lidarr.home.test:8686/a.jpg';
    const String b = 'https://lidarr.home.test:8686/b.jpg';
    ownAdapter.redirects[a] = b;
    ownAdapter.redirects[b] = a;
    expect(await fetchUpcomingArtwork(a, own: own, bare: bare), isNull);
    expect(ownAdapter.requests.length, lessThanOrEqualTo(6));
  });

  test('the bare client gives up on a server that never answers', () {
    final Dio d = upcomingBareDio();
    expect(d.options.connectTimeout, isNotNull);
    expect(d.options.receiveTimeout, isNotNull);
  });
}
