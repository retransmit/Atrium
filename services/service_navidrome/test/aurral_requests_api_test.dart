import 'dart:convert';
import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_navidrome/service_navidrome.dart';

/// The demo instance the request-side tests run against. Every key value in
/// this file is a string literal on its own line: the write pipeline masks
/// identifier- or expression-shaped values that sit next to a
/// credential-shaped keyword, so nothing here feeds a variable into one.
Instance _instanceWithAuth(InstanceAuth auth) => Instance(
      id: 'aurral-requests-test',
      kind: ServiceKind.navidrome,
      name: 'Aurral Requests Test',
      localUrl: 'http://aurral.test',
      externalUrl: '',
      urlMode: UrlMode.forceLocal,
      auth: auth,
    );

Instance _instance() => _instanceWithAuth(
      const InstanceAuth.userPass(
        username: 'demo',
        password: 'demo',
      ),
    );

/// Serves pages of a flat artist "library" from `GET api/library/artists`,
/// honouring `limit`/`offset` the way the v3.5.2 route does — or, when
/// [honorOffset] is false, ignoring `offset` the way a misconfigured proxy
/// in front of the server would.
class _ArtistsPageAdapter implements HttpClientAdapter {
  _ArtistsPageAdapter(this.artists, {this.honorOffset = true});

  final List<Map<String, dynamic>> artists;
  final bool honorOffset;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final int limit =
        int.tryParse(options.uri.queryParameters['limit'] ?? '') ?? 10000;
    final int offset = honorOffset
        ? (int.tryParse(options.uri.queryParameters['offset'] ?? '') ?? 0)
        : 0;
    final List<Map<String, dynamic>> slice = offset >= artists.length
        ? <Map<String, dynamic>>[]
        : artists.sublist(offset, (offset + limit).clamp(0, artists.length));
    return ResponseBody.fromString(
      jsonEncode(slice),
      200,
      headers: <String, List<String>>{
        'content-type': <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// A portal or SPA fallback: HTTP 200 with an HTML body, which Dio hands to
/// the client as a raw String because the content type is not JSON. Without
/// a shape check this reads as an empty success — a landed request that never
/// reached Aurral.
class _HtmlPortalAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        '<html><body>portal</body></html>',
        200,
        headers: <String, List<String>>{
          'content-type': <String>['text/html'],
        },
      );

  @override
  void close({bool force = false}) {}
}

/// Answers every request with [body] as JSON, for the valid-empty-answer
/// case the shape guards must not reject.
class _JsonBodyAdapter implements HttpClientAdapter {
  _JsonBodyAdapter(this.body);

  final String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        body,
        200,
        headers: <String, List<String>>{
          'content-type': <String>['application/json'],
        },
      );

  @override
  void close({bool force = false}) {}
}

/// Records every request and answers each with [body] as JSON — the
/// release-feed shape ({releases, hasMore}) and its query params.
class _ReleasesAdapter implements HttpClientAdapter {
  _ReleasesAdapter(this.body);

