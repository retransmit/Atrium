import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:progress_indicator_m3e/progress_indicator_m3e.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

RtorrentRowActions _noop() => RtorrentRowActions(
      onStartStop: () {},
      onClose: () {},
      onRemove: () {},
      onRecheck: () {},
      onReannounce: () {},
      onPriority: () {},
      onLabel: () {},
      onSetLocation: () {},
    );

Widget _row(RtorrentTorrent t, {RtorrentRowPosition p = RtorrentRowPosition.only}) =>
    Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: RtorrentTorrentRow(
          torrent: t,
          position: p,
          onTap: () {},
          actions: _noop(),
        ),
      ),
    );

LinearProgressIndicatorM3E _bar(WidgetTester tester) =>
    tester.widget<LinearProgressIndicatorM3E>(find.byType(LinearProgressIndicatorM3E));

void main() {
  test('row position from index and length', () {
    expect(rtorrentRowPosition(0, 1), RtorrentRowPosition.only);
    expect(rtorrentRowPosition(0, 3), RtorrentRowPosition.first);
    expect(rtorrentRowPosition(1, 3), RtorrentRowPosition.middle);
    expect(rtorrentRowPosition(2, 3), RtorrentRowPosition.last);
  });

  testWidgets('waves while bytes are moving', (WidgetTester tester) async {
    await pumpRt(tester, _row(rtDownloading(down: 5000)));
    expect(_bar(tester).shape, ProgressM3EShape.wavy);
  });

  testWidgets('flat when idle', (WidgetTester tester) async {
    await pumpRt(tester, _row(rtSeeding()));
    expect(_bar(tester).shape, ProgressM3EShape.flat);
  });

  testWidgets('a finished torrent shows a full bar at any ratio', (WidgetTester tester) async {
    await pumpRt(tester, _row(rtSeeding()));
    expect(_bar(tester).value, 1.0);
  });

  testWidgets('shows the error message', (WidgetTester tester) async {
    await pumpRt(tester, _row(rtTorrent(state: 1, message: 'Tracker: timed out')));
    expect(find.text('Tracker: timed out'), findsOneWidget);
  });

  testWidgets('shows the label and seeding ratio', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _row(
        rtTorrent(
          label: 'linux',
          state: 1,
          open: true,
          active: true,
          complete: true,
          size: 4509715660,
          completed: 4509715660,
          ratio: 1300,
          uploaded: 5862630358,
        ),
      ),
    );
    expect(find.text('linux'), findsOneWidget);
    expect(find.text('Seeding · 4.2 GB · ratio 1.30 · 5.5 GB up'), findsOneWidget);
  });

  testWidgets('a finished torrent with nothing uploaded leaves out the up amount',
      (WidgetTester tester) async {
    await pumpRt(
      tester,
      _row(rtTorrent(complete: true, size: 2048, completed: 2048)),
    );
    expect(find.text('Stopped · 2.0 KB · ratio 0.00'), findsOneWidget);
  });

  testWidgets('a very long name fits a small phone at large text', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _row(rtDownloading(name: 'x' * 200, label: 'a-rather-long-label', down: 123456789)),
      size: const Size(360, 780),
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('row menu offers Label and Set location', (WidgetTester tester) async {
    int label = 0;
    int location = 0;
    await pumpRt(
      tester,
      Scaffold(
        body: RtorrentTorrentRow(
          torrent: rtSeeding(),
          position: RtorrentRowPosition.only,
          onTap: () {},
          actions: RtorrentRowActions(
            onStartStop: () {},
            onClose: () {},
            onRemove: () {},
            onRecheck: () {},
            onReannounce: () {},
            onPriority: () {},
            onLabel: () => label++,
            onSetLocation: () => location++,
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Torrent actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Label'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Torrent actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set location'));
    await tester.pumpAndSettle();
    expect(label, 1);
    expect(location, 1);
  });

  Widget sel(
    RtorrentTorrent t, {
    bool selected = false,
    VoidCallback? onLongPress,
  }) =>
      Scaffold(
        body: RtorrentTorrentRow(
          torrent: t,
          position: RtorrentRowPosition.only,
          onTap: () {},
          onLongPress: onLongPress,
          selecting: true,
          selected: selected,
          actions: _noop(),
        ),
      );

  testWidgets('a selecting row shows a check slot instead of the menu',
      (WidgetTester tester) async {
    await pumpRt(tester, sel(rtSeeding()));
    expect(find.byIcon(Icons.radio_button_unchecked), findsOneWidget);
    expect(find.byType(RtorrentRowMenu), findsNothing);
  });

  testWidgets('a selected row shows a filled check and the primary container',
      (WidgetTester tester) async {
    await pumpRt(tester, sel(rtSeeding(), selected: true));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    final BuildContext ctx = tester.element(find.byType(RtorrentTorrentRow));
    final Material m = tester.widget<Material>(
      find.descendant(of: find.byType(RtorrentTorrentRow), matching: find.byType(Material)).first,
    );
    expect(m.color, Theme.of(ctx).colorScheme.primaryContainer);
  });

  testWidgets('long-press calls onLongPress', (WidgetTester tester) async {
    int presses = 0;
    await pumpRt(
      tester,
      Scaffold(
        body: RtorrentTorrentRow(
          torrent: rtSeeding(),
          position: RtorrentRowPosition.only,
          onTap: () {},
          onLongPress: () => presses++,
          actions: _noop(),
        ),
      ),
    );
    await tester.longPress(find.byType(RtorrentTorrentRow));
    expect(presses, 1);
  });

  testWidgets('a screen reader hears that the row is selected', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await pumpRt(tester, sel(rtSeeding(name: 'ubuntu'), selected: true));
    expect(tester.getSemantics(find.text('ubuntu')), isSemantics(isSelected: true));
    semantics.dispose();
  });
}

