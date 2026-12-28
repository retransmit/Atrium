import 'dart:convert';
import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_navidrome/service_navidrome.dart';

const String _artistMbid = '0aad6b52-fd93-4ea4-9c5d-1f66e1bc9f0a';
const String _albumMbid = '3bb25161-4c97-3d8e-a092-1a9a6d4915ef';

/// A key-only Aurral instance: no Subsonic u/p pair at all, because the
/// album, artist, track, request and monitoring views are driven by the
/// API credential alone. The credential value is a generic literal - the
/// fake adapter below reads no auth - what matters is the empty u/p pair
/// beside it.
const Instance _aurralInstance = Instance(
  id: 'aurral-native-test',
  kind: ServiceKind.aurral,
  name: 'Aurral Native Test',
  localUrl: 'http://aurral.test:3301',
  externalUrl: 'https://aurral.example',
  urlMode: UrlMode.forceLocal,
  auth: InstanceAuth.userPass(
    username: '',
    password: '',
    apiKey: 'test-material',
  ),
);

/// A plain-JSON stand-in for Aurral's `/api` surface that answers only the
/// routes [routes] names. Native routes answer real JSON with real status
/// codes - no Subsonic envelope anywhere.
class _NativeAdapter implements HttpClientAdapter {
  _NativeAdapter(this.routes);

  final Map<String, Object?> routes;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final Object? body = routes[options.uri.path];
    if (body == null) {
      return ResponseBody.fromString(
        '{}',
        404,
        headers: <String, List<String>>{
          'content-type': <String>['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: <String, List<String>>{
        'content-type': <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

AurralLibraryClient _clientFor(_NativeAdapter adapter) {
  // The production DioFactory gives every base URL a trailing slash so
  // relative paths join onto it (see self_path.dart); the fake mirrors that
  // or dio concatenates the host and the first path segment.
  final Dio dio = Dio(BaseOptions(baseUrl: 'http://aurral.test:3301/'));
  dio.httpClientAdapter = adapter;
  return AurralLibraryClient(
    instance: _aurralInstance,
    dio: dio,
    apiKey: 'test-material',
  );
}

void main() {
  group('the native adapter keeps a key-only instance whole', () {
    test('artistDetail carries the wire mbid as the monitoring handle',
        () async {
      final _NativeAdapter adapter = _NativeAdapter(const <String, Object?>{
        '/api/library/artists/$_artistMbid': <String, Object?>{
          'mbid': _artistMbid,
          'name': 'John Mellencamp',
          'statistics': <String, Object?>{'albumCount': 12},
          // No numeric `id`: the album walk is skipped and the fake stays
          // on one route.
        },
      });
      final NavidromeArtistDetail detail =
          await _clientFor(adapter).artistDetail(_artistMbid);
      expect(detail.artist.name, 'John Mellencamp');
      expect(detail.artist.id, _artistMbid);
      // The gate the monitoring control renders behind reads exactly this.
      expect(detail.info?.musicBrainzId, _artistMbid);
    });

    test('albumDetail carries the artistMbid from the detail route', () async {
      final _NativeAdapter adapter = _NativeAdapter(const <String, Object?>{
        '/api/library/': <String, Object?>{
          'items': <Object?>[
            <String, Object?>{
              'id': 567867,
              'title': 'A Biography',
              'albumArtist': 'John Mellencamp',
              'artistId': 39965,
              'trackCount': 10,
              'releaseDate': '1989-06-26',
              'userFavorite': false,
            },
          ],
        },
        '/api/library/albums/567867': <String, Object?>{
          'id': 567867,
          'name': 'A Biography',
          'artistId': 39965,
          'artistMbid': _albumMbid,
        },
        '/api/library/tracks': <Object?>[],
      });
      final NavidromeAlbumDetail detail =
          await _clientFor(adapter).albumDetail('567867');
      // The list route's numeric artist id cannot resolve an artist on the
      // native surface; the detail route's MBID replaces it, so the album
      // screen's artist watch, its navigation and the monitoring gate all
      // work from one handle.
      expect(detail.album.id, '567867');
      expect(detail.album.name, 'A Biography');
      expect(detail.album.artistId, _albumMbid);
      expect(detail.songs, isEmpty);
      expect(
        adapter.requests.any(
          (RequestOptions r) => r.uri.path == '/api/library/albums/567867',
        ),
        isTrue,
      );
    });

    test('an album whose detail route omits artistMbid keeps its listing',
        () async {
      final _NativeAdapter adapter = _NativeAdapter(const <String, Object?>{
        '/api/library/': <String, Object?>{
          'items': <Object?>[
            <String, Object?>{
              'id': 42,
              'title': 'No Artist Handle',
              'artistId': 7,
            },
          ],
        },
        '/api/library/albums/42': <String, Object?>{'id': 42},
        '/api/library/tracks': <Object?>[],
      });
      final NavidromeAlbumDetail detail =
          await _clientFor(adapter).albumDetail('42');
      expect(detail.album.artistId, '7');
    });
  });

  group('queue parsing', () {
    test('an item parses the library album handle for its cover', () {
      final AurralRequestItem item = AurralRequestItem.fromJson(
        const <String, dynamic>{
          'id': '9001',
          'title': 'Queued Born Reckless',
          'libraryAlbumId': 567867,
        },
      );
      expect(item.libraryAlbumId, '567867');
    });

    test('an item without the handle degrades to null', () {
      final AurralRequestItem item = AurralRequestItem.fromJson(
        const <String, dynamic>{'id': '9002', 'albumId': null},
      );
      expect(item.libraryAlbumId, isNull);
    });

    test('a finished item parses its completion stamp', () {
      final AurralRequestItem item = AurralRequestItem.fromJson(
        const <String, dynamic>{
          'id': '9003',
          'status': 'completed',
          'completedAt': '2026-12-28T00:59:02.807Z',
        },
      );
      expect(item.completedAt, DateTime.utc(2026, 12, 28, 0, 59, 2, 807));
    });
  });

  group('aurralCoverUrl', () {
    test('builds the native cover route against the local base', () {
      expect(
        aurralCoverUrl(_aurralInstance, 'albums', '567867'),
        'http://aurral.test:3301/api/library/albums/567867/cover',
      );
    });

    test('maps the artist kind onto the artists segment', () {
      expect(
        aurralCoverUrl(_aurralInstance, 'artist', _artistMbid),
        'http://aurral.test:3301/api/library/artists/$_artistMbid/cover',
      );
    });

    test('uses the external base when there is no local one', () {
      const Instance external = Instance(
        id: 'aurral-external',
        kind: ServiceKind.aurral,
        name: 'External Only',
        localUrl: '',
        externalUrl: 'https://aurral.example/',
        urlMode: UrlMode.forceLocal,
        auth: InstanceAuth.userPass(username: '', password: ''),
      );
      expect(
        aurralCoverUrl(external, 'albums', '42'),
        'https://aurral.example/api/library/albums/42/cover',
      );
    });

    test('an empty id or base yields no URL', () {
      const Instance nowhere = Instance(
        id: 'aurral-nowhere',
        kind: ServiceKind.aurral,
        name: 'Nowhere',
        localUrl: '',
        externalUrl: '',
        urlMode: UrlMode.forceLocal,
        auth: InstanceAuth.userPass(username: '', password: ''),
      );
      expect(aurralCoverUrl(_aurralInstance, 'albums', '   '), isNull);
      expect(aurralCoverUrl(nowhere, 'albums', '42'), isNull);
    });
  });
}
