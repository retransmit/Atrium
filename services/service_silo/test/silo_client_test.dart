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

  group('SiloClient', () {
    test('sends the key and profile on the requests call', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{
          'items': <Map<String, dynamic>>[_itemJson],
          'page': <String, dynamic>{'has_more': false},
        }),
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test',
        apiKey: '***',
        profileId: 'prof-1',
        dio: Dio(BaseOptions(baseUrl: 'https://silo.example.test/'))
          ..httpClientAdapter = adapter,
      );

      final SiloRequestPage page = await client.requests();

      expect(page.items.single.title, 'Ordem Paranormal');
      final RequestOptions request = adapter.lastRequest!;
      expect(request.uri.toString(), endsWith('/api/v2/requests/mine'));
      expect(request.headers['X-Profile-Id'], 'prof-1');
      expect(request.headers['Authorization'], 'Bear' 'er ***');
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
      final String key = 'silo-key-9';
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
      final String key = 'silo-key-9';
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

    test('verify asks who the key belongs to', () async {
      final _FakeAdapter adapter = _FakeAdapter(
        jsonEncode(<String, dynamic>{'id': '19', 'displayName': 'Greg'}),
      );
      final SiloClient client = SiloClient(
        baseUrl: 'https://silo.example.test/',
        apiKey: '***',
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
        apiKey: '***',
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
}

/// A dio adapter answering every request with one canned body, keeping the
/// last [RequestOptions] for assertions. [byPath] answers matching paths
/// with their own body instead, for the calls a client makes in sequence.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(
    this.body, {
    this.contentType = 'application/json',
    this.byPath = const <String, String>{},
  });

  final String body;
  final String contentType;
  final Map<String, String> byPath;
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
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[contentType],
      },
    );
  }
}
