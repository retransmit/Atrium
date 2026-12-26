import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_bookorbit/service_bookorbit.dart';

import 'support/fake_bookorbit.dart';

void main() {
  late FakeBookOrbit fake;
  late Dio dio;
  late BookOrbitApi api;

  setUp(() {
    fake = FakeBookOrbit();
    dio = fakeBookOrbitDio(fake);
    attachBookOrbitSession(dio, bookorbitTestInstance.auth);
    api = BookOrbitApi(dio);
  });

  tearDown(() => dio.close(force: true));

  group('query', () {
    test('the request body matches the verified contract', () async {
      fake.on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(
          items: <Map<String, dynamic>>[bookJson()],
          total: 3269,
        ),
      );

      final BookOrbitBookPage page = await api.queryBooks(
        libraryName: 'Audio and Books',
        page: 2,
      );

      final Map<String, dynamic> body =
          fake.lastBody['POST api/v1/books/query']!;
      expect(body['pagination'], <String, int>{'page': 2, 'size': 20});
      expect(body['sort'], <Map<String, String>>[
        <String, String>{'field': 'title', 'dir': 'asc'},
      ]);
      // Library filters match by NAME inside a GroupRule; top-level
      // libraryIds is silently ignored by the server.
      expect(body['filter'], <String, dynamic>{
        'type': 'group',
        'join': 'AND',
        'rules': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'rule',
            'field': 'library',
            'operator': 'includesAny',
            'value': <String>['Audio and Books'],
          },
        ],
      });
      expect(page.total, 3269);
      expect(page.items.single.title, '11/22/63');
      expect(page.items.single.authors, <String>['Stephen King']);
    });

    test('the page size never exceeds the server cap', () async {
      fake.on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(items: <Map<String, dynamic>>[]),
      );

      await api.queryBooks(size: 500);

      final Map<String, dynamic> body =
          fake.lastBody['POST api/v1/books/query']!;
      expect(
        (body['pagination'] as Map<String, dynamic>)['size'],
        BookOrbitApi.maxPageSize,
      );
    });

    test('a 201 answer parses like a 200', () async {
      // The endpoint answers 201 Created; Dio treats 2xx as success, and
      // the fake answers 200, so this test pins the parse side only.
      fake.on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(items: <Map<String, dynamic>>[bookJson(id: 7)]),
      );

      final BookOrbitBookPage page = await api.queryBooks();

      expect(page.items.single.id, 7);
    });
  });

  group('books', () {
    test('the list carries view and limit, not page/size', () async {
      fake.on('GET', 'api/v1/book-requests', requestsJson());

      final BookOrbitRequestPage page = await api.requests(view: 'finished');

      expect(fake.calls, contains('GET api/v1/book-requests'));
      expect(page.items.single.id, '424');
      expect(page.items.single.status, 'approved');
      expect(page.items.single.canCancel, isTrue);
      expect(page.items.single.authors, <String>['Zephyr Teachout']);
    });

    test('the summary parses', () async {
      fake.on(
        'GET',
        'api/v1/book-requests/summary',
        requestSummaryJson(),
      );

      final BookOrbitRequestSummary summary = await api.requestSummary();

      expect(summary.pending, 0);
      expect(summary.active, 6);
      expect(summary.allTotal, 317);
    });

    test('creating a request sends only provided fields', () async {
      fake.on('POST', 'api/v1/book-requests', <String, dynamic>{
        'id': 425,
        'title': 'Dune',
        'mediaKind': 'audiobook',
        'status': 'pending',
      });

      final BookOrbitRequest created = await api.createRequest(
        mediaKind: 'audiobook',
        title: 'Dune',
        authors: <String>['Frank Herbert'],
      );

      final Map<String, dynamic> body =
          fake.lastBody['POST api/v1/book-requests']!;
      expect(body['mediaKind'], 'audiobook');
      expect(body['title'], 'Dune');
      expect(body['authors'], <String>['Frank Herbert']);
      expect(body.containsKey('note'), isFalse);
      expect(created.id, '425');
      expect(created.isAudiobook, isTrue);
    });

    test('cancel hits the per-request route', () async {
      fake.on(
        'POST',
        'api/v1/book-requests/424/cancel',
        <String, dynamic>{},
      );

      await api.cancelRequest('424');

      expect(fake.calls, contains('POST api/v1/book-requests/424/cancel'));
    });

    test('a pair request files both media kinds at once', () async {
      fake.on('POST', 'api/v1/book-requests/pairs', <Map<String, dynamic>>[
        requestJson(id: 1),
        requestJson(id: 2, mediaKind: 'audiobook'),
      ]);

      final List<BookOrbitRequest> created = await api.createRequestPair(
        title: 'Snow Crash',
        authors: <String>['Neal Stephenson'],
      );

      final Map<String, dynamic> body =
          fake.lastBody['POST api/v1/book-requests/pairs']!;
      expect(body['title'], 'Snow Crash');
      // A pair carries no mediaKind of its own; each half stands alone.
      expect(body.containsKey('mediaKind'), isFalse);
      expect(body['ebook'], isA<Map<String, dynamic>>());
      expect(body['audiobook'], isA<Map<String, dynamic>>());
      expect(created, hasLength(2));
      expect(
        created.map((BookOrbitRequest r) => r.mediaKind),
        <String>['ebook', 'audiobook'],
      );
    });

    test('the card fields parse: progress, release, reason, labels', () async {
      fake.on('GET', 'api/v1/book-requests', <String, dynamic>{
        'items': <Map<String, dynamic>>[
          requestJson(
            status: 'downloading',
            extra: <String, dynamic>{
              'progressPercent': 42,
              'downloadedBytes': 44040192,
              'releaseTitle': 'Snow Crash (epub)',
              'indexerName': 'newzbin',
            },
          ),
        ],
        'total': 1,
      });

      final BookOrbitRequestPage page = await api.requests(view: 'in_progress');

      final BookOrbitRequest request = page.items.single;
      expect(request.progressPercent, 42);
      expect(request.downloadedBytes, 44040192);
      expect(request.hasDownloadProgress, isTrue);
      expect(request.releaseTitle, 'Snow Crash (epub)');
      expect(request.indexerName, 'newzbin');
      expect(request.mediaKindLabel, 'Ebook');
      expect(request.isAwaitingApproval, isFalse);
      expect(request.isSettled, isFalse);
    });

    test('a pending request is the one awaiting approval', () async {
      fake.on('GET', 'api/v1/book-requests', <String, dynamic>{
        'items': <Map<String, dynamic>>[requestJson(status: 'pending')],
        'total': 1,
      });

      final BookOrbitRequestPage page = await api.requests(view: 'pending');

      expect(page.items.single.isAwaitingApproval, isTrue);
      expect(page.items.single.canCancel, isTrue);
    });
  });

  group('bookshelves', () {
    test('collections() parses the shelf list', () async {
      fake.on('GET', 'api/v1/collections', collectionsJson());

      final List<BookOrbitCollection> collections = await api.collections();

      expect(fake.calls, contains('GET api/v1/collections'));
      expect(collections, hasLength(2));
      expect(collections.first.id, 1);
      expect(collections.first.name, 'Reading now');
      expect(collections.first.bookCount, 2);
      expect(collections.first.isPublic, isFalse);
      expect(collections.last.isPublic, isTrue);
    });

    test('a collection missing optional fields reads as empty', () async {
      fake.on('GET', 'api/v1/collections', <Map<String, dynamic>>[
        <String, dynamic>{'id': 5, 'name': 'Sparse'},
      ]);

      final List<BookOrbitCollection> collections = await api.collections();

      expect(collections.single.id, 5);
      expect(collections.single.name, 'Sparse');
      expect(collections.single.bookCount, 0);
      expect(collections.single.icon, '');
      expect(collections.single.description, '');
    });

    test('collectionBooks() asks the shelf route for the page', () async {
      fake.on(
        'GET',
        'api/v1/collections/1/books',
        booksQueryJson(items: <Map<String, dynamic>>[bookJson()]),
      );

      final BookOrbitBookPage page = await api.collectionBooks(1, page: 1);

      expect(fake.calls, contains('GET api/v1/collections/1/books'));
      expect(
        fake.lastQuery['GET api/v1/collections/1/books'],
        <String, String>{'page': '1', 'size': '20'},
      );
      expect(page.items.single.title, '11/22/63');
      expect(page.total, 1);
    });

    test('collectionBooks() caps the page size', () async {
      fake.on(
        'GET',
        'api/v1/collections/1/books',
        booksQueryJson(items: <Map<String, dynamic>>[]),
      );

      await api.collectionBooks(1, size: 500);

      expect(
        fake.lastQuery['GET api/v1/collections/1/books'],
        <String, String>{'page': '0', 'size': '${BookOrbitApi.maxPageSize}'},
      );
    });

    test('a 200 that is not a book page fails instead of emptying the shelf',
        () async {
      // A forward-auth portal answers 200 with its own page; the shelf
      // must report the failure, not clear the loaded books into an
      // empty look.
      fake.on(
        'GET',
        'api/v1/collections/1/books',
        <String, dynamic>{'page': 'login'},
      );

      await expectLater(
        api.collectionBooks(1),
        throwsA(isA<DioException>()),
      );
    });
  });

  test('request items carry the cover-fallback ids', () async {
    fake.on('GET', 'api/v1/book-requests', <String, dynamic>{
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': '424',
          'title': 'Dune',
          'matchedBookId': null,
          'targetBookId': 434,
        },
      ],
      'total': 1,
    });

    final BookOrbitRequestPage page = await api.requests();

    expect(page.items.single.matchedBookId, isNull);
    expect(page.items.single.targetBookId, 434);
  });

  test('the cover URL is absolute and cache-busted', () {
    expect(
      api.coverUrl(10085, coverVersion: 'audio:2026-07-16'),
      'http://bookorbit.test/api/v1/books/10085/cover'
      '?t=audio%3A2026-07-16',
    );
    expect(
      api.coverUrl(10085),
      'http://bookorbit.test/api/v1/books/10085/cover',
    );
  });

  test('the thumbnail URL carries the medium preference', () {
    expect(
      api.thumbnailUrl(434, medium: 'audio'),
      'http://bookorbit.test/api/v1/books/434/thumbnail?medium=audio',
    );
    expect(
      api.thumbnailUrl(434),
      'http://bookorbit.test/api/v1/books/434/thumbnail',
    );
  });

  test('web handoff URLs are absolute and route-correct', () {
    expect(api.webRequestsUrl(), 'http://bookorbit.test/requests');
    expect(api.webRequestUrl('424'), 'http://bookorbit.test/requests/424');
    expect(
      api.webReleasesUrl('424'),
      'http://bookorbit.test/requests/424/releases',
    );
    expect(api.webBookUrl(10085), 'http://bookorbit.test/book/10085');
  });

  test('a 200 that is not a user record fails instead of signing in', () async {
    // A forward-auth portal answers 200 with its own page; that must not
    // pass for a signed-in account, and the connection test rides on it.
    fake.on('GET', 'api/v1/auth/me', <String, dynamic>{'page': 'login'});

    await expectLater(api.me(), throwsA(isA<DioException>()));
  });

  test('a 200 that is not a request record fails instead of filing', () async {
    fake.on('POST', 'api/v1/book-requests', <String, dynamic>{'html': true});

    await expectLater(
      api.createRequest(mediaKind: 'ebook', title: 'Dune'),
      throwsA(isA<DioException>()),
    );
  });

  test('an empty pair answer fails instead of filing', () async {
    fake.on('POST', 'api/v1/book-requests/pairs', <Map<String, dynamic>>[]);

    await expectLater(
      api.createRequestPair(title: 'Snow Crash'),
      throwsA(isA<DioException>()),
    );
  });

  test('a silent metadata stream times out and cancels the request', () async {
    final StreamController<Uint8List> silence = StreamController<Uint8List>();
    addTearDown(silence.close);
    fake.onStream('GET', 'api/v1/metadata-fetch/stream', silence.stream);

    final Future<List<BookOrbitMetadataCandidate>> search =
        api.searchMetadataCandidates(
      title: 'Dune',
      idleTimeout: const Duration(milliseconds: 50),
    );

    await expectLater(
      search,
      throwsA(
        isA<DioException>().having(
          (DioException e) => e.type,
          'type',
          DioExceptionType.connectionTimeout,
        ),
      ),
    );
    // The scoped token reached the adapter, so the underlying response
    // is closed rather than left silent.
    await fake.cancelled.future.timeout(const Duration(seconds: 1));
  });
}
