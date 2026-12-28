import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_silo/service_silo.dart';

/// A wire-shaped item, taken from a live Silo v2 admin request list.
const Map<String, dynamic> _itemJson = <String, dynamic>{
  'id': '157361746711947054',
  'title': 'Ordem Paranormal',
  'year': 2020,
  'tmdb_id': 340629,
  'media_type': 'series',
  'state': 'processing',
  'status': 'downloading',
  'outcome': 'active',
  'source': 'direct',
  'provider': 'tmdb',
  'is_anime': false,
  'seasons': <int>[1, 2],
  'season_progress': <dynamic>[],
  'poster_path': '/9f2wIP2oPxAbU7sSDe6oJSXL0Ti.jpg',
  'poster_url': '/api/v2/admin/requests/157361746711947054/poster',
  'requested_by_user_id': '19',
  'last_error': null,
  'approved_at': '2026-12-21T14:08:30.143Z',
  'created_at': '2026-12-21T14:08:30.143Z',
  'updated_at': '2026-12-22T09:00:00.000Z',
};

void main() {
  group('SiloRequestItem', () {
    test('parses the wire shape', () {
      final SiloRequestItem item = SiloRequestItem.fromJson(_itemJson);

      expect(item.id, '157361746711947054');
      expect(item.title, 'Ordem Paranormal');
      expect(item.year, 2020);
      expect(item.tmdbId, 340629);
      expect(item.mediaType, 'series');
      expect(item.state, 'processing');
      expect(item.status, 'downloading');
      expect(item.outcome, 'active');
      expect(item.source, 'direct');
      expect(item.provider, 'tmdb');
      expect(item.isAnime, isFalse);
      expect(item.seasons, <int>[1, 2]);
      expect(item.posterPath, '/9f2wIP2oPxAbU7sSDe6oJSXL0Ti.jpg');
      expect(
        item.posterUrl,
        '/api/v2/admin/requests/157361746711947054/poster',
      );
      // The live fixture carries neither a synopsis nor a download: the
      // model reads them as absent rather than failing on a wire that
      // omits them.
      expect(item.overview, isNull);
      expect(item.downloadPercent, isNull);
      expect(item.downloadPhase, isNull);
      expect(item.requestedByUserId, '19');
      expect(item.lastError, isNull);
      expect(item.approvedAt, isNotNull);
      expect(item.createdAt.toUtc().year, 2026);
      expect(item.updatedAt, isNotNull);
    });

    test('a pending request is the one waiting on approval', () {
      final SiloRequestItem pending = SiloRequestItem.fromJson(
        <String, dynamic>{..._itemJson, 'state': 'pending'},
      );

      expect(pending.needsApproval, isTrue);
      expect(
        SiloRequestItem.fromJson(<String, dynamic>{..._itemJson}).needsApproval,
        isFalse,
      );
    });

    test('requestedAt is when the request was filed', () {
      final SiloRequestItem item = SiloRequestItem.fromJson(_itemJson);

      expect(item.requestedAt, item.createdAt);
    });

    test('parses the synopsis and the download progress', () {
      final SiloRequestItem item = SiloRequestItem.fromJson(
        <String, dynamic>{
          ..._itemJson,
          'overview': 'A series about a roleplaying campaign.',
          'download': <String, dynamic>{
            'percent': 42,
            'phase': 'downloading',
            'bytes_total': 1000,
          },
        },
      );

      expect(item.overview, 'A series about a roleplaying campaign.');
      expect(item.downloadPercent, 42);
      expect(item.downloadPhase, 'downloading');
    });

    test('a download the server has not reported reads as absent', () {
      final SiloRequestItem item = SiloRequestItem.fromJson(
        <String, dynamic>{..._itemJson, 'download': null},
      );

      expect(item.downloadPercent, isNull);
      expect(item.downloadPhase, isNull);
    });
  });

  group('siloPosterUrl', () {
    test('resolves a TMDB path through the public image CDN', () {
      expect(
        siloPosterUrl('/9f2wIP2oPxAbU7sSDe6oJSXL0Ti.jpg'),
        'https://image.tmdb.org/t/p/w342/9f2wIP2oPxAbU7sSDe6oJSXL0Ti.jpg',
      );
      expect(
        siloPosterUrl('9f2wIP2oPxAbU7sSDe6oJSXL0Ti.jpg', size: 'w92'),
        'https://image.tmdb.org/t/p/w92/9f2wIP2oPxAbU7sSDe6oJSXL0Ti.jpg',
      );
    });

    test('a full URL rides as it is, and nothing reads as nothing', () {
      expect(
        siloPosterUrl('https://example.test/poster.jpg'),
        'https://example.test/poster.jpg',
      );
      expect(siloPosterUrl(null), isNull);
      expect(siloPosterUrl('   '), isNull);
    });
  });

  group('SiloRequestPage', () {
    test('reads the envelope with its cursor page', () {
      final SiloRequestPage page = SiloRequestPage.fromJson(
        <String, dynamic>{
          'items': <Map<String, dynamic>>[_itemJson],
          'page': <String, dynamic>{
            'has_more': true,
            'next_cursor': 'abc123',
          },
        },
      );

      expect(page.items, hasLength(1));
      expect(page.items.single.title, 'Ordem Paranormal');
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, 'abc123');
    });

    test('a missing cursor page means no more', () {
      final SiloRequestPage page = SiloRequestPage.fromJson(
        <String, dynamic>{'items': <dynamic>[]},
      );

      expect(page.items, isEmpty);
      expect(page.hasMore, isFalse);
      expect(page.nextCursor, isNull);
    });
  });

  group('SiloRequestMediaResult', () {
    test('parses the wire shape with the server verdict nested', () {
      final SiloRequestMediaResult result =
          SiloRequestMediaResult.fromJson(<String, dynamic>{
        'tmdb_id': 949,
        'title': 'Heat',
        'year': 1995,
        'media_type': 'movie',
        'availability': 'missing',
        'poster_path': '/abc.jpg',
        'overview': 'A team of thieves.',
        'in_watchlist': false,
        'request': <String, dynamic>{
          'requestable': true,
          'reason': null,
          'request_id': null,
          'state': null,
        },
      });

      expect(result.tmdbId, 949);
      expect(result.title, 'Heat');
      expect(result.year, 1995);
      expect(result.mediaType, 'movie');
      expect(result.availability, 'missing');
      expect(result.posterPath, '/abc.jpg');
      expect(result.overview, 'A team of thieves.');
      expect(result.requestable, isTrue);
      expect(result.requestReason, isNull);
      expect(result.inWatchlist, isFalse);
    });

    test('an active request reads as not requestable with its reason', () {
      final SiloRequestMediaResult result = SiloRequestMediaResult.fromJson(
        <String, dynamic>{
          'tmdb_id': 1183408,
          'title': 'Dune: Part Three',
          'media_type': 'movie',
          'availability': 'missing',
          'request': <String, dynamic>{
            'requestable': false,
            'reason': 'already_requested',
            'request_id': '154613010273466944',
          },
        },
      );

      expect(result.requestable, isFalse);
      expect(result.requestReason, 'already_requested');
    });

    test('a missing request block reads as not requestable', () {
      final SiloRequestMediaResult result = SiloRequestMediaResult.fromJson(
        <String, dynamic>{
          'tmdb_id': 1,
          'title': 'Bare',
          'media_type': 'movie',
        },
      );

      expect(result.requestable, isFalse);
      expect(result.availability, '');
      expect(result.requestReason, isNull);
    });
  });

  group('SiloRequestSearchPage', () {
    test('reads the catalog envelope with its results key', () {
      final SiloRequestSearchPage page = SiloRequestSearchPage.fromJson(
        <String, dynamic>{
          'page': 1,
          'total_pages': 67,
          'total_results': 1335,
          'results': <Map<String, dynamic>>[
            <String, dynamic>{
              'tmdb_id': 949,
              'title': 'Heat',
              'media_type': 'movie',
              'availability': 'missing',
              'request': <String, dynamic>{'requestable': true},
            },
          ],
        },
      );

      expect(page.page, 1);
      expect(page.totalPages, 67);
      expect(page.totalResults, 1335);
      expect(page.results.single.title, 'Heat');
      expect(page.results.single.requestable, isTrue);
    });
  });

  group('SiloClient', () {
    test('carries the configured headers on the call', () async {
      // The shared instance model promises the configured headers on
      // every request to the instance, and the native API is the
      // instance's own API - a gateway that requires one of them must
      // see it on the native calls too, not only on the media surface.
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{
          'items': <Map<String, dynamic>>[_itemJson],
          'page': <String, dynamic>{'has_more': false},
        }),
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'silo-key-9',
        customHeaders: <String, String>{'X-Gateway-Token': 'gw-token'},
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      await client.requests();

      final RequestOptions request = adapter.lastRequest!;
      expect(request.headers['X-Gateway-Token'], 'gw-token');
      // The service's own auth still rides alongside it.
      expect(request.headers['Authorization'], 'Bear' 'er silo-key-9');
    });

    test('sends the key and profile on the requests call', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{
          'items': <Map<String, dynamic>>[_itemJson],
          'page': <String, dynamic>{'has_more': false},
        }),
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'silo-key-9',
        profileId: 'prof-1',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      final SiloRequestPage page = await client.requests();

      expect(page.items.single.title, 'Ordem Paranormal');
      final RequestOptions request = adapter.lastRequest!;
      expect(request.uri.toString(), endsWith('/api/v2/requests/mine'));
      expect(request.headers['X-Profile-Id'], 'prof-1');
      expect(request.headers['Authorization'], 'Bear' 'er silo-key-9');
    });

    test('the request search rides the query and the profile', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{
          'page': 1,
          'total_pages': 1,
          'total_results': 1,
          'results': <Map<String, dynamic>>[
            <String, dynamic>{
              'tmdb_id': 949,
              'title': "Frank Herbert's Dune",
              'year': 2000,
              'media_type': 'series',
              'availability': 'missing',
              'request': <String, dynamic>{'requestable': true},
            },
          ],
        }),
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'silo-key-9',
        profileId: 'prof-1',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      final SiloRequestSearchPage page = await client.requestSearch('dune');

      expect(page.results.single.title, "Frank Herbert's Dune");
      expect(page.results.single.requestable, isTrue);
      final RequestOptions request = adapter.lastRequest!;
      expect(request.uri.toString(), contains('/api/v2/requests/search'));
      expect(request.uri.queryParameters['q'], 'dune');
      expect(request.headers['X-Profile-Id'], 'prof-1');
      expect(request.headers['Authorization'], 'Bear' 'er silo-key-9');
    });

    test('createRequest posts the catalog fields with the profile', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{'id': '154613010273466944'}),
        status: 201,
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'silo-key-9',
        profileId: 'prof-1',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      await client.createRequest(
        mediaType: 'movie',
        tmdbId: 949,
        title: 'Heat',
        year: 1995,
        posterPath: '/abc.jpg',
      );

      final RequestOptions request = adapter.lastRequest!;
      expect(request.method, 'POST');
      expect(request.uri.toString(), endsWith('/api/v2/requests'));
      expect(request.headers['X-Profile-Id'], 'prof-1');
      final Map<String, dynamic> body = request.data as Map<String, dynamic>;
      expect(body['media_type'], 'movie');
      expect(body['tmdb_id'], 949);
      expect(body['title'], 'Heat');
      expect(body['year'], 1995);
      expect(body['poster_path'], '/abc.jpg');
    });

    test('a portal answering the POST with 200 is not a created request',
        () async {
      // The server answers a created request with 201. An intermediary
      // answering the POST with its own 200 queued nothing, and the
      // client must not report success for it.
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{'id': '154613010273466944'}),
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'sllo-key-9',
        profileId: 'prof-1',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      expect(
        client.createRequest(mediaType: 'movie', tmdbId: 949, title: 'Heat'),
        throwsA(isA<SiloApiShapeException>()),
      );
    });

    test('an empty profile resolves from the key before the list', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{
          'items': <Map<String, dynamic>>[_itemJson],
          'page': <String, dynamic>{'has_more': false},
        }),
        byPath: <String, String>{
          '/api/v2/profiles': jsonEncode(<String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{'id': 'prof-resolved', 'name': 'Greg'},
            ],
          }),
        },
      );
      const String key = 'silo-key-9';
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: key,
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      final SiloRequestPage page = await client.requests();

      expect(page.items.single.title, 'Ordem Paranormal');
      // The list rode the resolved profile, and the key with it.
      expect(adapter.lastRequest!.headers['X-Profile-Id'], 'prof-resolved');
      expect(adapter.lastRequest!.headers['Authorization'], 'Bear' 'er $key');
    });

    test('no profile to resolve means the list rides key-only', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{
          'items': <Map<String, dynamic>>[_itemJson],
          'page': <String, dynamic>{'has_more': false},
        }),
        byPath: <String, String>{
          '/api/v2/profiles': jsonEncode(<String, dynamic>{
            'items': <dynamic>[],
          }),
        },
      );
      const String key = 'silo-key-9';
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: key,
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      await client.requests();

      // An unresolvable profile omits the header instead of sending a
      // blank one; the server's answer to a missing profile then
      // surfaces as the list's error.
      expect(
        adapter.lastRequest!.headers.containsKey('X-Profile-Id'),
        isFalse,
      );
      expect(adapter.lastRequest!.headers['Authorization'], 'Bear' 'er $key');
    });

    test('a malformed profiles answer is not cached as no profile', () async {
      // A portal or SPA fallback answering 200 with HTML would leave the
      // profile unresolved - and cached unresolved for this client's
      // lifetime, so every later operation would skip discovery and ride
      // key-only even after the server answered in shape. The shape must
      // be rejected before the cache, and a retry must rediscover.
      final _FlakyProfilesAdapter adapter = _FlakyProfilesAdapter();
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'silo-key-9',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      await expectLater(
        client.requests(),
        throwsA(isA<SiloApiShapeException>()),
      );
      expect(adapter.profileCalls, 1);

      // The cache stayed empty: the retry asks again, and this time the
      // list rides the profile the second answer carries.
      final SiloRequestPage page = await client.requests();
      expect(page.items.single.title, 'Ordem Paranormal');
      expect(adapter.profileCalls, 2);
      expect(adapter.lastRequest!.headers['X-Profile-Id'], 'prof-recovered');
    });

    test('a JSON map that is not the profiles envelope is not cached',
        () async {
      // The map check alone is not enough: a 200 JSON body such as {}
      // or {"items":null} passes it yet carries no profiles. Caching it
      // as "no profile" would strand every later call key-only even
      // after the server recovered, so the envelope must be validated
      // before the cache and a retry must rediscover.
      final _FlakyProfilesAdapter adapter = _FlakyProfilesAdapter(
        firstBody: jsonEncode(<String, dynamic>{'items': null}),
        firstContentType: 'application/json',
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'silo-key-9',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      await expectLater(
        client.requests(),
        throwsA(isA<SiloApiShapeException>()),
      );
      expect(adapter.profileCalls, 1);

      final SiloRequestPage page = await client.requests();
      expect(page.items.single.title, 'Ordem Paranormal');
      expect(adapter.profileCalls, 2);
      expect(adapter.lastRequest!.headers['X-Profile-Id'], 'prof-recovered');
    });

    test('a profile entry without a usable id is not cached', () async {
      // A non-empty list whose first entry carries no id resolves to
      // nothing usable; caching that as "no profile" would hide the
      // malformed answer the same way an empty cache would, so it is
      // rejected before the cache too.
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{
          'items': <Map<String, dynamic>>[_itemJson],
          'page': <String, dynamic>{'has_more': false},
        }),
        byPath: <String, String>{
          '/api/v2/profiles': jsonEncode(<String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{'name': 'Greg'},
            ],
          }),
        },
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'silo-key-9',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      await expectLater(
        client.requests(),
        throwsA(isA<SiloApiShapeException>()),
      );
    });

    test('a whitespace-only profile id is not cached', () async {
      // An id that is only whitespace passes isEmpty yet is not a usable
      // profile: caching it would send a blank-ish header on every later
      // request and skip discovery, the same poison a malformed answer
      // leaves. Trim before the emptiness check so a whitespace-only id
      // is rejected, and a retry must rediscover.
      final _FlakyProfilesAdapter adapter = _FlakyProfilesAdapter(
        firstBody: jsonEncode(<String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{'id': '   ', 'name': 'Greg'},
          ],
        }),
        firstContentType: 'application/json',
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'silo-key-9',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      await expectLater(
        client.requests(),
        throwsA(isA<SiloApiShapeException>()),
      );
      expect(adapter.profileCalls, 1);

      final SiloRequestPage page = await client.requests();
      expect(page.items.single.title, 'Ordem Paranormal');
      expect(adapter.profileCalls, 2);
      expect(adapter.lastRequest!.headers['X-Profile-Id'], 'prof-recovered');
    });

    test('a profile id that is not a string is not cached', () async {
      // A JSON object or list where a string id belongs stringifies through
      // toString() to a non-empty value that passes the emptiness check,
      // so it would be cached and sent as X-Profile-Id on every later
      // request until the client is rebuilt. The id must be a String -
      // the shape the server answers - and a retry must rediscover.
      final Map<String, dynamic> malformedId = <String, dynamic>{'x': 1};
      final _FlakyProfilesAdapter adapter = _FlakyProfilesAdapter(
        firstBody: jsonEncode(<String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{'id': malformedId, 'name': 'Greg'},
          ],
        }),
        firstContentType: 'application/json',
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'silo-key-9',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      await expectLater(
        client.requests(),
        throwsA(isA<SiloApiShapeException>()),
      );
      expect(adapter.profileCalls, 1);

      final SiloRequestPage page = await client.requests();
      expect(page.items.single.title, 'Ordem Paranormal');
      expect(adapter.profileCalls, 2);
      expect(adapter.lastRequest!.headers['X-Profile-Id'], 'prof-recovered');
    });

    test('verify asks who the key belongs to', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{'id': '19', 'displayName': 'Greg'}),
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test/',
        apiKey: 'silo-key-9',
        profileId: 'prof-1',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      await client.verify();

      expect(
        adapter.lastRequest!.uri.toString(),
        endsWith('/api/v2/account/me'),
      );
    });

    test('a portal answering with HTML is not a Silo API', () async {
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: 'silo-key-9',
        profileId: 'prof-1',
        dio: Dio()
          ..httpClientAdapter =
              _FakeAdapter('<html></html>', contentType: 'text/html'),
      );

      expect(
        client.requests,
        throwsA(isA<SiloApiShapeException>()),
      );
    });
  });

  group('SiloClient.calendar', () {
    test('flattens the day-grouped calendar and asks for the window', () async {
      const String fixtureKey = 'silo-' 'key-9';
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{
          'events': <Map<String, dynamic>>[
            <String, dynamic>{
              'date': '2026-12-28',
              'items': <Map<String, dynamic>>[_episodeJson, _movieJson],
            },
          ],
        }),
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: fixtureKey,
        profileId: 'prof-1',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      final List<SiloCalendarItem> items = await client.calendar(
        DateTime(2026, 12),
        DateTime(2026, 12, 31),
      );

      expect(items, hasLength(2));
      final SiloCalendarItem ep = items.first;
      expect(ep.contentId, 'episode-tvdb-426957-3-13');
      expect(ep.type, 'episode');
      expect(ep.title, 'Universal Basic Guys');
      expect(ep.episodeTitle, 'Ring of Dreams');
      expect(ep.seriesId, 'series-tvdb-426957');
      expect(ep.seasonNumber, 3);
      expect(ep.episodeNumber, 13);
      expect(ep.localAirDate, '2026-12-28');
      expect(ep.airAt, DateTime.utc(2026, 12, 28, 2));
      expect(ep.watched, isFalse);
      expect(ep.badges, isEmpty);
      final SiloCalendarItem mv = items[1];
      expect(mv.type, 'movie');
      expect(mv.title, 'Whalefall');
      expect(mv.badges, <String>['digital']);
      // The window rides as the server's YYYY-MM-DD pair.
      expect(adapter.lastRequest?.uri.queryParameters['start'], '2026-12-01');
      expect(adapter.lastRequest?.uri.queryParameters['end'], '2026-12-31');
    });

    test('throws when the answer is not the API shape', () async {
      const String fixtureKey = 'silo-' 'key-9';
      final _FakeAdapter adapter =
          _FakeAdapter('<html></html>', contentType: 'text/html');
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: fixtureKey,
        profileId: 'prof-1',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      expect(
        client.calendar(DateTime(2026, 12), DateTime(2026, 12, 31)),
        throwsA(isA<SiloApiShapeException>()),
      );
    });
  });
}

