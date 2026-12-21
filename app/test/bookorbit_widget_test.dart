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

/// What the separate downloads query answers: the available rows only.
final BookOrbitRequestPage _downloadsPage = BookOrbitRequestPage(
  items: <BookOrbitRequest>[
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
  testWidgets('shows recent requests and recent downloads', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        bookorbitRecentActivityProvider(_instance)
            .overrideWith((_) async => _page),
        bookorbitRecentDownloadsProvider(_instance)
            .overrideWith((_) async => _downloadsPage),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    expect(find.text('Recent requests'), findsOneWidget);
    expect(find.text('Recent downloads'), findsOneWidget);
    // Every request shows under Recent requests.
    expect(find.text('Chromebook 2'), findsOneWidget);
    expect(find.text('Break em Up'), findsOneWidget);
    // The poster line carries the status under Recent requests.
    expect(find.text('Downloading'), findsOneWidget);
    expect(find.text('Awaiting approval'), findsOneWidget);
    // The available one also lands under Recent downloads.
    expect(find.text('Pathfinder Box'), findsNWidgets(2));
    expect(find.text('Available'), findsOneWidget);
    // A request carrying its own cover URL renders artwork (a matched book
    // may add a second once the api resolves); the rest fall back to the
    // format icon.
    expect(find.byType(AtriumNetworkImage), findsWidgets);
  });

  testWidgets('says so when there are no requests', (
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
        bookorbitRecentDownloadsProvider(_instance).overrideWith(
          (_) async => BookOrbitRequestPage(
            items: const <BookOrbitRequest>[],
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
      'recent downloads come from their own query, not the newest filings', (
    WidgetTester tester,
  ) async {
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
        bookorbitRecentDownloadsProvider(_instance).overrideWith(
          (_) async => BookOrbitRequestPage(
            items: <BookOrbitRequest>[
              _request(
                id: '11',
                title: 'Old Landing',
                status: 'available',
                createdAt: _base.subtract(const Duration(days: 9)),
                completedAt: _base.subtract(const Duration(days: 8)),
              ),
            ],
            total: 1,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    // The download landed days ago but still shows even though the newest
    // filings are all pending: the two sections query separately, so the
    // page of newest requests cannot hide an older completion.
    expect(find.text('Old Landing'), findsOneWidget);
    expect(find.text('Fresh Pending'), findsOneWidget);
    // Its poster line is the landing time, not a status label.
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
        bookorbitRecentDownloadsProvider(_instance)
            .overrideWith((_) async => throw Exception('boom')),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    // The downloads collection shows its own error and retry instead of the
    // misleading "Nothing downloaded yet", and the requests collection that
    // loaded fine stays visible beside it.
    expect(find.text('Could not load'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Nothing downloaded yet'), findsNothing);
    expect(find.text('Chromebook 2'), findsOneWidget);
    expect(find.text('Recent downloads'), findsOneWidget);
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
        bookorbitRecentDownloadsProvider(_instance).overrideWith(
          (_) async => throw Exception('boom'),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    // Both lists are empty, but the states differ: the requests collection
    // settled empty and says so on its own line, while the failed downloads
    // collection shows its error and retry. One global error must not stand
    // in for both, and the empty collection must not masquerade as failed.
    expect(find.text('No book requests yet'), findsOneWidget);
    expect(find.text('Could not load'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Nothing downloaded yet'), findsNothing);
    expect(find.text('Recent requests'), findsOneWidget);
    expect(find.text('Recent downloads'), findsOneWidget);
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
        bookorbitRecentDownloadsProvider(_instance).overrideWith(
          (_) async => throw Exception('boom'),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    // The spinner and the failure render side by side instead of one global
    // spinner hiding the error until the sibling settles.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Could not load'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });
}
