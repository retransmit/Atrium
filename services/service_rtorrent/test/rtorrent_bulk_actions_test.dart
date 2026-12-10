import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

/// A button that runs [action] with its own context, keeping the result.
class _Host extends StatelessWidget {
  const _Host(this.action);

  final Future<void> Function(BuildContext context) action;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => action(context),
              child: const Text('go'),
            ),
          ),
        ),
      );
}

List<RtorrentTorrent> _many(int n, {String label = ''}) => <RtorrentTorrent>[
      for (int i = 0; i < n; i++)
        rtSeeding(name: 'torrent $i', label: label).copyWith(hash: 'h$i'),
    ];

void main() {
  testWidgets('confirm names up to three torrents and counts the rest',
      (WidgetTester tester) async {
    await pumpRt(tester, _Host((BuildContext c) => confirmRtorrentRemoveMany(c, _many(5))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Remove 5 torrents'), findsOneWidget);
    for (int i = 0; i < 3; i++) {
      expect(find.text('torrent $i'), findsOneWidget);
    }
    expect(find.text('torrent 3'), findsNothing);
    expect(find.text('and 2 more'), findsOneWidget);
    expect(
      find.text(
        'rTorrent cannot delete the downloaded files. They stay on the server '
        'until you remove them there.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('confirm returns false on Cancel', (WidgetTester tester) async {
    bool? result;
    await pumpRt(
      tester,
      _Host((BuildContext c) async => result = await confirmRtorrentRemoveMany(c, _many(2))),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('one torrent says Remove torrent', (WidgetTester tester) async {
    await pumpRt(tester, _Host((BuildContext c) => confirmRtorrentRemoveMany(c, _many(1))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Remove torrent'), findsOneWidget);
  });

  bool chipSelected(WidgetTester tester, String text) =>
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, text)).selected;

  testWidgets('the shared label is preselected', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _Host(
        (BuildContext c) =>
            pickRtorrentLabelForMany(c, _many(2, label: 'linux'), <String>['linux', 'iso']),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(chipSelected(tester, 'linux'), isTrue);
  });

  testWidgets('mixed labels preselect none', (WidgetTester tester) async {
    await pumpRt(
      tester,
      _Host(
        (BuildContext c) => pickRtorrentLabelForMany(
          c,
          <RtorrentTorrent>[..._many(1, label: 'linux'), ..._many(1, label: 'iso')],
          <String>['linux', 'iso'],
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(chipSelected(tester, 'linux'), isFalse);
    expect(chipSelected(tester, 'iso'), isFalse);
  });
}