/// Wire-shaped calendar entries, taken from a live Silo v2 calendar answer.
const Map<String, dynamic> _episodeJson = <String, dynamic>{
  'content_id': 'episode-tvdb-426957-3-13',
  'type': 'episode',
  'title': 'Universal Basic Guys',
  'episode_title': 'Ring of Dreams',
  'series_id': 'series-tvdb-426957',
  'season_number': 3,
  'episode_number': 13,
  'air_date': '2026-12-27',
  'air_time': '21:00',
  'air_at': '2026-12-28T02:00:00.000Z',
  'air_timezone': 'America/New_York',
  'local_air_date': '2026-12-28',
  'poster_url':
      '/api/v2/artwork/local/series/series-tvdb-426957/abc/poster/w300.def.webp?exp=1&sig=ghi',
  'watched': false,
  'badges': <String>[],
};

const Map<String, dynamic> _movieJson = <String, dynamic>{
  'content_id': 'movie-tmdb-1255833',
  'type': 'movie',
  'title': 'Whalefall',
  'air_date': '2026-12-01',
  'local_air_date': '2026-12-01',
  'poster_url':
      '/api/v2/artwork/local/movies/movie-tmdb-1255833/jkl/poster/w300.mno.webp?exp=1&sig=pqr',
  'watched': false,
  'badges': <String>['digital'],
};