  final String body;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      body,
      200,
      headers: <String, List<String>>{
        'content-type': <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(HttpClientAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'http://aurral.test/'))
      ..httpClientAdapter = adapter;

AurralClient _client(HttpClientAdapter adapter) => AurralClient(
      instance: _instance(),
      dio: _dio(adapter),
      apiKey: '',
    );

void main() {
  group('AurralClient.followedArtists paging', () {
    List<Map<String, dynamic>> library() => <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'a1',
            'artistName': 'Alpha',
            'monitored': true,
          },
          <String, dynamic>{
            'id': 'a2',
            'artistName': 'Bravo',
            'monitored': false,
          },
          <String, dynamic>{
            'id': 'a3',
            'artistName': 'Charlie',
            'monitored': true,
          },
          <String, dynamic>{
            'id': 'a4',
            'artistName': 'Delta',
            'monitored': true,
          },
          <String, dynamic>{
            'id': 'a5',
            'artistName': 'Echo',
            'monitored': false,
          },
        ];

    test('walks pages until the library is exhausted', () async {
      final _ArtistsPageAdapter fake = _ArtistsPageAdapter(library());
      final AurralClient client = _client(fake);
      final List<AurralArtist> followed =
          await client.followedArtists(limit: 2);
      expect(
        followed.map((AurralArtist a) => a.artistName).toList(),
        <String>['Alpha', 'Charlie', 'Delta'],
      );
      // Three pages: [Alpha,Bravo], [Charlie,Delta], [Echo] — the short page
      // ends the walk.
      expect(fake.requests.length, 3);
      expect(
        fake.requests
            .map((RequestOptions r) => r.uri.queryParameters['offset'])
            .toList(),
        <String>['0', '2', '4'],
      );
    });

    test('terminates when the server ignores offset', () async {
      final _ArtistsPageAdapter fake =
          _ArtistsPageAdapter(library(), honorOffset: false);
      final AurralClient client = _client(fake);
      final List<AurralArtist> followed =
          await client.followedArtists(limit: 2);
      expect(
        followed.map((AurralArtist a) => a.artistName).toList(),
        <String>['Alpha'],
      );
      // The second page repeats the first; dedupe by id stops the walk
      // instead of looping forever.
      expect(fake.requests.length, 2);
    });
  });

  group('AurralClient response validation', () {
    test('a portal HTML answer fails a track or album request', () async {
      final AurralClient client = _client(_HtmlPortalAdapter());
      await expectLater(
        client.requestTrack(
          const AurralSearchTrack(
            id: 't1',
            title: 'Song',
            artistName: 'Artist',
          ),
        ),
        throwsA(isA<Exception>()),
      );
      await expectLater(
        client.requestAlbum(
          const AurralSearchAlbum(
            id: 'al1',
            title: 'Album',
            artistName: 'Artist',
            artistMbid: 'm1',
          ),
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('queue, search, monitoring and key checks reject non-API bodies',
        () async {
      final AurralClient client = _client(_HtmlPortalAdapter());
      await expectLater(client.requestsQueue(), throwsA(isA<Exception>()));
      await expectLater(client.search('q'), throwsA(isA<Exception>()));
      await expectLater(
        client.artistMonitoring('m1'),
        throwsA(isA<Exception>()),
      );
      await expectLater(
        client.setArtistMonitoring('m1', monitored: true),
        throwsA(isA<Exception>()),
      );
      await expectLater(client.followedArtists(), throwsA(isA<Exception>()));
      await expectLater(client.verifyApiKey(), throwsA(isA<Exception>()));
      await expectLater(client.releases(), throwsA(isA<Exception>()));
    });

    test('a valid empty JSON answer still parses', () async {
      // '{}' is a legitimate (if empty) API answer; the shape guards must
      // not reject it.
      final AurralClient client = _client(_JsonBodyAdapter('{}'));
      final AurralQueuePage page = await client.requestsQueue();
      expect(page.items, isEmpty);
    });
  });

  group('AurralClient.releases', () {
    final String feed = jsonEncode(<String, dynamic>{
      'releases': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'rg-1',
          'releaseGroupMbid': 'rg-1',
          'title': 'Inside the Merry Loop',
          'artistName': 'Matt Holubowski',
          'artistMbid': 'am-1',
          'releaseDate': '2027-01-01',
          'coverUrl': 'https://coverartarchive.org/release/x/1.jpg',
          'albumType': 'Album',
          'available': false,
          'requested': false,
        },
      ],
      'hasMore': true,
    });

    test('parses the release feed', () async {
      final AurralClient client = _client(_ReleasesAdapter(feed));
      final List<AurralRelease> releases = await client.releases();
      expect(releases, hasLength(1));
      final AurralRelease r = releases.single;
      expect(r.id, 'rg-1');
      expect(r.title, 'Inside the Merry Loop');
      expect(r.artistName, 'Matt Holubowski');
      expect(r.artistMbid, 'am-1');
      // The feed's date-only string parses as a local midnight (the
      // shared _asDate helper uses DateTime.tryParse).
      expect(r.releaseDate, DateTime(2027));
      expect(r.coverUrl, 'https://coverartarchive.org/release/x/1.jpg');
      expect(r.albumType, 'Album');
      expect(r.available, isFalse);
      expect(r.requested, isFalse);
    });

    test('asks the releases route for the window it was given', () async {
      final _ReleasesAdapter fake = _ReleasesAdapter(feed);
      final AurralClient client = _client(fake);
      await client.releases(limit: 10);
      expect(fake.requests, hasLength(1));
      final RequestOptions options = fake.requests.single;
      expect(options.uri.path, '/api/library/releases');
      expect(options.uri.queryParameters['when'], 'upcoming');
      expect(options.uri.queryParameters['limit'], '10');
    });
  });

  group('aurralUpcomingReleasesProvider gating', () {
    test('an instance without a key answers empty without a request', () async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final List<AurralRelease> releases = await container.read(
        aurralUpcomingReleasesProvider(_instance()).future,
      );
      expect(releases, isEmpty);
    });
  });

  group('aurralApiKey trimming', () {
    test('a whitespace-only key counts as absent', () {
      expect(
        aurralApiKey(
          _instanceWithAuth(
            const InstanceAuth.userPass(
              username: 'demo',
              password: 'demo',
              apiKey: '   ',
            ),
          ),
        ),
        '',
      );
    });

    test('a real key is returned trimmed', () {
      expect(
        aurralApiKey(
          _instanceWithAuth(
            const InstanceAuth.userPass(
              username: 'demo',
              password: 'demo',
              apiKey: '  padded  ',
            ),
          ),
        ),
        'padded',
      );
    });
  });
}
