import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_technitium/service_technitium.dart';

import 'support/technitium_test_instance.dart';

TechnitiumQueryEntry _e(int row) => TechnitiumQueryEntry(
      rowNumber: row,
      qname: 'q$row.example',
      qtype: 'A',
      clientIp: '10.0.0.1',
      responseType: 'Recursive',
      rcode: 'NoError',
      protocol: 'Udp',
      roundTripTimeMs: 0,
      answer: '',
    );

/// A log of [total] entries, newest (highest row number) first, [per] a page.
TechnitiumQueryLogPage _page(int page, {int total = 120, int per = 50, int shift = 0}) {
  final int newest = total + shift;
  final int first = newest - (page - 1) * per;
  final List<TechnitiumQueryEntry> rows = <TechnitiumQueryEntry>[
    for (int r = first; r > first - per && r > 0; r--) _e(r),
  ];
  return TechnitiumQueryLogPage(
    entries: rows,
    pageNumber: page,
    totalPages: (newest / per).ceil(),
    totalEntries: newest,
  );
}

class _Calls {
  final List<(int, String, String)> asked = <(int, String, String)>[];
  int shift = 0;
  bool failNext = false;
}

(ProviderContainer, _Calls) _container() {
  final _Calls calls = _Calls();
  final ProviderContainer c = ProviderContainer(
    overrides: <Override>[
      technitiumQueryLogLoaderProvider(technitiumTestInstance).overrideWithValue(
        ({required int page, required String filter, required String search}) async {
          calls.asked.add((page, filter, search));
          if (calls.failNext) {
            calls.failNext = false;
            throw Exception('timed out');
          }
          return _page(page, shift: calls.shift);
        },
      ),
    ],
  );
  return (c, calls);
}

