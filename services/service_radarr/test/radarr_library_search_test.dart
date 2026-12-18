import 'package:core_models/core_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_radarr/service_radarr.dart';
import 'package:service_radarr/src/home/movies_tab.dart';

void main() {
  const instance = Instance(
    id: 'radarr-test-1',
    name: 'Radarr Test',
    kind: ServiceKind.radarr,
    localUrl: 'http://localhost:7878',
    externalUrl: '',
    urlMode: UrlMode.auto,
    auth: InstanceAuthApiKey(apiKey: 'test-key'),
  );

  const movies = <RadarrMovie>[
    RadarrMovie(id: 1, title: 'Amélie', year: 2001),
    RadarrMovie(id: 2, title: 'Dune', year: 1984),
    RadarrMovie(id: 3, title: 'Dune', year: 2021),
    RadarrMovie(id: 4, title: 'The Matrix', sortTitle: 'matrix', year: 1999),
  ];

  Future<List<int>> search(String query) async {
    final container = ProviderContainer(
      overrides: [
        radarrMoviesProvider(instance).overrideWith((ref) async => movies),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(
      radarrFilteredMoviesProvider(instance),
      (_, __) {},
    );
    addTearDown(sub.close);
    container.read(radarrSearchQueryProvider(instance).notifier).state = query;
    await container.read(radarrMoviesProvider(instance).future);
    return container
        .read(radarrFilteredMoviesProvider(instance))
        .requireValue
        .map((RadarrMovie m) => m.id)
        .toList();
  }

  group('radarrFilteredMoviesProvider search', () {
    test('finds an accented title typed without accents', () async {
      expect(await search('amelie'), <int>[1]);
    });

    test('narrows by a trailing year', () async {
      expect(await search('dune 1984'), <int>[2]);
    });

    test('keeps everything without a query', () async {
      expect(await search(''), hasLength(4));
    });
  });

  test('the search index is only built while a query is active', () async {
    final container = ProviderContainer(
      overrides: [
        radarrMoviesProvider(instance).overrideWith((ref) async => movies),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(
      radarrFilteredMoviesProvider(instance),
      (_, __) {},
    );
    addTearDown(sub.close);
    await container.read(radarrMoviesProvider(instance).future);
    container.read(radarrFilteredMoviesProvider(instance));
    expect(container.exists(radarrSearchIndexProvider(instance)), isFalse);

    container.read(radarrSearchQueryProvider(instance).notifier).state = 'dune';
    container.read(radarrFilteredMoviesProvider(instance));
    expect(container.exists(radarrSearchIndexProvider(instance)), isTrue);
  });

  group('typing in the library search', () {
    Future<ProviderContainer> pumpTab(WidgetTester tester) async {
      final container = ProviderContainer(
        overrides: [
          radarrMoviesProvider(instance).overrideWith((ref) async => []),
          radarrLookupMovieProvider((instance, 'Du')).overrideWith((ref) => []),
          radarrLookupMovieProvider((instance, 'Dune')).overrideWith((ref) => []),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: MoviesTab(instance: instance)),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('the first character filters at once, the rest after a pause',
        (WidgetTester tester) async {
      final container = await pumpTab(tester);
      String query() => container.read(radarrSearchQueryProvider(instance));

      await tester.enterText(find.byType(SearchBar), 'D');
      expect(query(), 'D');

      await tester.enterText(find.byType(SearchBar), 'Du');
      expect(query(), 'D');
      await tester.pump(const Duration(milliseconds: 200));
      expect(query(), 'Du');
    });

    testWidgets('Add Movie opens with what was just typed',
        (WidgetTester tester) async {
      await pumpTab(tester);
      await tester.enterText(find.byType(SearchBar), 'Du');
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(find.byType(SearchBar), 'Dune');
      await tester.tap(find.widgetWithText(FloatingActionButton, 'Add Movie'));
      await tester.pumpAndSettle();

      expect(find.byType(AddMovieScreen), findsOneWidget);
      final SearchBar field = tester.widget<SearchBar>(
        find.descendant(
          of: find.byType(AddMovieScreen),
          matching: find.byType(SearchBar),
        ),
      );
      expect(field.controller?.text, 'Dune');
    });
  });
}
