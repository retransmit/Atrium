import 'dart:async';

import 'package:core_ui/core_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_bookorbit/service_bookorbit.dart';
import 'package:service_bookorbit/src/widgets/bookorbit_library_tab.dart';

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

  /// Runs one load-more call to completion under the fake-async zone: the
  /// load chain advances on timers that only [WidgetTester.pump] fires, so
  /// a bare await in the test body would wait forever. Pumps until the
  /// future resolves and returns its outcome.
  Future<IndicatorResult> runLoadMore(
    WidgetTester tester,
    BookOrbitLibraryTabState state,
  ) async {
    IndicatorResult? outcome;
    unawaited(
      state.loadMore().then((IndicatorResult value) => outcome = value),
    );
    for (int i = 0; i < 100 && outcome == null; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      outcome,
      isNotNull,
      reason: 'load-more did not complete within 100 pumps',
    );
    return outcome!;
  }

  testWidgets('a failed query shows its error, not the empty state', (
    WidgetTester tester,
  ) async {
    // No books/query answer is registered: the fake answers 404, the load
    // fails, and the grid must say so instead of passing the failure off
    // as an empty library.
    final FakeBookOrbit fake = FakeBookOrbit()
      ..on('GET', 'api/v1/libraries', librariesJson());
    await pumpTab(tester, fake);

    expect(find.text('No books loaded'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Nothing here'), findsNothing);
  });

  testWidgets('a successful empty library is not an error', (
    WidgetTester tester,
  ) async {
    final FakeBookOrbit fake = FakeBookOrbit()
      ..on('GET', 'api/v1/libraries', librariesJson())
      ..on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(items: const <Map<String, dynamic>>[], total: 0),
      );
    await pumpTab(tester, fake);

    expect(find.text('Nothing here'), findsOneWidget);
    expect(find.text('No books loaded'), findsNothing);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('retry after a failed query reloads the grid', (
    WidgetTester tester,
  ) async {
    final FakeBookOrbit fake = FakeBookOrbit()
      ..on('GET', 'api/v1/libraries', librariesJson());
    await pumpTab(tester, fake);
    expect(find.text('No books loaded'), findsOneWidget);

    // Fix the server side, then retry: the grid loads instead of staying
    // stuck on the error.
    fake.on(
      'POST',
      'api/v1/books/query',
      booksQueryJson(items: <Map<String, dynamic>>[bookJson()]),
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('No books loaded'), findsNothing);
    expect(find.text('11/22/63'), findsOneWidget);
  });

  testWidgets('a failed refresh keeps the books and says so', (
    WidgetTester tester,
  ) async {
    final FakeBookOrbit fake = FakeBookOrbit()
      ..on('GET', 'api/v1/libraries', librariesJson())
      ..on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(items: <Map<String, dynamic>>[bookJson()]),
      );
    await pumpTab(tester, fake);
    expect(find.text('11/22/63'), findsOneWidget);

    // The server starts refusing; a pull-to-refresh then fails.
    fake.failing.add('POST api/v1/books/query');
    await tester.fling(find.byType(GridView), const Offset(0, 400), 900);
    await tester.pumpAndSettle();

    // The books stay on screen and the failure is reported beside them,
    // instead of passing silently.
    expect(find.text('11/22/63'), findsOneWidget);
    expect(
      find.text('Refresh failed. Showing the books already loaded.'),
      findsOneWidget,
    );
    expect(find.text('No books loaded'), findsNothing);

    // Fixing the server and retrying reloads and clears the banner.
    fake.failing.remove('POST api/v1/books/query');
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('11/22/63'), findsOneWidget);
    expect(
      find.text('Refresh failed. Showing the books already loaded.'),
      findsNothing,
    );
  });

  testWidgets('a successful load-more keeps the refresh banner', (
    WidgetTester tester,
  ) async {
    final FakeBookOrbit fake = FakeBookOrbit()
      ..on('GET', 'api/v1/libraries', librariesJson())
      ..on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(
          items: <Map<String, dynamic>>[bookJson()],
          total: 3,
        ),
      );
    await pumpTab(tester, fake);
    expect(find.text('11/22/63'), findsOneWidget);

    // A failed refresh raises the banner ...
    fake.failing.add('POST api/v1/books/query');
    await tester.fling(find.byType(GridView), const Offset(0, 400), 900);
    await tester.pumpAndSettle();
    expect(
      find.text('Refresh failed. Showing the books already loaded.'),
      findsOneWidget,
    );

    // ... and a successful load-more must not retire it: it never
    // reloaded page 0, so the refresh is still failed.
    fake.failing.remove('POST api/v1/books/query');
    final BookOrbitLibraryTabState state =
        tester.state<BookOrbitLibraryTabState>(
      find.byType(BookOrbitLibraryTab),
    );
    expect(await runLoadMore(tester, state), IndicatorResult.success);
    await tester.pumpAndSettle();
    expect(
      find.text('Refresh failed. Showing the books already loaded.'),
      findsOneWidget,
    );
  });

  testWidgets(
      'a failed load-more reports the page and keeps books and '
      'cursor', (WidgetTester tester) async {
    final FakeBookOrbit fake = FakeBookOrbit()
      ..on('GET', 'api/v1/libraries', librariesJson())
      ..on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(
          items: <Map<String, dynamic>>[bookJson()],
          total: 3,
        ),
      );
    await pumpTab(tester, fake);
    expect(find.text('11/22/63'), findsOneWidget);

    final BookOrbitLibraryTabState state =
        tester.state<BookOrbitLibraryTabState>(
      find.byType(BookOrbitLibraryTab),
    );

    // The next page fails: the outcome is reported to the footer, and the
    // books and the page cursor survive so the page can be retried.
    fake.failing.add('POST api/v1/books/query');
    expect(await runLoadMore(tester, state), IndicatorResult.fail);
    await tester.pumpAndSettle();
    expect(find.text('11/22/63'), findsOneWidget);

    // Fixing the server: the retry asks for the same page again (the
    // cursor did not advance on the failure) and appends what it gets.
    fake.failing.remove('POST api/v1/books/query');
    expect(await runLoadMore(tester, state), IndicatorResult.success);
    await tester.pumpAndSettle();
    final Map<String, dynamic> body = fake.lastBody['POST api/v1/books/query']!;
    expect((body['pagination'] as Map<String, dynamic>)['page'], 1);
    expect(find.text('11/22/63'), findsNWidgets(2));
  });

  testWidgets('the library pane carries the add action', (
    WidgetTester tester,
  ) async {
    final FakeBookOrbit fake = FakeBookOrbit()
      ..on('GET', 'api/v1/libraries', librariesJson())
      ..on(
        'POST',
        'api/v1/books/query',
        booksQueryJson(items: const <Map<String, dynamic>>[], total: 0),
      )
      ..on('GET', 'api/v1/auth/me', <String, dynamic>{
        'id': 1,
        'username': 'demo',
        'isSuperuser': false,
        'permissions': <String>['book_request_access'],
      });
    await pumpTab(tester, fake);

    // The Sonarr/Radarr convention: the add button floats over the pane.
    expect(find.text('Add book'), findsOneWidget);

    await tester.tap(find.text('Add book'));
    await tester.pumpAndSettle();

    // The same sheet the requests pane opens.
    expect(find.text('New book request'), findsOneWidget);
  });
}
