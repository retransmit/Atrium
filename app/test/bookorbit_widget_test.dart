import 'dart:async';

import 'package:atrium/src/dashboard/widgets/bookorbit_widget.dart';
import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_bookorbit/service_bookorbit.dart';

const Instance _instance = Instance(
  id: 'bookorbit-1',
  name: 'Home Books',
  kind: ServiceKind.bookorbit,
  localUrl: 'http://books.local',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.apiKey(apiKey: 'dashboard-test-key'),
);

BookOrbitRequest _request({
  required String id,
  required String title,
  required String status,
  String mediaKind = 'ebook',
  String coverUrl = '',
  int? matchedBookId,
  int? targetBookId,
  DateTime? createdAt,
  DateTime? completedAt,
}) =>
    BookOrbitRequest(
      id: id,
      title: title,
      status: status,
      mediaKind: mediaKind,
      coverUrl: coverUrl,
      matchedBookId: matchedBookId,
      targetBookId: targetBookId,
      createdAt: createdAt,
      completedAt: completedAt,
    );

BookOrbitBookSummary _book({
  required int id,
  required String title,
  DateTime? addedAt,
  bool hasIssue = false,
}) =>
    BookOrbitBookSummary(
      id: id,
      title: title,
      addedAt: addedAt,
      hasIssue: hasIssue,
    );

final DateTime _base = DateTime(2026, 12, 21, 12);

final BookOrbitRequestPage _page = BookOrbitRequestPage(
  items: <BookOrbitRequest>[
    _request(
      id: '1',
      title: 'Break em Up',
      status: 'pending',
      targetBookId: 7,
      createdAt: _base.subtract(const Duration(days: 1)),
    ),
    _request(
      id: '2',
      title: 'Chromebook 2',
      status: 'downloading',
      coverUrl: 'https://books.local/api/v1/books/9/cover',
      createdAt: _base.subtract(const Duration(hours: 3)),
    ),
    _request(
      id: '3',
      title: 'Pathfinder Box',
      status: 'available',
      mediaKind: 'audiobook',
      matchedBookId: 42,
      createdAt: _base.subtract(const Duration(days: 4)),
      completedAt: _base.subtract(const Duration(hours: 5)),
    ),
  ],
  total: 3,
);

/// What the recently-added query answers: the library's newest additions,
/// sourced from the book query rather than the request pipeline.
final BookOrbitBookPage _addedPage = BookOrbitBookPage(
  items: <BookOrbitBookSummary>[
    _book(
      id: 42,
      title: 'Pathfinder Box',
      addedAt: _base.subtract(const Duration(hours: 5)),
    ),
  ],
  total: 1,
);

