import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

const RtorrentDetail _twoFiles = RtorrentDetail(
  files: <RtorrentFile>[
    RtorrentFile(path: 'a.iso', sizeBytes: 60, completedChunks: 1, sizeChunks: 1),
    RtorrentFile(path: 'b.txt', sizeBytes: 40, sizeChunks: 1),
  ],
);

List<Override> _overrides(
  List<RtorrentTorrent> torrents, {
  RtorrentDetail detail = _twoFiles,
}) =>
    <Override>[
      ...rtOverrides(torrents: torrents),
      rtorrentDetailProvider.overrideWith((Ref ref, RtorrentDetailArgs a) async => detail),
      rtorrentTimesProvider.overrideWith(
        (Ref ref, RtorrentDetailArgs a) async => const RtorrentTimes(),
      ),
    ];

Widget _screen({String hash = 'HASH', String name = 'name'}) =>
    RtorrentDetailScreen(instance: rtInstance, hash: hash, initialName: name);

void main() {
  testWidgets('shows name, label, status and file count', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _screen(),
      overrides: _overrides(<RtorrentTorrent>[rtDownloading(name: 'ubuntu.iso', label: 'Linux')]),
    );
    expect(find.text('ubuntu.iso'), findsOneWidget);
    expect(find.text('Linux'), findsOneWidget);
    expect(find.text('Downloading · 2 files'), findsOneWidget);
  });

  testWidgets('hero shows percent, sizes and rates', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _screen(),
      overrides: _overrides(<RtorrentTorrent>[
        rtTorrent(size: 1000, completed: 640, state: 1, open: true, active: true, down: 2048),
      ]),
    );
    expect(find.text('64%'), findsOneWidget);
    expect(find.text('640 B of 1000 B'), findsOneWidget);
    expect(find.textContaining('2.0 KB/s'), findsWidgets);
    expect(find.byType(RtorrentSplitButton), findsOneWidget);
  });

  testWidgets('an errored torrent shows the message in the title block',
      (WidgetTester tester) async {
    await pumpRt(
      tester,
      _screen(),
      overrides: _overrides(<RtorrentTorrent>[rtTorrent(message: 'Tracker: timed out')]),
    );
    expect(find.text('Tracker: timed out'), findsOneWidget);
  });

  testWidgets('copy offers name, hash and magnet link', (WidgetTester tester) async {
    final List<String> copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await pumpRt(
      tester,
      _screen(),
      overrides: _overrides(<RtorrentTorrent>[rtDownloading(name: 'a b')]),
    );
    await tester.tap(find.byTooltip('Copy'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(PopupMenuItem<String>, 'Name'), findsOneWidget);
    expect(find.widgetWithText(PopupMenuItem<String>, 'Hash'), findsOneWidget);
    await tester.tap(find.text('Magnet link'));
    await tester.pumpAndSettle();
    expect(copied.single, 'magnet:?xt=urn:btih:HASH&dn=a+b');
  });

  testWidgets('a torrent gone from the list shows Torrent removed', (WidgetTester tester) async {
    await pumpRt(tester, _screen(hash: 'OTHER'), overrides: _overrides(<RtorrentTorrent>[rtDownloading()]));
    expect(find.text('Torrent removed'), findsOneWidget);
    expect(find.byType(RtorrentSplitButton), findsNothing);
  });

  testWidgets('tabs fill the width', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _screen(),
      overrides: <Override>[
        ...rtOverrides(torrents: <RtorrentTorrent>[rtDownloading()]),
        rtorrentDetailProvider.overrideWith(
          (Ref ref, RtorrentDetailArgs a) => Completer<RtorrentDetail>().future,
        ),
        rtorrentTimesProvider.overrideWith(
          (Ref ref, RtorrentDetailArgs a) async => const RtorrentTimes(),
        ),
      ],
    );
    final TabBar bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.isScrollable, isFalse);
    expect(bar.tabs, hasLength(4));
  });

  testWidgets('fits a small phone at large text', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _screen(),
      overrides: _overrides(<RtorrentTorrent>[
        rtDownloading(name: 'x' * 200, label: 'a-rather-long-label', down: 123456789),
      ]),
      size: const Size(360, 780),
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a removed torrent stops asking for its details', (WidgetTester tester) async {
    int detailCalls = 0;
    final ProviderContainer c = await pumpRt(
      tester,
      _screen(hash: 'OTHER'),
      overrides: <Override>[
        ...rtOverrides(torrents: <RtorrentTorrent>[rtDownloading()]),
        rtorrentDetailProvider.overrideWith((Ref ref, RtorrentDetailArgs a) async {
          detailCalls++;
          return _twoFiles;
        }),
        rtorrentTimesProvider.overrideWith(
          (Ref ref, RtorrentDetailArgs a) async => const RtorrentTimes(),
        ),
      ],
    );
    expect(find.text('Torrent removed'), findsOneWidget);
    // The first frame asks before the list says the torrent is gone; after
    // that a refresh (or a poll) must not ask again.
    final int before = detailCalls;
    c.invalidate(rtorrentDetailProvider(const RtorrentDetailArgs(rtInstance, 'OTHER')));
    await tester.pump();
    await tester.pump();
    expect(detailCalls, before);
  });

  testWidgets('picking from the menu after the torrent vanished does not throw',
      (WidgetTester tester) async {
    List<RtorrentTorrent> list = <RtorrentTorrent>[rtDownloading()];
    final ProviderContainer c = await pumpRt(
      tester,
      _screen(),
      overrides: <Override>[
        rtorrentRawTorrentsProvider(rtInstance).overrideWith((Ref ref) async => list),
        rtorrentGlobalProvider(rtInstance)
            .overrideWith((Ref ref) async => const RtorrentGlobal()),
        rtorrentDetailProvider
            .overrideWith((Ref ref, RtorrentDetailArgs a) async => _twoFiles),
        rtorrentTimesProvider.overrideWith(
          (Ref ref, RtorrentDetailArgs a) async => const RtorrentTimes(),
        ),
      ],
    );
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    list = <RtorrentTorrent>[];
    c.invalidate(rtorrentRawTorrentsProvider(rtInstance));
    await tester.pump();
    await tester.pump();
    expect(find.byType(RtorrentSplitButton), findsNothing);
    await tester.tap(find.text('Priority'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final double scale in <double>[1.3, 2.0]) {
    testWidgets('the hero fits real rates and a long ETA at text x$scale',
        (WidgetTester tester) async {
      await pumpRt(
        tester,
        _screen(),
        overrides: _overrides(<RtorrentTorrent>[
          rtTorrent(
            size: 4000000000000,
            completed: 1000000000,
            state: 1,
            open: true,
            active: true,
            down: 13002342,
            up: 5872025,
          ),
        ]),
        size: const Size(360, 780),
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
    });
  }
}

