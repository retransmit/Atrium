import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_bookorbit/service_bookorbit.dart';
import 'package:service_bookorbit/src/widgets/bookorbit_requests_tab.dart';

import 'support/fake_bookorbit.dart';

void main() {
  Future<void> pumpTab(WidgetTester tester, FakeBookOrbit fake) async {
    final Dio dio = fakeBookOrbitDio(fake);
    attachBookOrbitSession(dio, bookorbitTestInstance.auth);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        bookorbitApiProvider(bookorbitTestInstance).overrideWith(
          (_) async => BookOrbitApi(dio),
        ),
        // The tab's two list providers poll every 10s while watched, and a
        // pending poll timer outlives the test body; these overrides answer
        // once and stay quiet.
        bookorbitRequestsProvider(
          (instance: bookorbitTestInstance, view: 'needs_action'),
        ).overrideWith(
          (Ref ref) async => BookOrbitRequestPage.fromJson(requestsJson()),
        ),
        bookorbitRequestSummaryProvider(bookorbitTestInstance).overrideWith(
          (Ref ref) async => const BookOrbitRequestSummary(
            pending: 1,
            allTotal: 1,
          ),
        ),
      ],
      // A refusal from the fake is final here; the retry backoff would
      // only delay the assertions.
      retry: (int retryCount, Object error) => null,
    );
    addTearDown(container.dispose);
    addTearDown(() => dio.close(force: true));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: BookOrbitRequestsTab(instance: bookorbitTestInstance),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a superuser files with a destination library',
      (WidgetTester tester) async {
    final FakeBookOrbit fake = FakeBookOrbit();
    fake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
      'isSuperuser': true,
      'permissions': <String>['book_request_access'],
    });
    fake.on('GET', 'api/v1/libraries', librariesJson());
    fake.on(
        'GET', 'api/v1/book-requests/default-destinations', <String, dynamic>{
      'ebook': <String, dynamic>{
        'libraryId': 6,
        'libraryName': 'Audio and Books',
      },
      'audiobook': <String, dynamic>{'libraryId': 6},
    });
    fake.on('GET', 'api/v1/book-requests', requestsJson());
    fake.on('GET', 'api/v1/book-requests/summary', <String, dynamic>{
      'pending': 1,
      'active': 0,
      'mine': 0,
      'mineTotal': 0,
      'allTotal': 1,
    });
    fake.on('POST', 'api/v1/book-requests', <String, dynamic>{
      'request': requestJson(id: 999),
      'subscribed': false,
    });

    await pumpTab(tester, fake);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // A superuser's requests are approved without review, so the sheet
    // demands a destination, pre-selected from the server's default.
    expect(find.text('Destination library *'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Dune');
    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();

    final Map<String, dynamic>? body =
        fake.lastBody['POST api/v1/book-requests'];
    expect(body, isNotNull);
    expect(body!['title'], 'Dune');
    expect(body['targetLibraryId'], 6);
  });

  testWidgets('the picker offers every library the account can reach',
      (WidgetTester tester) async {
    final FakeBookOrbit fake = FakeBookOrbit();
    fake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
      'isSuperuser': false,
      'permissions': <String>['book_request_auto_approve'],
    });
    fake.on('GET', 'api/v1/libraries', librariesJson());
    fake.on(
        'GET', 'api/v1/book-requests/default-destinations', <String, dynamic>{
      'ebook': <String, dynamic>{'libraryId': 6},
    });
    fake.on('GET', 'api/v1/book-requests', requestsJson());
    fake.on('GET', 'api/v1/book-requests/summary', <String, dynamic>{
      'pending': 1,
      'active': 0,
      'mine': 0,
      'mineTotal': 0,
      'allTotal': 1,
    });
    fake.on('POST', 'api/v1/book-requests', <String, dynamic>{
      'request': requestJson(id: 998),
      'subscribed': false,
    });

    await pumpTab(tester, fake);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    // The auto-approve permission alone triggers the picker.
    expect(find.text('Destination library *'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comics').last);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, 'Dune');
    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();

    final Map<String, dynamic>? body =
        fake.lastBody['POST api/v1/book-requests'];
    expect(body, isNotNull);
    expect(body!['targetLibraryId'], 7);
  });

  testWidgets('a plain account does not see the destination picker',
      (WidgetTester tester) async {
    final FakeBookOrbit fake = FakeBookOrbit();
    fake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 2,
      'username': 'reader',
      'permissions': <String>['book_request_access'],
    });
    fake.on('GET', 'api/v1/book-requests', requestsJson());
    fake.on('GET', 'api/v1/book-requests/summary', <String, dynamic>{
      'pending': 1,
      'active': 0,
      'mine': 0,
      'mineTotal': 0,
      'allTotal': 1,
    });
    fake.on('POST', 'api/v1/book-requests', <String, dynamic>{
      'request': requestJson(id: 997),
      'subscribed': false,
    });

    await pumpTab(tester, fake);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('Destination library *'), findsNothing);

    await tester.enterText(find.byType(TextFormField).first, 'Dune');
    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();

    final Map<String, dynamic>? body =
        fake.lastBody['POST api/v1/book-requests'];
    expect(body, isNotNull);
    expect(body!.containsKey('targetLibraryId'), isFalse);
  });

  testWidgets('a pair filing reads the server\'s nested envelope',
      (WidgetTester tester) async {
    final FakeBookOrbit fake = FakeBookOrbit();
    fake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
      'isSuperuser': true,
      'permissions': <String>['book_request_access'],
    });
    fake.on('GET', 'api/v1/libraries', librariesJson());
    fake.on(
        'GET', 'api/v1/book-requests/default-destinations', <String, dynamic>{
      'ebook': <String, dynamic>{'libraryId': 6},
    });
    fake.on('GET', 'api/v1/book-requests', requestsJson());
    fake.on('GET', 'api/v1/book-requests/summary', <String, dynamic>{
      'pending': 1,
      'allTotal': 1,
    });
    // The server nests each filed half - {ebook: {request, subscribed},
    // audiobook: {...}} - not a list of records. A flat list answer was
    // how a real pair filing read as "not a BookOrbit record" once.
    fake.on('POST', 'api/v1/book-requests/pairs', <String, dynamic>{
      'ebook': <String, dynamic>{
        'request': requestJson(id: 901),
        'subscribed': false,
      },
      'audiobook': <String, dynamic>{
        'request': requestJson(id: 902, mediaKind: 'audiobook'),
        'subscribed': false,
      },
    });

    await pumpTab(tester, fake);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Both'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Files one ebook and one audiobook'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextFormField).first, 'Dune');
    // The pair helper text makes the form taller than the test viewport's
    // capped sheet; scroll the button into view the way a user would.
    await tester.ensureVisible(find.text('Request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();

    final Map<String, dynamic>? body =
        fake.lastBody['POST api/v1/book-requests/pairs'];
    expect(body, isNotNull);
    expect(body!['title'], 'Dune');
    final Map<String, dynamic> ebook = body['ebook']! as Map<String, dynamic>;
    final Map<String, dynamic> audio =
        body['audiobook']! as Map<String, dynamic>;
    expect(ebook['targetLibraryId'], 6);
    expect(audio['targetLibraryId'], 6);
    // The nested envelope parsed: the sheet popped in success, so its
    // Request button is gone with the sheet.
    expect(find.text('Request'), findsNothing);
  });
}