Future<void> _pump(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AtriumTheme.light(null),
        home: const Scaffold(
          body: DashboardBookOrbitWidget(instances: <Instance>[_instance]),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('shows recent requests and recently added books', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance)
            .overrideWith((_) async => _page),
        bookorbitRecentlyAddedProvider(_instance)
            .overrideWith((_) async => _addedPage),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    expect(find.text('Recent book requests'), findsOneWidget);
    expect(find.text('Recent books'), findsOneWidget);
    // Every request shows under Recent book requests.
    expect(find.text('Chromebook 2'), findsOneWidget);
    expect(find.text('Break em Up'), findsOneWidget);
    // The poster line carries the status under Recent book requests.
    expect(find.text('Downloading'), findsOneWidget);
    expect(find.text('Awaiting approval'), findsOneWidget);
    // The available book also lands under Recent books, sourced from the
    // library query rather than the request row.
    expect(find.text('Pathfinder Box'), findsNWidgets(2));
    expect(find.text('Available'), findsOneWidget);
    // A request carrying its own cover URL renders artwork (a matched book
    // may add a second once the api resolves); the rest fall back to the
    // format icon.
    expect(find.byType(AtriumNetworkImage), findsWidgets);
  });

  testWidgets('labels recently added entries book or magazine', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance).overrideWith(
          (_) async => BookOrbitRequestPage(
            items: const <BookOrbitRequest>[],
            total: 0,
          ),
        ),
        bookorbitRecentlyAddedProvider(_instance).overrideWith(
          (_) async => BookOrbitBookPage(
            items: <BookOrbitBookSummary>[
              _book(id: 51, title: 'Plain Book'),
              _book(id: 52, title: 'February 2017', hasIssue: true),
              _book(
                id: 53,
                title: 'Dated Book',
                addedAt: _base.subtract(const Duration(hours: 5)),
              ),
            ],
            total: 3,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    // The board's video rows label each tile with its kind (Movie,
    // Series); the books row does the same. An entry carrying issue data
    // is a magazine; without an add time the label stands alone.
    expect(find.text('Book'), findsOneWidget);
    expect(find.text('Magazine'), findsOneWidget);
    expect(find.textContaining('Book ·'), findsOneWidget);
  });

  testWidgets('says so when there are no requests or books', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance).overrideWith(
          (_) async => BookOrbitRequestPage(
            items: const <BookOrbitRequest>[],
            total: 0,
          ),
        ),
        bookorbitRecentlyAddedProvider(_instance).overrideWith(
          (_) async => BookOrbitBookPage(
            items: const <BookOrbitBookSummary>[],
            total: 0,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    expect(find.text('No book requests yet'), findsOneWidget);
  });

  testWidgets(
      'recently added books come from their own query, not the newest '
      'filings', (WidgetTester tester) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance).overrideWith(
          (_) async => BookOrbitRequestPage(
            items: <BookOrbitRequest>[
              _request(
                id: '10',
                title: 'Fresh Pending',
                status: 'pending',
                createdAt: _base,
              ),
            ],
            total: 1,
          ),
        ),
        bookorbitRecentlyAddedProvider(_instance).overrideWith(
          (_) async => BookOrbitBookPage(
            items: <BookOrbitBookSummary>[
              _book(
                id: 11,
                title: 'Old Addition',
                addedAt: _base.subtract(const Duration(days: 8)),
              ),
            ],
            total: 1,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    // The book was added days ago but still shows even though the newest
    // filings are all pending: the two sections query separately, so the
    // page of newest requests cannot hide an older addition.
    expect(find.text('Old Addition'), findsOneWidget);
    expect(find.text('Fresh Pending'), findsOneWidget);
    // Its poster line is the add time, not a status label.
    expect(find.text('Available'), findsNothing);
  });

  testWidgets('one collection failing does not mask the other', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      // No retry: the error is the state under test, and riverpod's default
      // retry timer would outlive the test.
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance)
            .overrideWith((_) async => _page),
        bookorbitRecentlyAddedProvider(_instance)
            .overrideWith((_) async => throw Exception('boom')),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    // The recently-added collection shows its own error and retry instead of
    // the misleading "Nothing added yet", and the requests collection that
    // loaded fine stays visible beside it.
    expect(find.text('Exception: boom'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Nothing added yet'), findsNothing);
    expect(find.text('Chromebook 2'), findsOneWidget);
    expect(find.text('Recent books'), findsOneWidget);
  });

  testWidgets('an empty collection beside a failed one shows both states', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      // No retry: the error is the state under test, and riverpod's default
      // retry timer would outlive the test.
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance).overrideWith(
          (_) async => BookOrbitRequestPage(
            items: const <BookOrbitRequest>[],
            total: 0,
          ),
        ),
        bookorbitRecentlyAddedProvider(_instance).overrideWith(
          (_) async => throw Exception('boom'),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    // Both lists are empty, but the states differ: the requests collection
    // settled empty and says so on its own line, while the failed
    // recently-added collection shows its error and retry. One global error
    // must not stand in for both, and the empty collection must not
    // masquerade as failed.
    expect(find.text('No book requests yet'), findsOneWidget);
    expect(find.text('Exception: boom'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Nothing added yet'), findsNothing);
    expect(find.text('Recent book requests'), findsOneWidget);
    expect(find.text('Recent books'), findsOneWidget);
  });

  testWidgets('a loading collection does not hide the other collection', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      // No retry: the error is the state under test, and riverpod's default
      // retry timer would outlive the test.
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        // Never settles: the requests collection stays in its loading state.
        bookorbitRecentActivityProvider(_instance).overrideWith(
          (_) => Completer<BookOrbitRequestPage>().future,
        ),
        bookorbitRecentlyAddedProvider(_instance).overrideWith(
          (_) async => throw Exception('boom'),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    // The spinner and the failure render side by side instead of one global
    // spinner hiding the error until the sibling settles.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Exception: boom'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('posters from a healthy instance survive a failed sibling', (
    WidgetTester tester,
  ) async {
    const Instance second = Instance(
      id: 'bookorbit-2',
      name: 'BookOrbit B',
      kind: ServiceKind.bookorbit,
      localUrl: 'https://books.example.test',
      externalUrl: '',
      urlMode: UrlMode.forceLocal,
      auth: InstanceAuth.userPass(username: 'other', password: 'other'),
    );
    final ProviderContainer container = ProviderContainer(
      // No retry: the error is the state under test, and riverpod's default
      // retry timer would outlive the test.
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        // Instance A answers both collections; instance B fails both.
        bookorbitRecentActivityProvider(_instance)
            .overrideWith((_) async => _page),
        bookorbitRecentlyAddedProvider(_instance)
            .overrideWith((_) async => _addedPage),
        bookorbitRecentActivityProvider(second)
            .overrideWith((_) async => throw Exception('boom')),
        bookorbitRecentlyAddedProvider(second)
            .overrideWith((_) async => throw Exception('boom')),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            // The board nests cards in a scrollable, so a card gets its
            // content height there; mirror that here - two collections
            // side by side with their indicators are taller than a bare
            // Scaffold viewport.
            body: ListView(
              children: <Widget>[
                DashboardBookOrbitWidget(
                  instances: const <Instance>[_instance, second],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Both collections keep A's posters beside the error row B earned -
    // the failure narrows the view instead of replacing healthy content.
    expect(find.text('Chromebook 2'), findsOneWidget);
    // Pathfinder Box is an activity row AND an added book: it shows under
    // both collections, exactly as the first test pins.
    expect(find.text('Pathfinder Box'), findsNWidgets(2));
    expect(find.text('Exception: boom'), findsNWidgets(2));
    expect(find.text('Retry'), findsNWidgets(2));
  });

  testWidgets(
      'retrying a failed collection shows the spinner, not the stale error',
      (WidgetTester tester) async {
    final Completer<BookOrbitRequestPage> gate =
        Completer<BookOrbitRequestPage>();
    bool firstAttempt = true;
    final ProviderContainer container = ProviderContainer(
      // No retry: the error is the state under test, and riverpod's default
      // retry timer would outlive the test.
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance).overrideWith(
          (_) {
            if (firstAttempt) {
              firstAttempt = false;
              throw Exception('boom');
            }
            return gate.future;
          },
        ),
        bookorbitRecentlyAddedProvider(_instance)
            .overrideWith((_) async => _addedPage),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);
    expect(find.text('Exception: boom'), findsOneWidget);

    // Tap Retry: the reload hangs behind the gate, so the collection shows
    // its spinner even while riverpod still carries the prior error.
    await tester.tap(find.text('Retry').first);
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Exception: boom'), findsNothing);

    gate.completeError(Exception('still down'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Exception: still down'), findsOneWidget);
  });

  testWidgets(
      'a retry after a failed reload shows the spinner, not the stale '
      'error beside the retained posters', (WidgetTester tester) async {
    // Attempt 1 succeeds; attempts 2 and 3 hang behind their own gates.
    final List<Completer<BookOrbitRequestPage>> gates =
        <Completer<BookOrbitRequestPage>>[
      Completer<BookOrbitRequestPage>(),
      Completer<BookOrbitRequestPage>(),
    ];
    int attempt = 0;
    final ProviderContainer container = ProviderContainer(
      // No retry: the error is the state under test, and riverpod's default
      // retry timer would outlive the test.
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance).overrideWith((_) {
          attempt++;
          if (attempt == 1) {
            return Future<BookOrbitRequestPage>.value(_page);
          }
          return gates[attempt - 2].future;
        }),
        bookorbitRecentlyAddedProvider(_instance)
            .overrideWith((_) async => _addedPage),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);
    expect(find.text('Chromebook 2'), findsOneWidget);

    // A board refresh (the same invalidate the Retry buttons run) reloads
    // and fails.
    container.invalidate(bookorbitRecentActivityProvider(_instance));
    await tester.pump();
    gates[0].completeError(Exception('down'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Exception: down'), findsOneWidget);

    // Tapping Retry starts the reload: riverpod carries the prior value
    // and the prior error onto the reload state, so the loading flag has
    // to count this state - the spinner replaces the stale error row.
    await tester.tap(find.text('Retry').first);
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Exception: down'), findsNothing);
    // The posters riverpod kept stay visible beside the spinner.
    expect(find.text('Chromebook 2'), findsOneWidget);

    gates[1].completeError(Exception('still down'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Exception: still down'), findsOneWidget);
  });

  testWidgets(
      'a failed instance keeps its error row beside a loading sibling '
      'spinner in the same collection', (WidgetTester tester) async {
    const Instance second = Instance(
      id: 'bookorbit-2',
      name: 'BookOrbit B',
      kind: ServiceKind.bookorbit,
      localUrl: 'https://books.example.test',
      externalUrl: '',
      urlMode: UrlMode.forceLocal,
      auth: InstanceAuth.userPass(username: 'other', password: 'other'),
    );
    final ProviderContainer container = ProviderContainer(
      // No retry: the error is the state under test, and riverpod's default
      // retry timer would outlive the test.
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        // Instance A's requests never settle; instance B's requests fail.
        bookorbitRecentActivityProvider(_instance).overrideWith(
          (_) => Completer<BookOrbitRequestPage>().future,
        ),
        bookorbitRecentActivityProvider(second).overrideWith(
          (_) async => throw Exception('boom'),
        ),
        bookorbitRecentlyAddedProvider(_instance)
            .overrideWith((_) async => _addedPage),
        bookorbitRecentlyAddedProvider(second)
            .overrideWith((_) async => _addedPage),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            // Mirror the board: the card gets its content height in a
            // scrollable, and two indicators plus rows are taller than a
            // bare Scaffold viewport.
            body: ListView(
              children: <Widget>[
                DashboardBookOrbitWidget(
                  instances: const <Instance>[_instance, second],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // The spinner belongs to instance A's pending load and the error row
    // to instance B's settled failure: both render together instead of
    // the loading sibling masking the failure until it settles.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Exception: boom'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets(
      'a reload of a settled-empty collection shows the spinner '
      'instead of the idle row', (WidgetTester tester) async {
    final Completer<BookOrbitRequestPage> gate =
        Completer<BookOrbitRequestPage>();
    bool firstAttempt = true;
    final ProviderContainer container = ProviderContainer(
      // No retry: the error is the state under test, and riverpod's default
      // retry timer would outlive the test.
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance).overrideWith((_) {
          if (firstAttempt) {
            firstAttempt = false;
            return Future<BookOrbitRequestPage>.value(
              BookOrbitRequestPage(
                items: const <BookOrbitRequest>[],
                total: 0,
              ),
            );
          }
          return gate.future;
        }),
        bookorbitRecentlyAddedProvider(_instance).overrideWith(
          (_) async => BookOrbitBookPage(
            items: const <BookOrbitBookSummary>[],
            total: 0,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);
    // Both collections settled empty: the single idle row.
    expect(find.text('No book requests yet'), findsOneWidget);
    expect(find.text('Nothing added yet'), findsNothing);

    // A board refresh reloads the requests collection: it has not settled,
    // so the spinner replaces the idle row instead of the row pretending
    // the reload finished.
    container.invalidate(bookorbitRecentActivityProvider(_instance));
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('No book requests yet'), findsNothing);
    expect(find.text('Nothing added yet'), findsOneWidget);

    gate.complete(BookOrbitRequestPage(
      items: const <BookOrbitRequest>[],
      total: 0,
    ));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('No book requests yet'), findsOneWidget);
    expect(find.text('Nothing added yet'), findsNothing);
  });

  group('two instances', () {
    BookOrbitRequestPage emptyRequests() =>
        const BookOrbitRequestPage(items: <BookOrbitRequest>[], total: 0);

    Future<void> pumpPair(WidgetTester tester, Instance second) async {
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          for (final Instance i in <Instance>[_instance, second]) ...<Override>[
            bookorbitRecentActivityProvider(i)
                .overrideWith((_) async => emptyRequests()),
            bookorbitRecentlyAddedProvider(i)
                .overrideWith((_) async => _addedPage),
          ],
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: ListView(
                children: <Widget>[
                  DashboardBookOrbitWidget(
                    instances: <Instance>[_instance, second],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('on one server list each added book once', (
      WidgetTester tester,
    ) async {
      // Two accounts on the same server (a password login beside an API
      // key) both see the shared library: one book, one poster.
      await pumpPair(
        tester,
        _instance.copyWith(
          id: 'bookorbit-1-key',
          auth: const InstanceAuth.userPass(username: 'me', password: 'pw'),
        ),
      );
      expect(find.text('Pathfinder Box'), findsOneWidget);
    });

    testWidgets('on two servers keep the same book id apart', (
      WidgetTester tester,
    ) async {
      // Book ids are per server: id 42 on another server is another book.
      await pumpPair(
        tester,
        _instance.copyWith(
          id: 'bookorbit-2',
          localUrl: 'https://books.example.test',
        ),
      );
      expect(find.text('Pathfinder Box'), findsNWidgets(2));
    });

    testWidgets('sharing a LAN address but not a server keep their books', (
      WidgetTester tester,
    ) async {
      // Two sites can reuse one private address while the app reaches each
      // through its own external URL: those are two servers, not one.
      await pumpPair(
        tester,
        _instance.copyWith(
          id: 'bookorbit-away',
          externalUrl: 'https://books.away.example',
          urlMode: UrlMode.forceExternal,
        ),
      );
      expect(find.text('Pathfinder Box'), findsNWidgets(2));
    });
  });

  testWidgets('the Recent books Retry asks the library again', (
    WidgetTester tester,
  ) async {
    bool firstAttempt = true;
    final ProviderContainer container = ProviderContainer(
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance).overrideWith(
          (_) async =>
              const BookOrbitRequestPage(items: <BookOrbitRequest>[], total: 0),
        ),
        bookorbitRecentlyAddedProvider(_instance).overrideWith((_) async {
          if (firstAttempt) {
            firstAttempt = false;
            throw Exception('boom');
          }
          return _addedPage;
        }),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);
    expect(find.text('Pathfinder Box'), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Pathfinder Box'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });
}
