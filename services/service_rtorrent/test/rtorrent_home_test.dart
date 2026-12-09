import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:dio/dio.dart';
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
        rtorrentTimesProvider(const RtorrentDetailArgs(rtInstance, 'HASH'))
            .overrideWith((Ref ref) async => const RtorrentTimes()),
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

  testWidgets('picking a status after the list fails does not throw',
      (WidgetTester tester) async {
    int calls = 0;
    final ProviderContainer c = await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: <Override>[
        rtorrentRawTorrentsProvider(rtInstance).overrideWith((Ref ref) async {
          calls++;
          if (calls > 1) throw Exception('server down');
          return <RtorrentTorrent>[rtSeeding(name: 'ubuntu')];
        }),
        rtorrentGlobalProvider(rtInstance)
            .overrideWith((Ref ref) async => const RtorrentGlobal()),
      ],
    );
    await tester.tap(find.textContaining('All statuses'));
    await tester.pumpAndSettle();
    // A poll fails while the menu is open: the filter row goes away under it.
    c.invalidate(rtorrentRawTorrentsProvider(rtInstance));
    // Riverpod retries a failing provider for a while before it errors.
    for (int i = 0; i < 30 && find.byType(RtorrentFilterRow).evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(seconds: 10));
    }
    expect(find.byType(RtorrentFilterRow), findsNothing);
    await tester.tap(find.text('Seeding').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Let the failing provider's retry timer run out.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 5));
  });

  testWidgets('switching to another instance shows that instance\'s search',
      (WidgetTester tester) async {
    const Instance other = Instance(
      id: 'inst_rtorrent_2',
      name: 'seedbox',
      kind: ServiceKind.rtorrent,
      localUrl: 'http://seedbox.example.com',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: InstanceAuthApiKey(apiKey: 'dummy'),
    );
    final ProviderContainer c = ProviderContainer(
      overrides: <Override>[
        ...rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'ubuntu')]),
        rtorrentRawTorrentsProvider(other)
            .overrideWith((Ref ref) async => <RtorrentTorrent>[rtSeeding(name: 'debian')]),
        rtorrentGlobalProvider(other)
            .overrideWith((Ref ref) async => const RtorrentGlobal()),
      ],
    );
    addTearDown(c.dispose);
    c.read(rtorrentFilterProvider(rtInstance).notifier).state =
        const RtorrentFilter(query: 'ubu');
    Widget app(Instance i) => UncontrolledProviderScope(
          container: c,
          child: MaterialApp(home: RtorrentHome(instance: i)),
        );
    await tester.pumpWidget(app(rtInstance));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    // The app reuses the screen for the next instance (same route pattern).
    await tester.pumpWidget(app(other));
    await tester.pump();
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('debian'), findsOneWidget);
  });

  testWidgets('the speed graph keeps its history while the tiles are scrolled away',
      (WidgetTester tester) async {
    int rate = 0;
    final ProviderContainer c = await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: <Override>[
        rtorrentRawTorrentsProvider(rtInstance).overrideWith(
          (Ref ref) async => <RtorrentTorrent>[
            for (int i = 0; i < 300; i++) rtSeeding(name: 't$i').copyWith(hash: 'h$i'),
          ],
        ),
        // A different rate on every poll, so each one is a new sample.
        rtorrentGlobalProvider(rtInstance)
            .overrideWith((Ref ref) async => RtorrentGlobal(downRate: ++rate)),
      ],
    );
    for (int i = 0; i < 3; i++) {
      c.invalidate(rtorrentGlobalProvider(rtInstance));
      await tester.pump();
      await tester.pump();
    }
    final int before = c.read(rtorrentSpeedHistoryProvider(rtInstance)).length;
    expect(before, greaterThan(1));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -6000));
    await tester.pumpAndSettle();
    expect(find.byType(RtorrentSpeedTiles), findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 8000));
    await tester.pumpAndSettle();
    expect(find.byType(RtorrentSpeedTiles), findsOneWidget);
    expect(
      c.read(rtorrentSpeedHistoryProvider(rtInstance)).length,
      greaterThanOrEqualTo(before),
    );
  });

  testWidgets('a label filter whose torrents are gone is cleared for good',
      (WidgetTester tester) async {
    List<RtorrentTorrent> list = <RtorrentTorrent>[
      rtSeeding(name: 'deb', label: 'linux').copyWith(hash: 'a'),
      rtSeeding(name: 'kali', label: 'security').copyWith(hash: 'b'),
    ];
    final ProviderContainer c = await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: <Override>[
        rtorrentRawTorrentsProvider(rtInstance).overrideWith((Ref ref) async => list),
        rtorrentGlobalProvider(rtInstance)
            .overrideWith((Ref ref) async => const RtorrentGlobal()),
      ],
    );
    c.read(rtorrentFilterProvider(rtInstance).notifier).state =
        const RtorrentFilter(label: 'linux');
    await tester.pump();
    // The last linux torrent goes away.
    list = <RtorrentTorrent>[list[1]];
    c.invalidate(rtorrentRawTorrentsProvider(rtInstance));
    await tester.pump();
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)).label, '');
    // A new linux torrent later must not bring the old filter back.
    list = <RtorrentTorrent>[
      list[0],
      rtSeeding(name: 'arch', label: 'linux').copyWith(hash: 'c'),
    ];
    c.invalidate(rtorrentRawTorrentsProvider(rtInstance));
    await tester.pump();
    await tester.pump();
    expect(find.text('kali'), findsOneWidget);
  });

  testWidgets('a gone label is cleared even when the list was already loaded',
      (WidgetTester tester) async {
    final ProviderContainer c = ProviderContainer(
      overrides: rtOverrides(
        torrents: <RtorrentTorrent>[rtSeeding(name: 'kali', label: 'security')],
      ),
    );
    addTearDown(c.dispose);
    // Something else (the dashboard) already fetched the list, without linux.
    final ProviderSubscription<AsyncValue<List<RtorrentTorrent>>> keep =
        c.listen(rtorrentRawTorrentsProvider(rtInstance), (_, __) {});
    addTearDown(keep.close);
    await c.read(rtorrentRawTorrentsProvider(rtInstance).future);
    c.read(rtorrentFilterProvider(rtInstance).notifier).state =
        const RtorrentFilter(label: 'linux');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: RtorrentHome(instance: rtInstance)),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)).label, '');
  });

  group('selection', () {
    List<RtorrentTorrent> three() => <RtorrentTorrent>[
          rtSeeding(name: 'deb', label: 'linux').copyWith(hash: 'a'),
          rtSeeding(name: 'arch', label: 'linux').copyWith(hash: 'b'),
          rtSeeding(name: 'kali', label: 'security').copyWith(hash: 'c'),
        ];

    Future<ProviderContainer> pumpList(
      WidgetTester tester,
      List<RtorrentTorrent> Function() list, {
      Size size = const Size(412, 915),
      double textScale = 1,
    }) =>
        pumpRt(
          tester,
          const RtorrentHome(instance: rtInstance),
          overrides: <Override>[
            rtorrentRawTorrentsProvider(rtInstance).overrideWith((Ref ref) async => list()),
            rtorrentGlobalProvider(rtInstance)
                .overrideWith((Ref ref) async => const RtorrentGlobal()),
          ],
          size: size,
          textScale: textScale,
        );

    testWidgets('long-press starts selecting and shows the count', (WidgetTester tester) async {
      await pumpList(tester, three);
      await tester.longPress(find.text('deb'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.byType(RtorrentSelectionBar), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('a tap while selecting toggles instead of opening the detail',
        (WidgetTester tester) async {
      await pumpList(tester, three);
      await tester.longPress(find.text('deb'));
      await tester.pump();
      await tester.tap(find.text('arch'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      expect(find.byType(RtorrentDetailScreen), findsNothing);
    });

    testWidgets('deselecting the last row leaves selection mode', (WidgetTester tester) async {
      await pumpList(tester, three);
      await tester.longPress(find.text('deb'));
      await tester.pump();
      await tester.tap(find.text('deb'));
      await tester.pumpAndSettle();
      expect(find.byType(RtorrentSelectionBar), findsNothing);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('Clear selection empties it', (WidgetTester tester) async {
      final ProviderContainer c = await pumpList(tester, three);
      await tester.longPress(find.text('deb'));
      await tester.pump();
      await tester.tap(find.byTooltip('Clear selection'));
      await tester.pump();
      expect(c.read(rtorrentSelectionProvider(rtInstance)), isEmpty);
      expect(find.byType(RtorrentSelectionBar), findsNothing);
    });

    testWidgets('Select all picks the visible torrents', (WidgetTester tester) async {
      final ProviderContainer c = await pumpList(tester, three);
      c.read(rtorrentFilterProvider(rtInstance).notifier).state =
          const RtorrentFilter(label: 'linux');
      await tester.pump();
      await tester.longPress(find.text('deb'));
      await tester.pump();
      await tester.tap(find.byTooltip('Select all'));
      await tester.pump();
      expect(find.text('2 selected'), findsOneWidget);
      expect(c.read(rtorrentSelectionProvider(rtInstance)), <String>{'a', 'b'});
    });

    testWidgets('back closes the selection before anything else', (WidgetTester tester) async {
      final ProviderContainer c = await pumpList(tester, three);
      await tester.tap(find.byTooltip('Search'));
      await tester.pump();
      await tester.longPress(find.text('deb'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(c.read(rtorrentSelectionProvider(rtInstance)), isEmpty);
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('a selected torrent that disappears leaves the selection',
        (WidgetTester tester) async {
      List<RtorrentTorrent> list = three();
      final ProviderContainer c = await pumpList(tester, () => list);
      await tester.longPress(find.text('deb'));
      await tester.pump();
      await tester.tap(find.text('arch'));
      await tester.pump();
      expect(find.text('2 selected'), findsOneWidget);
      list = <RtorrentTorrent>[list[1], list[2]];
      c.invalidate(rtorrentRawTorrentsProvider(rtInstance));
      await tester.pump();
      await tester.pump();
      expect(find.text('1 selected'), findsOneWidget);
      expect(c.read(rtorrentSelectionProvider(rtInstance)), <String>{'b'});
    });

    testWidgets('selection mode fits a small phone at large text', (WidgetTester tester) async {
      await pumpList(tester, three, size: const Size(360, 780), textScale: 2);
      await tester.longPress(find.text('deb'));
      await tester.pump();
      expect(find.byType(RtorrentSelectionBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stale selection is pruned when the list was already loaded',
        (WidgetTester tester) async {
      final ProviderContainer c = ProviderContainer(
        overrides: rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'arch').copyWith(hash: 'b')]),
      );
      addTearDown(c.dispose);
      final ProviderSubscription<AsyncValue<List<RtorrentTorrent>>> keep =
          c.listen(rtorrentRawTorrentsProvider(rtInstance), (_, __) {});
      addTearDown(keep.close);
      await c.read(rtorrentRawTorrentsProvider(rtInstance).future);
      c.read(rtorrentSelectionProvider(rtInstance).notifier).state = <String>{'a', 'b'};
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: RtorrentHome(instance: rtInstance)),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(c.read(rtorrentSelectionProvider(rtInstance)), <String>{'b'});
      expect(find.text('1 selected'), findsOneWidget);
    });
  });

  group('bulk actions', () {
    String okItem() => '<value><array><data><value><i8>0</i8></value></data></array></value>';
    const String faultItem = '<value><struct>'
        '<member><name>faultCode</name><value><i4>-501</i4></value></member>'
        '<member><name>faultString</name><value><string>Could not find info-hash.</string></value></member>'
        '</struct></value>';
    String multicall(List<String> items) => '<?xml version="1.0"?><methodResponse><params>'
        '<param><value><array><data>${items.join()}</data></array></value></param>'
        '</params></methodResponse>';

    List<RtorrentTorrent> three() => <RtorrentTorrent>[
          rtSeeding(name: 'deb', label: 'linux').copyWith(hash: 'a'),
          rtSeeding(name: 'arch', label: 'linux').copyWith(hash: 'b'),
          rtSeeding(name: 'kali', label: 'security').copyWith(hash: 'c'),
        ];

    Future<(ProviderContainer, _Answer)> pumpBulk(
      WidgetTester tester,
      String answer, {
      Future<void>? gate,
    }) async {
      final _Answer rpc = _Answer(answer, gate: gate);
      final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = rpc;
      final ProviderContainer c = await pumpRt(
        tester,
        const RtorrentHome(instance: rtInstance),
        overrides: <Override>[
          rtorrentRawTorrentsProvider(rtInstance).overrideWith((Ref ref) async => three()),
          rtorrentGlobalProvider(rtInstance)
              .overrideWith((Ref ref) async => const RtorrentGlobal()),
          rtorrentApiProvider(rtInstance).overrideWith((Ref ref) async => RtorrentApi(dio)),
        ],
      );
      return (c, rpc);
    }

    Future<void> select(WidgetTester tester, List<String> names) async {
      await tester.longPress(find.text(names.first));
      await tester.pump();
      for (final String n in names.skip(1)) {
        await tester.tap(find.text(n));
        await tester.pump();
      }
    }

    testWidgets('Stop sends d.stop for every selected torrent', (WidgetTester tester) async {
      final (ProviderContainer c, _Answer rpc) =
          await pumpBulk(tester, multicall(<String>[okItem(), okItem()]));
      await select(tester, <String>['deb', 'arch']);
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(rpc.sent, hasLength(1));
      expect(rpc.sent.single, contains('system.multicall'));
      expect('<string>d.stop</string>'.allMatches(rpc.sent.single).length, 2);
      expect(rpc.sent.single, contains('<string>a</string>'));
      expect(rpc.sent.single, contains('<string>b</string>'));
      expect(c.read(rtorrentSelectionProvider(rtInstance)), isEmpty);
    });

    testWidgets('actions apply to every selected torrent', (WidgetTester tester) async {
      final (ProviderContainer c, _Answer rpc) =
          await pumpBulk(tester, multicall(<String>[okItem(), okItem()]));
      await select(tester, <String>['deb', 'kali']);
      // A filter now hides kali; it stays selected and is still acted on.
      c.read(rtorrentFilterProvider(rtInstance).notifier).state =
          const RtorrentFilter(label: 'linux');
      await tester.pump();
      await tester.pump();
      expect(find.text('kali'), findsNothing);
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(find.text('Recheck'));
      await tester.pumpAndSettle();
      expect('<string>d.check_hash</string>'.allMatches(rpc.sent.single).length, 2);
      expect(rpc.sent.single, contains('<string>c</string>'));
    });

    testWidgets('Remove asks first and sends nothing on Cancel', (WidgetTester tester) async {
      final (ProviderContainer c, _Answer rpc) =
          await pumpBulk(tester, multicall(<String>[okItem()]));
      await select(tester, <String>['deb']);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Remove torrent'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(rpc.sent, isEmpty);
      expect(c.read(rtorrentSelectionProvider(rtInstance)), <String>{'a'});
    });

    testWidgets('Label sets the picked label on every selected torrent',
        (WidgetTester tester) async {
      final (ProviderContainer _, _Answer rpc) =
          await pumpBulk(tester, multicall(<String>[okItem(), okItem()]));
      await select(tester, <String>['deb', 'kali']);
      await tester.tap(find.text('Label'));
      await tester.pumpAndSettle();
      // Picking a chip saves it straight away.
      await tester.tap(find.widgetWithText(ChoiceChip, 'security'));
      await tester.pumpAndSettle();
      expect('<string>d.custom1.set</string>'.allMatches(rpc.sent.single).length, 2);
      expect('<string>security</string>'.allMatches(rpc.sent.single).length, 2);
    });

    testWidgets('a partial failure says how many failed', (WidgetTester tester) async {
      final (ProviderContainer _, _Answer rpc) = await pumpBulk(
        tester,
        multicall(<String>[okItem(), faultItem, okItem()]),
      );
      await select(tester, <String>['deb', 'arch', 'kali']);
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(rpc.sent, hasLength(1));
      expect(find.text('1 of 3 failed: Could not find info-hash.'), findsOneWidget);
    });

    testWidgets('Save with nothing picked on mixed labels sends nothing',
        (WidgetTester tester) async {
      final (ProviderContainer _, _Answer rpc) =
          await pumpBulk(tester, multicall(<String>[okItem(), okItem()]));
      await select(tester, <String>['deb', 'kali']);
      await tester.tap(find.text('Label'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(rpc.sent, isEmpty);
    });

    testWidgets('a second tap while an action runs sends nothing more',
        (WidgetTester tester) async {
      final Completer<void> gate = Completer<void>();
      final (ProviderContainer _, _Answer rpc) = await pumpBulk(
        tester,
        multicall(<String>[okItem(), okItem()]),
        gate: gate.future,
      );
      await select(tester, <String>['deb', 'arch']);
      await tester.tap(find.text('Stop'));
      await tester.pump();
      await tester.tap(find.text('Stop'));
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(rpc.sent, hasLength(1));
    });
  });

  group('navigation', () {
    Future<ProviderContainer> pumpNav(
      WidgetTester tester, {
      Size size = const Size(412, 915),
      double textScale = 1,
    }) =>
        pumpRt(
          tester,
          const RtorrentHome(instance: rtInstance),
          overrides: <Override>[
            ...rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'deb').copyWith(hash: 'a')]),
            rtorrentSettingsProvider(rtInstance)
                .overrideWith((Ref ref) async => const RtorrentSettings(maxPeers: 100)),
            rtorrentActivityProvider(rtInstance)
                .overrideWith((Ref ref) async => const RtorrentActivity(hasTimes: true)),
          ],
          size: size,
          textScale: textScale,
        );

    Finder dest(String label) =>
        find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

    testWidgets('the nav bar has Torrents, Activity and Settings', (WidgetTester tester) async {
      await pumpNav(tester);
      for (final String l in <String>['Torrents', 'Activity', 'Settings']) {
        expect(dest(l), findsOneWidget, reason: l);
      }
    });

    testWidgets('Activity and Settings open their tabs', (WidgetTester tester) async {
      await pumpNav(tester);
      await tester.tap(dest('Activity'));
      await tester.pumpAndSettle();
      expect(find.byType(RtorrentActivityTab), findsOneWidget);
      await tester.tap(dest('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(RtorrentSettingsTab), findsOneWidget);
      expect(find.text('Max peers'), findsOneWidget);
    });

    testWidgets('Activity and Settings are titled by their tab', (WidgetTester tester) async {
      await pumpNav(tester);
      await tester.tap(dest('Settings'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Settings')),
        findsOneWidget,
      );
      await tester.tap(dest('Activity'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Activity')),
        findsOneWidget,
      );
    });

    testWidgets('back from Settings returns to Torrents', (WidgetTester tester) async {
      await pumpNav(tester);
      await tester.tap(dest('Settings'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(RtorrentSettingsTab), findsNothing);
      expect(find.text('deb'), findsOneWidget);
    });

    testWidgets('selecting replaces the nav bar with the selection bar',
        (WidgetTester tester) async {
      await pumpNav(tester);
      await tester.longPress(find.text('deb'));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(RtorrentSelectionBar), findsOneWidget);
    });

    testWidgets('the Add button is only on Torrents', (WidgetTester tester) async {
      await pumpNav(tester);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      await tester.tap(dest('Activity'));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('the torrent list keeps its scroll position across tabs',
        (WidgetTester tester) async {
      await pumpRt(
        tester,
        const RtorrentHome(instance: rtInstance),
        overrides: <Override>[
          ...rtOverrides(
            torrents: <RtorrentTorrent>[
              for (int i = 0; i < 60; i++) rtSeeding(name: 't$i').copyWith(hash: 'h$i'),
            ],
          ),
          rtorrentSettingsProvider(rtInstance)
              .overrideWith((Ref ref) async => const RtorrentSettings(maxPeers: 100)),
          rtorrentActivityProvider(rtInstance)
              .overrideWith((Ref ref) async => const RtorrentActivity(hasTimes: true)),
        ],
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      final double before = tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
      expect(before, greaterThan(500));
      await tester.tap(dest('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(dest('Torrents'));
      await tester.pumpAndSettle();
      final double after = tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
      expect(after, before);
    });

    testWidgets('fits a small phone at large text with the nav bar', (WidgetTester tester) async {
      await pumpNav(tester, size: const Size(360, 780), textScale: 2);
      expect(tester.takeException(), isNull);
      await tester.tap(dest('Settings'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
/// Answers every XML-RPC call with the same body and records what was sent.
class _Answer implements HttpClientAdapter {
  _Answer(this.body, {this.gate});

  final String body;

  /// When set, every answer waits for it.
  final Future<void>? gate;
  final List<String> sent = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options.data as String);
    if (gate != null) await gate;
    return ResponseBody.fromBytes(utf8.encode(body), 200);
  }

  @override
  void close({bool force = false}) {}
}
