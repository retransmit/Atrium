import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

class _Recorder implements HttpClientAdapter {
  _Recorder({this.gate});

  /// When set, every answer waits for it.
  final Future<void>? gate;
  final List<String> sent = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options.data as String);
    if (gate != null) await gate;
    return ResponseBody.fromBytes(
      utf8.encode(
        '<?xml version="1.0"?><methodResponse><params><param><value>'
        '<i8>0</i8></value></param></params></methodResponse>',
      ),
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}

Widget _wrap(Widget tab) => Scaffold(body: tab);

final DateTime _now = DateTime(2026, 12, 9, 12);
int _ago(Duration d) => _now.subtract(d).millisecondsSinceEpoch ~/ 1000;

RtorrentFile _file(String path, {int priority = 1, int size = 100}) => RtorrentFile(
      path: path,
      sizeBytes: size,
      sizeChunks: 1,
      priority: priority,
    );

void main() {
  group('Info', () {
    testWidgets('shows six tiles with their values', (WidgetTester tester) async {
      await pumpRt(
        tester,
        _wrap(
          RtorrentInfoTab(
            torrent: rtTorrent(
              state: 1,
              open: true,
              active: true,
              ratio: 70,
              peersComplete: 14,
              peersConnected: 52,
            ),
            times: RtorrentTimes(
              addedAt: DateTime(2026, 12, 8).millisecondsSinceEpoch ~/ 1000,
              startedAt: _ago(const Duration(hours: 2, minutes: 10)),
            ),
            now: _now,
          ),
        ),
      );
      for (final String s in <String>[
        '0.07',
        'Ratio',
        '14 / 52',
        'Seeds / peers',
        'Normal',
        'Priority',
        'Uploaded',
        '2h 10m',
        'Active',
        '8 Dec',
        'Added',
        'Save path',
        '/downloads',
        'Hash',
        'HASH',
      ]) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
    });

    testWidgets('grid tiles are square inside, rounded only at the outer corners',
        (WidgetTester tester) async {
      await pumpRt(
        tester,
        _wrap(RtorrentInfoTab(torrent: rtTorrent(), times: const RtorrentTimes(), now: _now)),
      );
      final List<BorderRadius> r = <BorderRadius>[
        for (final DecoratedBox b in tester.widgetList<DecoratedBox>(
          find.ancestor(of: find.text('Ratio'), matching: find.byType(DecoratedBox)),
        ))
          (b.decoration as BoxDecoration).borderRadius! as BorderRadius,
      ];
      // Ratio is the top-left tile: only its top-left corner is rounded.
      final BorderRadius ratio = r.first;
      expect(ratio.topLeft, isNot(Radius.zero));
      expect(ratio.topRight, Radius.zero);
      expect(ratio.bottomLeft, Radius.zero);
      expect(ratio.bottomRight, Radius.zero);
      final BorderRadius active = (tester
              .widget<DecoratedBox>(
                find.ancestor(of: find.text('Active'), matching: find.byType(DecoratedBox)).first,
              )
              .decoration as BoxDecoration)
          .borderRadius! as BorderRadius;
      expect(active, BorderRadius.zero);
    });

    testWidgets('Active and Added are dashes when not known', (WidgetTester tester) async {
      await pumpRt(
        tester,
        _wrap(RtorrentInfoTab(torrent: rtTorrent(), times: const RtorrentTimes(), now: _now)),
      );
      expect(find.text('-'), findsNWidgets(2));
    });
  });

  group('Files', () {
    testWidgets('folders come first, expanded, and a single file has none',
        (WidgetTester tester) async {
      await pumpRt(
        tester,
        _wrap(
          RtorrentFilesTab(
            instance: rtInstance,
            hash: 'HASH',
            detail: RtorrentDetail(
              files: <RtorrentFile>[_file('README'), _file('casper/vmlinuz')],
            ),
          ),
        ),
      );
      expect(
        tester.getTopLeft(find.text('casper')).dy,
        lessThan(tester.getTopLeft(find.text('README')).dy),
      );
      expect(find.text('vmlinuz'), findsOneWidget);
      await tester.tap(find.text('casper'));
      await tester.pumpAndSettle();
      expect(find.text('vmlinuz'), findsNothing);
    });

    testWidgets('a folder pill sets every file below', (WidgetTester tester) async {
      final _Recorder rec = _Recorder();
      final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = rec;
      await pumpRt(
        tester,
        _wrap(
          RtorrentFilesTab(
            instance: rtInstance,
            hash: 'HASH',
            detail: RtorrentDetail(
              files: <RtorrentFile>[_file('d/a'), _file('d/b'), _file('x')],
            ),
          ),
        ),
        overrides: <Override>[
          rtorrentApiProvider(rtInstance).overrideWith((Ref ref) async => RtorrentApi(dio)),
        ],
      );
      await tester.tap(find.byTooltip('Priority for d'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('High').last);
      await tester.pumpAndSettle();
      expect(rec.sent.first, contains('system.multicall'));
      expect(rec.sent.first, contains('HASH:f0'));
      expect(rec.sent.first, contains('HASH:f1'));
      expect(rec.sent.first, isNot(contains('HASH:f2')));
    });

    testWidgets('a mixed folder says Mixed', (WidgetTester tester) async {
      await pumpRt(
        tester,
        _wrap(
          RtorrentFilesTab(
            instance: rtInstance,
            hash: 'HASH',
            detail: RtorrentDetail(
              files: <RtorrentFile>[_file('d/a', priority: 2), _file('d/b', priority: 0)],
            ),
          ),
        ),
      );
      expect(find.text('Mixed'), findsOneWidget);
    });

    Future<void> pumpFiles(WidgetTester tester, List<RtorrentFile> files) => pumpRt(
          tester,
          _wrap(
            RtorrentFilesTab(
              instance: rtInstance,
              hash: 'HASH',
              detail: RtorrentDetail(files: files),
            ),
          ),
        );

    testWidgets('folders show a folder icon and files an icon for their type',
        (WidgetTester tester) async {
      await pumpFiles(tester, <RtorrentFile>[
        _file('d/movie.MKV'),
        _file('d/movie.srt'),
        _file('disc.iso'),
        _file('notes.txt'),
        _file('pack.zip'),
        _file('song.flac'),
        _file('cover.jpg'),
        _file('weird.xyz'),
      ]);
      expect(find.byIcon(Icons.folder_open), findsOneWidget);
      expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
      expect(find.byIcon(Icons.subtitles_outlined), findsOneWidget);
      expect(find.byIcon(Icons.album_outlined), findsOneWidget);
      expect(find.byIcon(Icons.description_outlined), findsOneWidget);
      expect(find.byIcon(Icons.folder_zip_outlined), findsOneWidget);
      expect(find.byIcon(Icons.music_note_outlined), findsOneWidget);
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      expect(find.byIcon(Icons.insert_drive_file_outlined), findsOneWidget);
      await tester.tap(find.text('d'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.folder_outlined), findsOneWidget);
    });

    testWidgets('a file name lines up with a folder name beside it',
        (WidgetTester tester) async {
      await pumpFiles(tester, <RtorrentFile>[_file('d/a'), _file('x')]);
      expect(tester.getTopLeft(find.text('x')).dx, tester.getTopLeft(find.text('d')).dx);
      // A child sits one level in from its folder.
      expect(
        tester.getTopLeft(find.text('a')).dx,
        greaterThan(tester.getTopLeft(find.text('d')).dx),
      );
    });

    testWidgets('a nested row draws one guide line per level', (WidgetTester tester) async {
      await pumpFiles(tester, <RtorrentFile>[_file('d/e/f')]);
      await tester.tap(find.text('e'));
      await tester.pumpAndSettle();
      Finder guides(String name) => find.descendant(
            of: find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first,
            matching: find.byWidgetPredicate(
              (Widget w) => w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith('rt-tree-guide'),
            ),
          );
      expect(guides('d'), findsNothing);
      expect(guides('e'), findsOneWidget);
      expect(guides('f'), findsNWidgets(2));
    });

    testWidgets('a folder shows how far along its files are', (WidgetTester tester) async {
      await pumpFiles(tester, <RtorrentFile>[
        const RtorrentFile(path: 'd/a', sizeBytes: 100, sizeChunks: 4, completedChunks: 4),
        const RtorrentFile(path: 'd/b', sizeBytes: 100, sizeChunks: 4),
      ]);
      expect(find.text('50% · 2 files · 200 B'), findsOneWidget);
    });

    testWidgets('a skipped file is dimmed', (WidgetTester tester) async {
      await pumpFiles(tester, <RtorrentFile>[_file('a', priority: 0), _file('b')]);
      final Color? skipped = tester.widget<Text>(find.text('a')).style?.color;
      final Color? kept = tester.widget<Text>(find.text('b')).style?.color;
      expect(skipped, isNotNull);
      expect(skipped, isNot(kept));
    });
  });

  group('Peers', () {
    testWidgets('shows client and rates, and Unknown client when blank',
        (WidgetTester tester) async {
      await pumpRt(
        tester,
        _wrap(
          const RtorrentPeersTab(
            detail: RtorrentDetail(
              peers: <RtorrentPeer>[
                RtorrentPeer(address: '10.0.0.5', client: 'qBittorrent 5.0', downRate: 2048),
                RtorrentPeer(address: '10.0.0.6'),
              ],
            ),
          ),
        ),
      );
      expect(find.text('qBittorrent 5.0'), findsOneWidget);
      expect(find.text('Unknown client'), findsOneWidget);
      expect(find.textContaining('2.0 KB/s'), findsOneWidget);
    });
  });

  group('Trackers', () {
    Future<void> pumpTracker(WidgetTester tester, RtorrentTracker t) => pumpRt(
          tester,
          _wrap(RtorrentTrackersTab(instance: rtInstance, hash: 'HASH', detail: RtorrentDetail(trackers: <RtorrentTracker>[t]), now: _now)),
        );

    testWidgets('a working tracker shows seeds, leechers and last announce',
        (WidgetTester tester) async {
      await pumpTracker(
        tester,
        RtorrentTracker(
          url: 'http://t/a',
          isEnabled: true,
          seeds: 14,
          leechers: 52,
          successes: 3,
          lastActivity: _ago(const Duration(minutes: 12)),
        ),
      );
      expect(find.textContaining('Working'), findsOneWidget);
      expect(find.textContaining('14 seeds · 52 leechers'), findsOneWidget);
      expect(find.textContaining('Last announce 12m ago'), findsOneWidget);
    });

    testWidgets('a failing tracker says Failing', (WidgetTester tester) async {
      await pumpTracker(tester, const RtorrentTracker(url: 'u', isEnabled: true, failures: 2));
      expect(find.textContaining('Failing'), findsOneWidget);
    });

    RtorrentDetail three() => const RtorrentDetail(
          trackers: <RtorrentTracker>[
            RtorrentTracker(url: 'http://a/announce', isEnabled: true),
            RtorrentTracker(url: 'udp://b:6969', group: 1, isEnabled: true),
            RtorrentTracker(url: 'dht://', group: 2),
          ],
        );

    Future<HttpClientAdapter> pumpEditable(
      WidgetTester tester,
      HttpClientAdapter rpc, {
      RtorrentDetail? detail,
    }) async {
      final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = rpc;
      await pumpRt(
        tester,
        _wrap(
          RtorrentTrackersTab(
            instance: rtInstance,
            hash: 'HASH',
            detail: detail ?? three(),
            now: _now,
          ),
        ),
        overrides: <Override>[
          rtorrentApiProvider(rtInstance).overrideWith((Ref ref) async => RtorrentApi(dio)),
        ],
      );
      return rpc;
    }

    testWidgets('each tracker has a switch showing whether it is enabled',
        (WidgetTester tester) async {
      await pumpEditable(tester, _Recorder());
      final List<bool> values = <bool>[
        for (final Switch sw in tester.widgetList<Switch>(find.byType(Switch))) sw.value,
      ];
      expect(values, <bool>[true, true, false]);
    });

    testWidgets('turning a tracker off sends t.is_enabled.set for its index',
        (WidgetTester tester) async {
      final _Recorder rec = _Recorder();
      await pumpEditable(tester, rec);
      await tester.tap(find.byType(Switch).at(1));
      await tester.pumpAndSettle();
      expect(rec.sent.single, contains('t.is_enabled.set'));
      expect(rec.sent.single, contains('<string>HASH:t1</string>'));
      expect(rec.sent.single, matches(RegExp(r'<(i4|i8|int)>0</(i4|i8|int)>')));
    });

    testWidgets('a switch keeps the asked value until the server says otherwise',
        (WidgetTester tester) async {
      final ValueNotifier<RtorrentDetail> detail = ValueNotifier<RtorrentDetail>(three());
      addTearDown(detail.dispose);
      final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = _Recorder();
      await pumpRt(
        tester,
        _wrap(
          ValueListenableBuilder<RtorrentDetail>(
            valueListenable: detail,
            builder: (BuildContext context, RtorrentDetail d, Widget? _) => RtorrentTrackersTab(
              instance: rtInstance,
              hash: 'HASH',
              detail: d,
              now: _now,
            ),
          ),
        ),
        overrides: <Override>[
          rtorrentApiProvider(rtInstance).overrideWith((Ref ref) async => RtorrentApi(dio)),
        ],
      );
      bool first() => tester.widget<Switch>(find.byType(Switch).first).value;
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      // The call went through, but the refreshed list has not arrived yet.
      expect(first(), isFalse);
      // A fresh list arrives that still has it on (another client turned it
      // back on): the switch follows the server now.
      detail.value = const RtorrentDetail(
        trackers: <RtorrentTracker>[
          RtorrentTracker(url: 'http://a/announce', isEnabled: true, seeds: 4),
          RtorrentTracker(url: 'udp://b:6969', group: 1, isEnabled: true),
          RtorrentTracker(url: 'dht://', group: 2),
        ],
      );
      await tester.pump();
      expect(first(), isTrue);
      expect(tester.widget<Switch>(find.byType(Switch).first).onChanged, isNotNull);
    });

    testWidgets("a failed toggle shows the error and keeps the server's state",
        (WidgetTester tester) async {
      await pumpEditable(tester, _Faulting());
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not update:'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
    });

    testWidgets('Add tracker refuses a URL that is not http, https or udp',
        (WidgetTester tester) async {
      final _Recorder rec = _Recorder();
      await pumpEditable(tester, rec);
      await tester.tap(find.text('Add tracker'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Tracker URL'), 'ftp://x');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(find.text('Use an http, https or udp tracker URL.'), findsOneWidget);
      expect(rec.sent, isEmpty);
    });

    testWidgets('a new tracker goes one tier after the highest', (WidgetTester tester) async {
      final _Recorder rec = _Recorder();
      await pumpEditable(tester, rec);
      await tester.tap(find.text('Add tracker'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Tracker URL'),
        'https://new.example/announce',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(rec.sent.single, contains('d.tracker.insert'));
      expect(rec.sent.single, contains('<string>3</string>'));
      expect(rec.sent.single, contains('<string>https://new.example/announce</string>'));
    });

    testWidgets('a new tracker never goes past tier 32, the last rTorrent allows',
        (WidgetTester tester) async {
      final _Recorder rec = _Recorder();
      await pumpEditable(
        tester,
        rec,
        detail: const RtorrentDetail(
          trackers: <RtorrentTracker>[RtorrentTracker(url: 'http://a/announce', group: 32)],
        ),
      );
      await tester.tap(find.text('Add tracker'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Tracker URL'), 'https://n.example/a');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(rec.sent.single, contains('<string>32</string>'));
    });

    testWidgets('an empty list still offers Add tracker', (WidgetTester tester) async {
      await pumpEditable(tester, _Recorder(), detail: const RtorrentDetail());
      expect(find.text('No trackers'), findsOneWidget);
      expect(find.text('Add tracker'), findsOneWidget);
    });

    testWidgets('the tab fits a small phone at large text', (WidgetTester tester) async {
      final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = _Recorder();
      await pumpRt(
        tester,
        _wrap(RtorrentTrackersTab(instance: rtInstance, hash: 'HASH', detail: three(), now: _now)),
        overrides: <Override>[
          rtorrentApiProvider(rtInstance).overrideWith((Ref ref) async => RtorrentApi(dio)),
        ],
        size: const Size(360, 780),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a disabled tracker says Disabled', (WidgetTester tester) async {
      await pumpTracker(tester, const RtorrentTracker(url: 'u'));
      expect(find.textContaining('Disabled'), findsOneWidget);
    });
  });

  testWidgets('each tab fits a small phone at large text', (WidgetTester tester) async {
    final String long = 'x' * 160;
    for (final Widget tab in <Widget>[
      RtorrentInfoTab(torrent: rtTorrent(name: long), times: const RtorrentTimes(), now: _now),
      RtorrentFilesTab(
        instance: rtInstance,
        hash: 'HASH',
        detail: RtorrentDetail(files: <RtorrentFile>[_file('$long/$long')]),
      ),
      RtorrentPeersTab(
        detail: RtorrentDetail(peers: <RtorrentPeer>[RtorrentPeer(address: long, client: long)]),
      ),
      RtorrentTrackersTab(
        instance: rtInstance,
        hash: 'HASH',
        detail: RtorrentDetail(trackers: <RtorrentTracker>[RtorrentTracker(url: 'http://$long')]),
        now: _now,
      ),
    ]) {
      await pumpRt(tester, _wrap(tab), size: const Size(360, 780), textScale: 1.3);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a deep folder tree fits a small phone at large text', (WidgetTester tester) async {
    final String deep = List<String>.generate(14, (int i) => 'folder$i').join('/');
    await pumpRt(
      tester,
      _wrap(
        RtorrentFilesTab(
          instance: rtInstance,
          hash: 'HASH',
          detail: RtorrentDetail(files: <RtorrentFile>[_file('$deep/file.bin')]),
        ),
      ),
      size: const Size(360, 780),
      textScale: 1.3,
    );
    // Open every folder down to the file.
    for (int i = 1; i < 14; i++) {
      // The list builds lazily, so scroll the row into being first.
      await tester.scrollUntilVisible(find.text('folder$i'), 200);
      await tester.ensureVisible(find.text('folder$i'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('folder$i'));
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(find.text('file.bin'), 200);
    expect(find.text('file.bin'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving the tab mid-update shows no false error', (WidgetTester tester) async {
    final Completer<void> gate = Completer<void>();
    final _Recorder rec = _Recorder(gate: gate.future);
    final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = rec;
    final ValueNotifier<bool> show = ValueNotifier<bool>(true);
    await pumpRt(
      tester,
      Scaffold(
        body: ValueListenableBuilder<bool>(
          valueListenable: show,
          builder: (BuildContext context, bool on, Widget? _) => on
              ? RtorrentFilesTab(
                  instance: rtInstance,
                  hash: 'HASH',
                  detail: RtorrentDetail(files: <RtorrentFile>[_file('x')]),
                )
              : const SizedBox.shrink(),
        ),
      ),
      overrides: <Override>[
        rtorrentApiProvider(rtInstance).overrideWith((Ref ref) async => RtorrentApi(dio)),
      ],
    );
    await tester.tap(find.byTooltip('Priority for x'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('High').last);
    await tester.pump();
    show.value = false;
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not update'), findsNothing);
  });
}

/// Answers every call with an XML-RPC fault.
class _Faulting implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromBytes(
        utf8.encode(
          '<?xml version="1.0"?><methodResponse><fault><value><struct>'
          '<member><name>faultCode</name><value><i4>-500</i4></value></member>'
          '<member><name>faultString</name><value><string>nope</string></value></member>'
          '</struct></value></fault></methodResponse>',
        ),
        200,
      );

  @override
  void close({bool force = false}) {}
}

