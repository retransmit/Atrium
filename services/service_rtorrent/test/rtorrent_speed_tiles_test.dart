import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_harness.dart';

Widget _tiles() => Scaffold(
      body: RtorrentSpeedTiles(instance: rtInstance, run: (_) {}),
    );

void main() {
  testWidgets('shows both rates', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _tiles(),
      overrides: rtOverrides(
        global: const RtorrentGlobal(downRate: 13002342),
      ),
    );
    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Upload'), findsOneWidget);
    expect(find.text('12.4 MB/s', findRichText: true), findsOneWidget);
    expect(find.text('0 B/s', findRichText: true), findsOneWidget);
  });

  testWidgets('shows a limit only when one is set', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _tiles(),
      overrides: rtOverrides(
        global: const RtorrentGlobal(upLimit: 5 * 1024 * 1024),
      ),
    );
    expect(find.text('Limit 5.0 MB/s'), findsOneWidget);
    expect(find.textContaining('Limit'), findsOneWidget);
  });

  testWidgets('tapping Download opens its limit dialog', (WidgetTester tester) async {
    await pumpRt(tester, _tiles(), overrides: rtOverrides());
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(find.text('Download limit'), findsOneWidget);
  });

  testWidgets('a screen reader can open each limit', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await pumpRt(tester, _tiles(), overrides: rtOverrides());
    for (final String label in <String>['Download', 'Upload']) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('^$label '))),
        isSemantics(isButton: true, hasTapAction: true),
        reason: label,
      );
    }
    semantics.dispose();
  });

  testWidgets('fits a small phone at large text', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _tiles(),
      overrides: rtOverrides(
        global: const RtorrentGlobal(
          downRate: 987654321,
          upRate: 123456789,
          downLimit: 999 * 1024 * 1024,
          upLimit: 999 * 1024 * 1024,
        ),
      ),
      size: const Size(360, 780),
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
  });
}
