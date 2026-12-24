import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_qbittorrent/service_qbittorrent.dart';

/// The remembered-filter tells the user can read without opening the
/// drawer: a dot on the filter button while a filter is on, and an empty
/// list that says the filter is hiding it and offers to clear.
///
/// Issue #312.
void main() {
  testWidgets('the filter button wears a dot while a filter is on',
      (WidgetTester tester) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        qbitRawTorrentsProvider(_instance)
            .overrideWith((Ref ref) async => const <QbitTorrent>[]),
        qbitTransferProvider(_instance)
            .overrideWith((Ref ref) async => const QbitTransferInfo()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AtriumTheme.light(null),
          home: const QbittorrentHome(instance: _instance),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(_filterBadge(tester).isLabelVisible, isFalse);

    await container
        .read(qbitFiltersProvider(_instance).notifier)
        .setStatus('seeding');
    await tester.pump();

    expect(_filterBadge(tester).isLabelVisible, isTrue);

    await container
        .read(qbitFiltersProvider(_instance).notifier)
        .setStatus(null);
    await tester.pump();

    expect(_filterBadge(tester).isLabelVisible, isFalse);
  });

  testWidgets('an empty list under a filter offers to clear it',
      (WidgetTester tester) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        qbitRawTorrentsProvider(_instance).overrideWith(
          (Ref ref) async => const <QbitTorrent>[
            QbitTorrent(
              hash: 'h1',
              name: 'ubuntu.iso',
              state: 'downloading',
              tracker: 'https://tracker.example.org/announce',
            ),
          ],
        ),
        qbitTransferProvider(_instance)
            .overrideWith((Ref ref) async => const QbitTransferInfo()),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(qbitFiltersProvider(_instance).notifier)
        .setStatus('seeding');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AtriumTheme.light(null),
          home: const QbittorrentHome(instance: _instance),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // The list is empty because the filter hides everything, and the
    // empty state says so instead of pretending the server has nothing.
    expect(find.text('No torrents match'), findsOneWidget);
    expect(find.text('Clear filters'), findsOneWidget);
    expect(find.text('No torrents'), findsNothing);

    await tester.tap(find.text('Clear filters'));
    await tester.pump();
    await tester.pump();

    // One tap: the filter is gone and the torrent it was hiding is back.
    expect(find.text('Clear filters'), findsNothing);
    expect(find.text('ubuntu.iso'), findsOneWidget);
    expect(_filterBadge(tester).isLabelVisible, isFalse);
  });

  testWidgets('a genuinely empty server is not blamed on the filter',
      (WidgetTester tester) async {
    // Raw empty with a filter on: nothing is being hidden, so the empty
    // state stays the plain "add something" one.
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        qbitRawTorrentsProvider(_instance)
            .overrideWith((Ref ref) async => const <QbitTorrent>[]),
        qbitTransferProvider(_instance)
            .overrideWith((Ref ref) async => const QbitTransferInfo()),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(qbitFiltersProvider(_instance).notifier)
        .setStatus('seeding');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AtriumTheme.light(null),
          home: const QbittorrentHome(instance: _instance),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('No torrents'), findsOneWidget);
    expect(find.text('Clear filters'), findsNothing);
    // The dot still shows: the filter is on, the server is just empty.
    expect(_filterBadge(tester).isLabelVisible, isTrue);
  });

  testWidgets('a remembered filter the server no longer has falls back',
      (WidgetTester tester) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        qbitRawTorrentsProvider(_instance).overrideWith(
          (Ref ref) async => const <QbitTorrent>[
            QbitTorrent(
              hash: 'h1',
              name: 'ubuntu.iso',
              state: 'downloading',
              tracker: 'https://tracker.example.org/announce',
            ),
          ],
        ),
        qbitTransferProvider(_instance)
            .overrideWith((Ref ref) async => const QbitTransferInfo()),
        qbitCategoriesProvider(_instance)
            .overrideWith((Ref ref) async => const <String>['movies']),
        qbitTagsProvider(_instance)
            .overrideWith((Ref ref) async => const <String>['hd']),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(qbitFiltersProvider(_instance).notifier)
        .setCategory('deleted-cat');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AtriumTheme.light(null),
          home: const QbittorrentHome(instance: _instance),
        ),
      ),
    );
    // Enough frames for the server lists to land and the post-frame
    // reconcile write to rebuild the pane.
    await tester.pump();
    await tester.pump();
    await tester.pump();

    // The pane opens, sees the server has no such category, and drops the
    // filter instead of showing an empty list nobody can explain.
    expect(_filterBadge(tester).isLabelVisible, isFalse);
    expect(find.text('ubuntu.iso'), findsOneWidget);
  });
}

Badge _filterBadge(WidgetTester tester) =>
    tester.widget<Badge>(find.byType(Badge));

const Instance _instance = Instance(
  id: 'test-qbit',
  name: 'Test qBittorrent',
  kind: ServiceKind.qbittorrent,
  localUrl: 'http://localhost',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.apiKey(apiKey: 'k'),
);
