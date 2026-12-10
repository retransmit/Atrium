import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_harness.dart';

/// A button that opens [open] and keeps what it returned.
class _Opener<T> extends StatefulWidget {
  const _Opener(this.open);

  final Future<T?> Function(BuildContext context) open;

  @override
  State<_Opener<T>> createState() => _OpenerState<T>();
}

class _OpenerState<T> extends State<_Opener<T>> {
  T? result;
  bool done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async {
              final T? r = await widget.open(context);
              setState(() {
                result = r;
                done = true;
              });
            },
            child: const Text('open'),
          ),
        ),
      );
}

Future<_OpenerState<T>> _open<T>(
  WidgetTester tester,
  Future<T?> Function(BuildContext context) open,
) async {
  await pumpRt(tester, _Opener<T>(open));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return tester.state<_OpenerState<T>>(find.byType(_Opener<T>));
}

Future<String?> _label(BuildContext c) =>
    pickRtorrentLabel(c, current: 'Linux', labels: const <String>['Linux', 'Security']);

Future<String?> _location(BuildContext c) =>
    pickRtorrentLocation(c, current: '/downloads/complete');

void main() {
  group('label dialog', () {
    testWidgets('returns the typed label trimmed', (WidgetTester tester) async {
      final _OpenerState<String> s = await _open<String>(tester, _label);
      await tester.enterText(find.byType(TextField), '  Films ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(s.result, 'Films');
    });

    testWidgets('a chip picks an existing label', (WidgetTester tester) async {
      final _OpenerState<String> s = await _open<String>(tester, _label);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Security'));
      await tester.pumpAndSettle();
      expect(s.result, 'Security');
    });

    testWidgets('No label returns empty', (WidgetTester tester) async {
      final _OpenerState<String> s = await _open<String>(tester, _label);
      await tester.tap(find.widgetWithText(ChoiceChip, 'No label'));
      await tester.pumpAndSettle();
      expect(s.result, '');
    });

    testWidgets('Cancel returns null and closes cleanly', (WidgetTester tester) async {
      final _OpenerState<String> s = await _open<String>(tester, _label);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(s.done, isTrue);
      expect(s.result, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('location dialog', () {
    testWidgets('shows the warning and returns the new folder', (WidgetTester tester) async {
      final _OpenerState<String> s = await _open<String>(tester, _location);
      expect(
        find.text(
          "This doesn't move the files. Move them on the server first, or the "
          'torrent will show as missing.',
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), ' /data/new ');
      await tester.tap(find.widgetWithText(FilledButton, 'Set location'));
      await tester.pumpAndSettle();
      expect(s.result, '/data/new');
    });

    testWidgets('returns null when unchanged', (WidgetTester tester) async {
      final _OpenerState<String> s = await _open<String>(tester, _location);
      await tester.tap(find.widgetWithText(FilledButton, 'Set location'));
      await tester.pumpAndSettle();
      expect(s.done, isTrue);
      expect(s.result, isNull);
    });

    testWidgets('Cancel closes cleanly', (WidgetTester tester) async {
      final _OpenerState<String> s = await _open<String>(tester, _location);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(s.result, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('priority dialog returns null when unchanged', (WidgetTester tester) async {
    final _OpenerState<int> s = await _open<int>(tester, (BuildContext c) => pickRtorrentPriority(c, 2));
    await tester.tap(find.text('Normal'));
    await tester.pumpAndSettle();
    expect(s.done, isTrue);
    expect(s.result, isNull);
  });

  testWidgets('priority dialog returns the new value', (WidgetTester tester) async {
    final _OpenerState<int> s = await _open<int>(tester, (BuildContext c) => pickRtorrentPriority(c, 2));
    await tester.tap(find.text('High'));
    await tester.pumpAndSettle();
    expect(s.result, 3);
  });
}