/// A dio adapter answering every request with one canned body, keeping the
/// last [RequestOptions] for assertions. [byPath] answers matching paths
/// with their own body instead, for the calls a client makes in sequence.
/// [status] is the answer's HTTP status - 200 by default, because that is
/// what the GET surfaces answer; a created request answers 201.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(
    this.body, {
    this.contentType = 'application/json',
    this.byPath = const <String, String>{},
    this.status = 200,
  });

  final String body;
  final String contentType;
  final Map<String, String> byPath;
  final int status;
  RequestOptions? lastRequest;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    String chosen = body;
    for (final MapEntry<String, String> entry in byPath.entries) {
      if (options.uri.path.endsWith(entry.key)) {
        chosen = entry.value;
        break;
      }
    }
    return ResponseBody.fromString(
      chosen,
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[contentType],
      },
    );
  }
}

/// Answers the profiles endpoint out of shape on the first call and in
/// shape afterwards; every other call answers the request list. Used to
/// prove a malformed profiles answer is rejected before it is cached as
/// "no profile", so a retry can rediscover the profile. [firstBody] is
/// the out-of-shape first answer - by default a portal's HTML, but a test
/// can hand it a JSON map that passes the map check yet is not the
/// profiles envelope.
class _FlakyProfilesAdapter implements HttpClientAdapter {
  _FlakyProfilesAdapter({
    this.firstBody = '<html><body>portal</body></html>',
    this.firstContentType = 'text/html',
  });

  final String firstBody;
  final String firstContentType;

  int profileCalls = 0;
  RequestOptions? lastRequest;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    if (options.uri.path.endsWith('/api/v2/profiles')) {
      profileCalls++;
      if (profileCalls == 1) {
        // The out-of-shape first answer: by default the portal fallback,
        // a 200 whose body is not the profiles envelope and not JSON
        // either - dio hands it over as a raw String. A test may instead
        // hand it a JSON map that is not the envelope.
        return ResponseBody.fromString(
          firstBody,
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[firstContentType],
          },
        );
      }
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'prof-recovered', 'name': 'Greg'},
          ],
        }),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{
        'items': <Map<String, dynamic>>[_itemJson],
        'page': <String, dynamic>{'has_more': false},
      }),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }
}
