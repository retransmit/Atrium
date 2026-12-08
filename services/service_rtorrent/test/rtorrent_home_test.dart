import 'dart:async';

import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

void main() {
  testWidgets('owns its app bar, search and add button', (WidgetTester tester) async {
    final ProviderContainer c = await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'ubuntu')]),
    );
    expect(find.byType(Scaffold), findsWidgets);
    expect(find.text('homeserver'), findsWidgets);
    expect(find.byTooltip('Add torrent'), findsOneWidget);
    expect(find.byTooltip('Sort'), findsOneWidget);

    await tester.tap(find.byTooltip('Search'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'ubu');
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)).query, 'ubu');

    await tester.tap(find.byTooltip('Close search'));
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)).query, '');
  });

  testWidgets('search is a rounded search bar', (WidgetTester tester) async {
    await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'ubuntu')]),
    );
    await tester.tap(find.byTooltip('Search'));
    await tester.pump();
    expect(find.byType(SearchBar), findsOneWidget);
  });

  testWidgets('the filter row has even gaps above and below', (WidgetTester tester) async {
    await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: rtOverrides(
        torrents: <RtorrentTorrent>[rtSeeding(name: 'a', label: 'linux'), rtTorrent(name: 'b')],
      ),
    );
    final Rect tiles = tester.getRect(find.byType(RtorrentSpeedTiles));
    final Rect filters = tester.getRect(find.byType(RtorrentFilterRow));
    final Rect row = tester.getRect(find.byType(RtorrentTorrentRow).first);
    expect(filters.top - tiles.bottom, row.top - filters.bottom);
  });

  testWidgets('detail tabs spread across the full width', (WidgetTester tester) async {
    await pumpRt(
      tester,
      const RtorrentDetailScreen(instance: rtInstance, hash: 'h', initialName: 'x'),
      overrides: <Override>[
        rtorrentDetailProvider.overrideWith(
          (Ref ref, RtorrentDetailArgs a) => Completer<RtorrentDetail>().future,
        ),
        rtorrentTorrentProvider.overrideWith(
          (Ref ref, RtorrentDetailArgs a) async => null,
        ),
      ],
    );
    expect(tester.widget<TabBar>(find.byType(TabBar)).isScrollable, isFalse);
  });

  testWidgets('the refresh indicator sits under the app bar', (WidgetTester tester) async {
    await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'a')]),
    );
    final EasyRefresh refresh = tester.widget<EasyRefresh>(find.byType(EasyRefresh));
    expect(refresh.header!.position, IndicatorPosition.locator);
    final List<Widget> slivers =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView)).slivers;
    expect(slivers[0], isA<SliverAppBar>());
    expect(slivers[1], isA<HeaderLocator>());
  });

  testWidgets('no torrents shows the empty state', (WidgetTester tester) async {
    await pumpRt(tester, const RtorrentHome(instance: rtInstance), overrides: rtOverrides());
    expect(find.text('No torrents'), findsOneWidget);
    expect(find.text('Clear filters'), findsNothing);
  });

  testWidgets('a filter matching nothing offers Clear filters', (WidgetTester tester) async {
    final ProviderContainer c = await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'ubuntu')]),
    );
    c.read(rtorrentFilterProvider(rtInstance).notifier).state =
        const RtorrentFilter(query: 'zzz');
    await tester.pump();
    await tester.pump();
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)), const RtorrentFilter());
  });

  testWidgets('builds rows lazily', (WidgetTester tester) async {
    await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: rtOverrides(
        torrents: <RtorrentTorrent>[
          for (int i = 0; i < 500; i++) rtSeeding(name: 't$i').copyWith(hash: 'h$i'),
        ],
      ),
    );
    final int built = tester.widgetList(find.byType(RtorrentTorrentRow)).length;
    expect(built, greaterThan(0));
    expect(built, lessThan(500));
  });

  testWidgets('shows tiles, filter row and rows', (WidgetTester tester) async {
    await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'ubuntu')]),
    );
    expect(find.byType(RtorrentSpeedTiles), findsOneWidget);
    expect(find.byType(RtorrentFilterRow), findsOneWidget);
    expect(find.byType(RtorrentTorrentRow), findsOneWidget);
  });

  testWidgets('tapping a row opens the detail screen', (WidgetTester tester) async {
    await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: <Override>[
        ...rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'ubuntu')]),
        rtorrentDetailProvider(const RtorrentDetailArgs(rtInstance, 'HASH'))
            .overrideWith((Ref ref) async => const RtorrentDetail()),
      ],
    );
    await tester.tap(find.byType(RtorrentTorrentRow));
    await tester.pumpAndSettle();
    expect(find.byType(RtorrentDetailScreen), findsOneWidget);
  });

  testWidgets('a slow poll keeps the list and graph in place', (WidgetTester tester) async {
    int calls = 0;
    final Completer<List<RtorrentTorrent>> slow = Completer<List<RtorrentTorrent>>();
    final ProviderContainer c = await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: <Override>[
        rtorrentRawTorrentsProvider(rtInstance).overrideWith((Ref ref) {
          calls++;
          return calls == 1
              ? Future<List<RtorrentTorrent>>.value(<RtorrentTorrent>[rtSeeding(name: 'ubuntu')])
              : slow.future;
        }),
        rtorrentGlobalProvider(rtInstance)
            .overrideWith((Ref ref) async => const RtorrentGlobal(downRate: 7)),
      ],
    );
    expect(c.read(rtorrentSpeedHistoryProvider(rtInstance)), isNotEmpty);
    c.invalidate(rtorrentRawTorrentsProvider(rtInstance));
    await tester.pump();
    await tester.pump();
    expect(find.byType(RtorrentTorrentRow), findsOneWidget);
    expect(find.byType(RtorrentSpeedTiles), findsOneWidget);
    expect(c.read(rtorrentSpeedHistoryProvider(rtInstance)), isNotEmpty);
    slow.complete(<RtorrentTorrent>[rtSeeding(name: 'ubuntu')]);
  });

  testWidgets('Clear filters also closes search', (WidgetTester tester) async {
    final ProviderContainer c = await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'ubuntu')]),
    );
    await tester.tap(find.byTooltip('Search'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Clear filters'));
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)).query, '');
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Search'), findsOneWidget);
  });

  testWidgets('a query kept from before reopens search', (WidgetTester tester) async {
    final ProviderContainer c = ProviderContainer(
      overrides: rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'ubuntu')]),
    );
    addTearDown(c.dispose);
    c.read(rtorrentFilterProvider(rtInstance).notifier).state =
        const RtorrentFilter(query: 'ubu');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: RtorrentHome(instance: rtInstance)),
      ),
    );
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'ubu');
  });

  testWidgets('shows the beta badge', (WidgetTester tester) async {
    await pumpRt(tester, const RtorrentHome(instance: rtInstance), overrides: rtOverrides());
    expect(find.byType(BetaBadge), findsWidgets);
  });

  testWidgets('fits a small phone at large text', (WidgetTester tester) async {
    await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: rtOverrides(
        torrents: <RtorrentTorrent>[
          rtTorrent(
            name: 'x' * 120,
            label: 'linux',
            state: 1,
            open: true,
            active: true,
            size: 1000000000000,
            completed: 10,
            down: 1300000,
          ),
        ],
        global: const RtorrentGlobal(downRate: 987654321, upLimit: 5000000),
      ),
      size: const Size(360, 780),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });
}
