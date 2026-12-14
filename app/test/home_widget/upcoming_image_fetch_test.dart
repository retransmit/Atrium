import 'dart:typed_data';

import 'package:atrium/src/home_widget/upcoming_load.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records the requests a client makes and answers each with an image.
class _Recorder implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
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
}
