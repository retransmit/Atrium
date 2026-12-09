import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

class _Calls {
  final List<String> log = <String>[];

  RtorrentRowActions actions() => RtorrentRowActions(
        onStartStop: () => log.add('startStop'),
        onClose: () => log.add('close'),
        onRemove: () => log.add('remove'),
        onRecheck: () => log.add('recheck'),
        onReannounce: () => log.add('reannounce'),
        onPriority: () => log.add('priority'),
        onLabel: () => log.add('label'),
        onSetLocation: () => log.add('location'),
      );
}

Future<_Calls> _pump(WidgetTester tester, RtorrentTorrent t) async {
  final _Calls calls = _Calls();
  await pumpRt(
    tester,
    Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: RtorrentSplitButton(torrent: t, actions: calls.actions()),
      ),
    ),
  );
  return calls;
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip('More actions'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('stopped torrent offers Start', (WidgetTester tester) async {
    await _pump(tester, rtTorrent());
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Stop'), findsNothing);
  });

  testWidgets('started torrent offers Stop, and tapping it calls start/stop',
      (WidgetTester tester) async {
    final _Calls c = await _pump(tester, rtDownloading());
    await tester.tap(find.text('Stop'));
    expect(c.log, <String>['startStop']);
  });

  testWidgets('menu lists every action with Remove last', (WidgetTester tester) async {
    await _pump(tester, rtDownloading());
    await _openMenu(tester);
    const List<String> names = <String>[
      'Check hash',
      'Ask tracker for peers',
      'Priority',
      'Label',
      'Set location',
      'Close',
      'Remove',
    ];
    final List<double> ys = <double>[
      for (final String n in names) tester.getTopLeft(find.text(n)).dy,
    ];
    expect(ys, List<double>.of(ys)..sort());
  });

  testWidgets('Close only while open', (WidgetTester tester) async {
    await _pump(tester, rtTorrent());
    await _openMenu(tester);
    expect(find.text('Close'), findsNothing);
  });

  testWidgets('menu items call their actions', (WidgetTester tester) async {
    final _Calls c = await _pump(tester, rtDownloading());
    await _openMenu(tester);
    await tester.tap(find.text('Check hash'));
    await tester.pumpAndSettle();
    await _openMenu(tester);
    await tester.tap(find.text('Label'));
    await tester.pumpAndSettle();
    expect(c.log, <String>['recheck', 'label']);
  });

  testWidgets('both segments are 48 high and the trailing one is 48 wide',
      (WidgetTester tester) async {
    await _pump(tester, rtDownloading());
    final Size main = tester.getSize(find.widgetWithText(FilledButton, 'Stop'));
    final Size more = tester.getSize(
      find.descendant(of: find.byTooltip('More actions'), matching: find.byType(FilledButton)),
    );
    expect(main.height, 48);
    expect(more.height, 48);
    expect(more.width, 48);
  });

  testWidgets('the two segments meet with square corners', (WidgetTester tester) async {
    await _pump(tester, rtDownloading());
    BorderRadius radius(Finder f) => (tester.widget<FilledButton>(f).style!.shape!
                .resolve(<WidgetState>{})! as RoundedRectangleBorder)
            .borderRadius as BorderRadius;
    final BorderRadius main = radius(find.widgetWithText(FilledButton, 'Stop'));
    final BorderRadius more = radius(
      find.descendant(of: find.byTooltip('More actions'), matching: find.byType(FilledButton)),
    );
    expect(main.topRight, Radius.zero);
    expect(main.bottomRight, Radius.zero);
    expect(more.topLeft, Radius.zero);
    expect(more.bottomLeft, Radius.zero);
    expect(main.topLeft, isNot(Radius.zero));
    expect(more.topRight, isNot(Radius.zero));
  });
}