Future<TechnitiumQueryLogState> _settle(ProviderContainer c) async {
  for (int i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  return c.read(technitiumQueryLogProvider(technitiumTestInstance));
}

void main() {
  late ProviderContainer c;
  late _Calls calls;
  late ProviderSubscription<TechnitiumQueryLogState> keep;

  setUp(() {
    (c, calls) = _container();
    keep = c.listen(technitiumQueryLogProvider(technitiumTestInstance), (_, __) {});
  });

  tearDown(() {
    keep.close();
    c.dispose();
  });

  TechnitiumQueryLog log() => c.read(technitiumQueryLogProvider(technitiumTestInstance).notifier);

  test('reads the first page', () async {
    final TechnitiumQueryLogState s = await _settle(c);
    expect(s.entries, hasLength(50));
    expect(s.entries.first.rowNumber, 120);
    expect(s.totalEntries, 120);
    expect(calls.asked.single.$1, 1);
  });

  test('loadMore adds the next page below', () async {
    await _settle(c);
    await log().loadMore();
    final TechnitiumQueryLogState s = await _settle(c);
    expect(s.entries, hasLength(100));
    expect(s.entries.last.rowNumber, 21);
    expect(calls.asked.map(((int, String, String) a) => a.$1), <int>[1, 2]);
  });

  test('stops at the last page', () async {
    await _settle(c);
    await log().loadMore();
    await log().loadMore();
    TechnitiumQueryLogState s = await _settle(c);
    expect(s.entries, hasLength(120));
    expect(s.reachedEnd, isTrue);
    await log().loadMore();
    s = await _settle(c);
    expect(calls.asked, hasLength(3));
  });

  test('a query already shown is not shown twice when the log grows', () async {
    await _settle(c);
    // Ten new queries arrive: page 2 now starts with ten rows from page 1.
    calls.shift = 10;
    await log().loadMore();
    final TechnitiumQueryLogState s = await _settle(c);
    final List<int> rows = <int>[for (final TechnitiumQueryEntry e in s.entries) e.rowNumber];
    expect(rows.toSet().length, rows.length);
    expect(rows, hasLength(90));
  });

  test('changing the filter starts again from page 1', () async {
    await _settle(c);
    await log().loadMore();
    await _settle(c);
    c.read(technitiumQueryLogFilterProvider(technitiumTestInstance).notifier).state = 'Blocked';
    final TechnitiumQueryLogState s = await _settle(c);
    expect(s.entries, hasLength(50));
    expect(calls.asked.last, (1, 'Blocked', ''));
  });

  test('a failed older page keeps what is shown and can be retried', () async {
    await _settle(c);
    calls.failNext = true;
    await log().loadMore();
    TechnitiumQueryLogState s = await _settle(c);
    expect(s.entries, hasLength(50));
    expect(s.error, isNotNull);
    expect(s.wantsMore, isFalse);
    await log().loadMore();
    s = await _settle(c);
    expect(s.entries, hasLength(100));
    expect(s.error, isNull);
  });

  test('reload reads from the top again', () async {
    await _settle(c);
    await log().loadMore();
    await _settle(c);
    await log().reload();
    final TechnitiumQueryLogState s = await _settle(c);
    expect(s.entries, hasLength(50));
    expect(calls.asked.last.$1, 1);
  });

  test('a first page that fails is an error with nothing shown', () async {
    keep.close();
    c.dispose();
    (c, calls) = _container();
    calls.failNext = true;
    keep = c.listen(technitiumQueryLogProvider(technitiumTestInstance), (_, __) {});
    final TechnitiumQueryLogState s = await _settle(c);
    expect(s.entries, isEmpty);
    expect(s.error, isNotNull);
    expect(s.loading, isFalse);
  });

  group('tab', () {
    Future<_Calls> pumpTab(WidgetTester tester) async {
      final _Calls calls = _Calls();
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            technitiumQueryLogLoaderProvider(technitiumTestInstance).overrideWithValue(
              ({required int page, required String filter, required String search}) async {
                calls.asked.add((page, filter, search));
                return _page(page);
              },
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: TechnitiumQueryLogTab(instance: technitiumTestInstance)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return calls;
    }

    testWidgets('has no page buttons', (WidgetTester tester) async {
      await pumpTab(tester);
      expect(find.byIcon(Icons.chevron_left), findsNothing);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      expect(find.textContaining('Page 1 of'), findsNothing);
    });

    testWidgets('reaching the end of the list reads older queries',
        (WidgetTester tester) async {
      final _Calls calls = await pumpTab(tester);
      expect(calls.asked.map(((int, String, String) a) => a.$1), <int>[1]);
      for (int i = 0; i < 40 && calls.asked.length < 3; i++) {
        await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
        await tester.pump();
        await tester.pump();
      }
      expect(calls.asked.map(((int, String, String) a) => a.$1), <int>[1, 2, 3]);
      await tester.drag(find.byType(ListView).last, const Offset(0, -10000));
      await tester.pump();
      await tester.pump();
      expect(find.text('End of the query log'), findsOneWidget);
    });
  });

  test('old rows deleted by retention neither repeat nor drop entries', () async {
    // A log held newest first; a row's number is its rank from the oldest,
    // as Query Logs (Sqlite) reports it.
    final List<String> names = <String>[for (int i = 120; i > 0; i--) 'n$i'];
    TechnitiumQueryLogPage pageOf(int page) {
      final int start = (page - 1) * 50;
      final List<TechnitiumQueryEntry> rows = <TechnitiumQueryEntry>[
        for (int i = start; i < start + 50 && i < names.length; i++)
          TechnitiumQueryEntry(
            rowNumber: names.length - i,
            qname: names[i],
            qtype: 'A',
            clientIp: '10.0.0.1',
            responseType: 'Recursive',
            rcode: 'NoError',
            protocol: 'Udp',
            roundTripTimeMs: 0,
            answer: '',
          ),
      ];
      return TechnitiumQueryLogPage(
        entries: rows,
        pageNumber: page,
        totalPages: (names.length / 50).ceil(),
        totalEntries: names.length,
      );
    }

    final ProviderContainer rc = ProviderContainer(
      overrides: <Override>[
        technitiumQueryLogLoaderProvider(technitiumTestInstance).overrideWithValue(
          ({required int page, required String filter, required String search}) async =>
              pageOf(page),
        ),
      ],
    );
    addTearDown(rc.dispose);
    final ProviderSubscription<TechnitiumQueryLogState> k =
        rc.listen(technitiumQueryLogProvider(technitiumTestInstance), (_, __) {});
    addTearDown(k.close);
    await _settle(rc);
    // Retention clears the ten oldest rows: every rank drops by ten.
    names.removeRange(names.length - 10, names.length);
    await rc.read(technitiumQueryLogProvider(technitiumTestInstance).notifier).loadMore();
    final TechnitiumQueryLogState s = await _settle(rc);
    expect(
      s.entries.map((TechnitiumQueryEntry e) => e.qname).toList(),
      names.take(100).toList(),
    );
  });

  testWidgets('the end of the list does not claim queries that are not shown',
      (WidgetTester tester) async {
    int calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          technitiumQueryLogLoaderProvider(technitiumTestInstance).overrideWithValue(
            ({required int page, required String filter, required String search}) async {
              calls++;
              // Ten new queries arrive after the first page.
              return _page(page, shift: calls == 1 ? 0 : 10);
            },
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: TechnitiumQueryLogTab(instance: technitiumTestInstance)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    for (int i = 0; i < 60 && find.textContaining('shown').evaluate().isEmpty &&
        find.text('End of the query log').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
      await tester.pump();
      await tester.pump();
    }
    expect(find.text('All 130 queries shown'), findsNothing);
    expect(find.text('End of the query log'), findsOneWidget);
  });
}

