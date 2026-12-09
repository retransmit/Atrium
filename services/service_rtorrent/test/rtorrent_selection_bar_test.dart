import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_harness.dart';

const List<String> _names = <String>['Start', 'Stop', 'Recheck', 'Label', 'Remove'];

Widget _bar(List<String> calls) => Scaffold(
      body: const SizedBox.expand(),
      bottomNavigationBar: RtorrentSelectionBar(
        onStart: () => calls.add('Start'),
        onStop: () => calls.add('Stop'),
        onRecheck: () => calls.add('Recheck'),
        onLabel: () => calls.add('Label'),
        onRemove: () => calls.add('Remove'),
      ),
    );

void main() {
  testWidgets('shows the five actions in order', (WidgetTester tester) async {
    await pumpRt(tester, _bar(<String>[]));
    double last = -1;
    for (final String n in _names) {
      final double x = tester.getCenter(find.text(n)).dx;
      expect(x, greaterThan(last), reason: n);
      last = x;
    }
  });

  testWidgets('each button calls its own callback', (WidgetTester tester) async {
    final List<String> calls = <String>[];
    await pumpRt(tester, _bar(calls));
    for (final String n in _names) {
      await tester.tap(find.text(n));
    }
    expect(calls, _names);
  });

  for (final double scale in <double>[1.3, 2.0]) {
    testWidgets('fits a small phone at text x$scale', (WidgetTester tester) async {
      await pumpRt(tester, _bar(<String>[]), size: const Size(360, 780), textScale: scale);
      expect(tester.takeException(), isNull);
    });
  }
}
