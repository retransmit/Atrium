import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_bookorbit/service_bookorbit.dart';
import 'package:service_bookorbit/src/widgets/bookorbit_library_tab.dart';

import 'support/fake_bookorbit.dart';

/// The bookshelf (collection) surface: the shelf strip above the library
/// grid, and the collection screen a shelf opens.
void main() {
  Future<void> pumpTab(WidgetTester tester, FakeBookOrbit fake) async {
    final Dio dio = fakeBookOrbitDio(fake);
    attachBookOrbitSession(dio, bookorbitTestInstance.auth);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        bookorbitApiProvider(bookorbitTestInstance).overrideWith(
          (_) async => BookOrbitApi(dio),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(() => dio.close(force: true));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: BookOrbitLibraryTab(instance: bookorbitTestInstance),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  FakeBookOrbit baseFake() => FakeBookOrbit()
    ..on('GET', 'api/v1/libraries', librariesJson())
    ..on(
      'POST',
      'api/v1/books/query',
      booksQueryJson(items: const <Map<String, dynamic>>[]),
    );

  testWidgets('the shelf strip lists the instance bookshelves', (
    WidgetTester tester,
  ) async {
    final FakeBookOrbit fake = baseFake()
      ..on('GET', 'api/v1/collections', collectionsJson());
    await pumpTab(tester, fake);

    expect(find.text('Bookshelves'), findsOneWidget);
    expect(find.text('Reading now'), findsOneWidget);
    expect(find.text('Favorites'), findsOneWidget);
    // The tile carries the count, pluralised.
    expect(find.text('2 books'), findsOneWidget);
    expect(find.text('1 book'), findsOneWidget);
  });

  testWidgets('the shelf strip is hidden when there are no bookshelves', (
    WidgetTester tester,
  ) async {
    final FakeBookOrbit fake = baseFake()
      ..on('GET', 'api/v1/collections', <Map<String, dynamic>>[]);
    await pumpTab(tester, fake);

    expect(find.text('Bookshelves'), findsNothing);
  });

  testWidgets('a failing collections list hides the strip, not the grid', (
    WidgetTester tester,
  ) async {
    // No collections answer is registered: the fake answers 404. The strip
    // must stay hidden and the library grid must still load.
    final FakeBookOrbit fake = baseFake()
      ..on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(
          items: <Map<String, dynamic>>[bookJson(title: 'Dune')],
        ),
      );
    await pumpTab(tester, fake);

    expect(find.text('Bookshelves'), findsNothing);
    expect(find.text('Dune'), findsOneWidget);
  });

  testWidgets('pull-to-refresh refreshes the shelf strip', (
    WidgetTester tester,
  ) async {
    final FakeBookOrbit fake = baseFake()
      ..on('GET', 'api/v1/collections', collectionsJson())
      ..on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(items: <Map<String, dynamic>>[bookJson()]),
      );
    await pumpTab(tester, fake);
    expect(find.text('Reading now'), findsOneWidget);

    // A shelf is created on the web; the next collections answer has it.
    fake.on('GET', 'api/v1/collections', <Map<String, dynamic>>[
      ...collectionsJson(),
      <String, dynamic>{'id': 3, 'name': 'Winter reads'},
    ]);
    await tester.fling(find.byType(GridView), const Offset(0, 400), 900);
    await tester.pumpAndSettle();

    // The strip re-asked: the new shelf shows without a remount, and the
    // shelves it already had stay.
    expect(find.text('Winter reads'), findsOneWidget);
    expect(find.text('Reading now'), findsOneWidget);
  });

  testWidgets('a pull-to-refresh brings back a strip a failed list hid', (
    WidgetTester tester,
  ) async {
    final FakeBookOrbit fake = baseFake()
      ..on('GET', 'api/v1/collections', collectionsJson())
      ..on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(items: <Map<String, dynamic>>[bookJson()]),
      )
      ..failing.add('GET api/v1/collections');
    await pumpTab(tester, fake);
    // The 500 keeps the strip hidden; the grid still loads.
    expect(find.text('Bookshelves'), findsNothing);
    expect(find.text('11/22/63'), findsOneWidget);

    // The server recovers; a pull-to-refresh re-asks for the list.
    fake.failing.remove('GET api/v1/collections');
    await tester.fling(find.byType(GridView), const Offset(0, 400), 900);
    await tester.pumpAndSettle();

    expect(find.text('Bookshelves'), findsOneWidget);
    expect(find.text('Reading now'), findsOneWidget);
  });

  testWidgets('a refresh that fails hides the strip, stale shelves and all', (
    WidgetTester tester,
  ) async {
    final FakeBookOrbit fake = baseFake()
      ..on('GET', 'api/v1/collections', collectionsJson())
      ..on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(items: <Map<String, dynamic>>[bookJson()]),
      );
    await pumpTab(tester, fake);
    expect(find.text('Bookshelves'), findsOneWidget);
    expect(find.text('Reading now'), findsOneWidget);

    // The server starts 5xx-ing; a pull-to-refresh re-asks for the list.
    fake.failing.add('GET api/v1/collections');
    await tester.fling(find.byType(GridView), const Offset(0, 400), 900);
    await tester.pumpAndSettle();

    // The strip hides when the call fails: a failed refresh must not leave
    // the previous shelves on screen as if they were still current.
    expect(find.text('Bookshelves'), findsNothing);
    expect(find.text('Reading now'), findsNothing);
    // The grid itself is untouched by the failed strip call.
    expect(find.text('11/22/63'), findsOneWidget);
  });

  testWidgets('tapping a shelf opens its books', (WidgetTester tester) async {
    final FakeBookOrbit fake = baseFake()
      ..on('GET', 'api/v1/collections', collectionsJson())
      ..on(
        'GET',
        'api/v1/collections/1/books',
        booksQueryJson(
          items: <Map<String, dynamic>>[bookJson(title: 'Dune')],
        ),
      );
    await pumpTab(tester, fake);

    await tester.tap(find.text('Reading now'));
    await tester.pumpAndSettle();

    // The collection screen shows the shelf's own book.
    expect(find.text('Dune'), findsOneWidget);
    // ...and an empty shelf says so rather than showing the library copy.
  });

  testWidgets('an empty bookshelf says so', (WidgetTester tester) async {
    final FakeBookOrbit fake = baseFake()
      ..on('GET', 'api/v1/collections', collectionsJson())
      ..on(
        'GET',
        'api/v1/collections/2/books',
        booksQueryJson(items: const <Map<String, dynamic>>[], total: 0),
      );
    await pumpTab(tester, fake);

    // 'Favorites' is the second shelf (id 2), which holds no books here.
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();

    expect(find.text('This bookshelf is empty'), findsOneWidget);
  });
}
