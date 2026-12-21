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
}
