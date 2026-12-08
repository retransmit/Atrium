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
}
