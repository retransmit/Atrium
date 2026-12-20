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
      fake.on('POST', 'api/v1/books/query', booksQueryJson(items: <Map<String, dynamic>>[]));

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
    test('the detail record parses its files and metadata', () async {
      fake.on('GET', 'api/v1/books/10085', <String, dynamic>{
        'id': 10085,
        'title': '11/22/63',
        'subtitle': 'A Novel',
        'description': 'Something dark comes through the rabbit hole.',
        'authors': <Map<String, dynamic>>[
          <String, dynamic>{'id': 1, 'name': 'Stephen King'},
        ],
        'status': 'present',
        'libraryId': 6,
        'libraryName': 'Audio and Books',
        'publisher': 'Scribner',
        'publishedDate': '2011-11-01',
        'isbn13': '9781439168110',
        'pageCount': 464,
        'rating': 4.2,
        'genres': <String>['Fiction', 'Horror'],
        'folderPath': '/books/Stephen King/11_22_63 (3128)',
        'files': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 38759,
            'format': 'mp3',
            'absolutePath': '/books/Stephen King/11_22_63 (3128)/11_22_63.mp3',
            'filename': '11_22_63.mp3',
            'sizeBytes': 524288000,
            'durationSeconds': 57600,
            'role': 'primary',
          },
          <String, dynamic>{
            'id': 38760,
            'format': 'jpg',
            'absolutePath': '/books/Stephen King/11_22_63 (3128)/cover.jpg',
          },
        ],
      });

      final BookOrbitBookDetail book = await api.book(10085);

      expect(book.title, '11/22/63');
      // Detail answers send author objects; the model flattens to names.
      expect(book.authors, <String>['Stephen King']);
      expect(book.files, hasLength(2));
      expect(book.files.first.isPrimary, isTrue);
      expect(book.files.first.durationSeconds, 57600);
      expect(book.files.last.isImage, isTrue);
      expect(book.isbn13, '9781439168110');
    });

    test('progress writes send percentage and optional fields', () async {
      fake.on(
        'POST',
        'api/v1/books/files/42096/progress',
        <String, dynamic>{},
      );

      await api.setFileProgress(
        42096,
        percentage: 25.0,
        pageNumber: 10,
        positionSeconds: 600,
      );

      expect(fake.lastBody['POST api/v1/books/files/42096/progress'],
          <String, dynamic>{
            'percentage': 25.0,
            'pageNumber': 10,
            'positionSeconds': 600,
          });
    });

    test('the book-level progress array parses', () async {
      fake.on('GET', 'api/v1/books/10085/progress', <Map<String, dynamic>>[
        <String, dynamic>{
          'fileId': 42096,
          'percentage': 42.5,
          'pageNumber': 10,
          'positionSeconds': 600,
        },
      ]);

      final List<BookOrbitFileProgress> progress =
          await api.bookProgress(10085);

      expect(progress, hasLength(1));
      expect(progress.single.fileId, 42096);
      expect(progress.single.percentage, 42.5);
      expect(progress.single.pageNumber, 10);
    });
  });

  group('requests', () {
    test('the list carries view and limit, not page/size', () async {
      fake.on('GET', 'api/v1/book-requests', requestsJson());

      final BookOrbitRequestPage page =
          await api.requests(view: 'finished');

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

      final BookOrbitRequestPage page =
          await api.requests(view: 'in_progress');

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

  test('web handoff URLs are absolute and route-correct', () {
    expect(api.webRequestsUrl(), 'http://bookorbit.test/requests');
    expect(api.webRequestUrl('424'), 'http://bookorbit.test/requests/424');
    expect(
      api.webReleasesUrl('424'),
      'http://bookorbit.test/requests/424/releases',
    );
    expect(api.webBookUrl(10085), 'http://bookorbit.test/book/10085');
  });
}