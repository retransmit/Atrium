import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_seerr/service_seerr.dart';

/// Answers `settings/public` with [body] and [status], recording the paths.
class _Seerr implements HttpClientAdapter {
  _Seerr(this.body, {this.status = 200});

  final Object body;
  final int status;
  final List<String> paths = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.uri.path);
    return ResponseBody.fromBytes(
      utf8.encode(body is String ? body as String : jsonEncode(body)),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Accepts the request and never answers it.
class _Stalled implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      Completer<ResponseBody>().future;

  @override
  void close({bool force = false}) {}
}

Dio _dio(_Seerr seerr) =>
    Dio(BaseOptions(baseUrl: 'https://seerr.example.test/'))..httpClientAdapter = seerr;

const String _poster = '/ggFHVNu6YYI5L9pCfOacjizRGt.jpg';

void main() {
  test('with image caching on, posters come from Seerr\'s image proxy', () {
    final SeerrApi api = SeerrApi(_dio(_Seerr(<String, dynamic>{})));
    expect(
      api.imageUrl(_poster, size: 'w500'),
      'https://seerr.example.test/imageproxy/tmdb/t/p/w500$_poster',
    );
  });

  test('with image caching off, posters come straight from TMDB', () {
    final SeerrApi api = SeerrApi(_dio(_Seerr(<String, dynamic>{})), cacheImages: false);
    expect(
      api.imageUrl(_poster, size: 'w500'),
      'https://image.tmdb.org/t/p/w500$_poster',
    );
    expect(api.imageUrl('ggFHVNu6YYI5L9pCfOacjizRGt.jpg'), 'https://image.tmdb.org/t/p/w342$_poster');
  });

  test('connect reads cacheImages off from the public settings', () async {
    final _Seerr seerr = _Seerr(<String, dynamic>{'cacheImages': false, 'initialized': true});
    final SeerrApi api = await SeerrApi.connect(_dio(seerr));
    expect(seerr.paths.single, '/api/v1/settings/public');
    expect(api.imageUrl(_poster), startsWith('https://image.tmdb.org/'));
  });

  test('connect keeps the image proxy when caching is on', () async {
    final SeerrApi api =
        await SeerrApi.connect(_dio(_Seerr(<String, dynamic>{'cacheImages': true})));
    expect(api.imageUrl(_poster), startsWith('https://seerr.example.test/imageproxy/'));
  });

  test('connect keeps the image proxy when the settings cannot be read', () async {
    final SeerrApi api = await SeerrApi.connect(_dio(_Seerr('Bad Gateway', status: 502)));
    expect(api.imageUrl(_poster), startsWith('https://seerr.example.test/imageproxy/'));
  });

  test('connect keeps the image proxy when the flag is missing', () async {
    final SeerrApi api =
        await SeerrApi.connect(_dio(_Seerr(<String, dynamic>{'initialized': true})));
    expect(api.imageUrl(_poster), startsWith('https://seerr.example.test/imageproxy/'));
  });

  test('connect gives up on a stalled settings read and keeps the proxy', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://seerr.example.test/'))
      ..httpClientAdapter = _Stalled();
    final SeerrApi api = await SeerrApi.connect(dio, probeTimeout: const Duration(milliseconds: 50))
        .timeout(const Duration(seconds: 2));
    expect(api.imageUrl(_poster), startsWith('https://seerr.example.test/imageproxy/'));
  });
}
