import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

final DateTime _now = DateTime(2026, 12, 9, 12);
int _ago(Duration d) => _now.subtract(d).millisecondsSinceEpoch ~/ 1000;

RtorrentTorrent _t(String hash, String name, {String message = ''}) =>
    rtSeeding(name: name).copyWith(hash: hash, message: message);

Future<List<RtorrentTorrent>> _pump(
  WidgetTester tester,
  RtorrentActivity activity, {
  List<RtorrentTorrent> torrents = const <RtorrentTorrent>[],
  Size size = const Size(412, 915),
  double textScale = 1,
}) async {
  final List<RtorrentTorrent> opened = <RtorrentTorrent>[];
  await pumpRt(
    tester,
    Scaffold(
      body: RtorrentActivityTab(
        instance: rtInstance,
        onOpen: opened.add,
        now: _now,
      ),
    ),
    overrides: <Override>[
      rtorrentActivityProvider(rtInstance).overrideWith((Ref ref) async => activity),
      rtorrentRawTorrentsProvider(rtInstance).overrideWith((Ref ref) async => torrents),
    ],
    size: size,
    textScale: textScale,
  );
  await tester.pump();
  return opened;
}

void main() {
  final RtorrentTorrent broken = _t('e', 'broken.iso', message: 'Tracker: timed out');
  final RtorrentTorrent deb = _t('d', 'debian.iso');
  final RtorrentActivity full = RtorrentActivity(
    errors: <RtorrentTorrent>[broken],
    events: <RtorrentActivityEvent>[
      RtorrentActivityEvent(
        kind: RtorrentActivityKind.finished,
        hash: 'd',
        name: 'debian.iso',
        at: _ago(const Duration(minutes: 12)),
      ),
      RtorrentActivityEvent(
        kind: RtorrentActivityKind.added,
        hash: 'd',
        name: 'debian.iso',
        at: _ago(const Duration(hours: 2, minutes: 10)),
      ),
    ],
    hasTimes: true,
  );

  testWidgets('shows errors first, then events newest first', (WidgetTester tester) async {
    await _pump(tester, full, torrents: <RtorrentTorrent>[broken, deb]);
    expect(find.text('Errors'), findsOneWidget);
    expect(find.text('Tracker: timed out'), findsOneWidget);
    final double err = tester.getTopLeft(find.text('broken.iso')).dy;
    final double fin = tester.getTopLeft(find.text('Finished · 12m ago')).dy;
    final double add = tester.getTopLeft(find.text('Added · 2h 10m ago')).dy;
    expect(err, lessThan(fin));
    expect(fin, lessThan(add));
  });

  testWidgets('tapping an event opens its torrent', (WidgetTester tester) async {
    final List<RtorrentTorrent> opened =
        await _pump(tester, full, torrents: <RtorrentTorrent>[broken, deb]);
    await tester.tap(find.text('Finished · 12m ago'));
    await tester.pump();
    expect(opened.single.hash, 'd');
  });

  testWidgets('without timestamps it says so but still lists errors', (WidgetTester tester) async {
    await _pump(
      tester,
      RtorrentActivity(errors: <RtorrentTorrent>[broken]),
      torrents: <RtorrentTorrent>[broken],
    );
    expect(find.text('broken.iso'), findsOneWidget);
    expect(
      find.text('rTorrent did not report when torrents were added or finished.'),
      findsOneWidget,
    );
  });

  testWidgets('nothing at all says all quiet', (WidgetTester tester) async {
    await _pump(tester, const RtorrentActivity(hasTimes: true));
    expect(find.text('All quiet'), findsOneWidget);
  });

  testWidgets('fits a small phone at large text', (WidgetTester tester) async {
    await _pump(
      tester,
      full,
      torrents: <RtorrentTorrent>[broken, deb],
      size: const Size(360, 780),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });
}
