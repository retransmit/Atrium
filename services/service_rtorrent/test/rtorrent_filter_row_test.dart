import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

Widget _row() => const Scaffold(body: RtorrentFilterRow(instance: rtInstance));

final List<RtorrentTorrent> _three = <RtorrentTorrent>[
  rtSeeding(name: 'a', label: 'linux'),
  rtDownloading(name: 'b', label: 'linux'),
  rtTorrent(name: 'c'),
];

void main() {
  testWidgets('button counts everything', (WidgetTester tester) async {
    await pumpRt(tester, _row(), overrides: rtOverrides(torrents: _three));
    expect(find.text('All statuses · 3'), findsOneWidget);
  });

  testWidgets('menu lists every status with counts and filters', (WidgetTester tester) async {
    final ProviderContainer c =
        await pumpRt(tester, _row(), overrides: rtOverrides(torrents: _three));
    await tester.tap(find.text('All statuses · 3'));
    await tester.pumpAndSettle();
    for (final RtorrentStatus s in RtorrentStatus.values) {
      expect(find.text(s.label), findsOneWidget, reason: s.label);
    }
    await tester.tap(find.text('Seeding'));
    await tester.pumpAndSettle();
    expect(c.read(rtorrentFilterProvider(rtInstance)).status, RtorrentStatus.seeding);
    expect(find.text('Seeding · 1'), findsOneWidget);
  });

  testWidgets('label chips toggle and offer No label', (WidgetTester tester) async {
    final ProviderContainer c =
        await pumpRt(tester, _row(), overrides: rtOverrides(torrents: _three));
    expect(find.widgetWithText(FilterChip, 'linux'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'No label'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'linux'));
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)).label, 'linux');
    await tester.tap(find.widgetWithText(FilterChip, 'linux'));
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)).label, '');
    await tester.ensureVisible(find.widgetWithText(FilterChip, 'No label'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'No label'));
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)).label, rtorrentNoLabel);
  });

  testWidgets('no label chips when nothing is labelled', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _row(),
      overrides: rtOverrides(torrents: <RtorrentTorrent>[rtTorrent()]),
    );
    expect(find.byType(FilterChip), findsNothing);
  });

  testWidgets('fits a small phone at large text', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _row(),
      overrides: rtOverrides(torrents: _three),
      size: const Size(360, 780),
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
  });
}
