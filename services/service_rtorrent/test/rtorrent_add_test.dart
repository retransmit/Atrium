import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

/// Records what was asked of it and answers with a canned body.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body, {this.status = 200, this.gate});

  final List<RequestOptions> requests = <RequestOptions>[];
  final List<int> body;
  final int status;

  /// When set, every answer waits for it.
  final Future<void>? gate;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (gate != null) await gate;
    return ResponseBody.fromBytes(body, status);
  }

  @override
  void close({bool force = false}) {}
}

const String _okResponse = '<?xml version="1.0"?><methodResponse><params>'
    '<param><value><i8>0</i8></value></param></params></methodResponse>';

({RtorrentApi api, _FakeAdapter rpc, _FakeAdapter fetch}) _build({
  List<int>? torrentBytes,
  int fetchStatus = 200,
}) {
  final _FakeAdapter rpc = _FakeAdapter(utf8.encode(_okResponse));
  final _FakeAdapter fetch = _FakeAdapter(
    torrentBytes ?? <int>[1, 2, 3, 4, 5],
    status: fetchStatus,
  );
  final Dio rpcDio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))
    ..httpClientAdapter = rpc;
  final Dio fetchDio = Dio()..httpClientAdapter = fetch;
  return (api: RtorrentApi(rpcDio, fetchDio: fetchDio), rpc: rpc, fetch: fetch);
}

void main() {
  group('addUrl', () {
    // A magnet has nothing to pre-fetch, so it goes straight to rTorrent.
    test('hands a magnet to load.start_verbose untouched', () async {
      final r = _build();
      const String magnet = 'magnet:?xt=urn:btih:ABC123&dn=thing';
      await r.api.addUrl(magnet);

      expect(r.fetch.requests, isEmpty, reason: 'must not fetch a magnet');
      expect(r.rpc.requests, hasLength(1));
      final String sent = r.rpc.requests.single.data as String;
      expect(sent, contains('load.start_verbose'));
      // The & in a magnet's query is XML-escaped on the way out, which is the
      // codec doing its job rather than the link being mangled.
      expect(sent, contains('magnet:?xt=urn:btih:ABC123&amp;dn=thing'));
    });

    test('uses load.verbose when adding stopped', () async {
      final r = _build();
      await r.api.addUrl('magnet:?xt=urn:btih:ABC123', start: false);
      final String sent = r.rpc.requests.single.data as String;
      expect(sent, contains('load.verbose'));
      expect(sent, isNot(contains('load.start_verbose')));
    });

    // rTorrent answers 0 and then silently does nothing for an http(s)
    // .torrent, so the app downloads it and sends the bytes instead.
    test('downloads an http .torrent and sends it as raw bytes', () async {
      final List<int> torrent = <int>[100, 56, 58, 97, 110];
      final r = _build(torrentBytes: torrent);
      await r.api.addUrl('https://example.test/thing.torrent');

      expect(r.fetch.requests, hasLength(1));
      expect(
        r.fetch.requests.single.path,
        'https://example.test/thing.torrent',
      );

      final String sent = r.rpc.requests.single.data as String;
      expect(sent, contains('load.raw_start_verbose'));
      expect(sent, contains(base64Encode(torrent)));
      // The URL itself must not be forwarded once we have the bytes.
      expect(sent, isNot(contains('example.test')));
    });

    test('a plain http URL takes the same path as https', () async {
      final r = _build();
      await r.api.addUrl('http://example.test/thing.torrent');
      expect(r.fetch.requests, hasLength(1));
      expect(
        r.rpc.requests.single.data as String,
        contains('load.raw_start_verbose'),
      );
    });

    // A dead link is the common mistake, and it must read as a download
    // failure rather than as rTorrent rejecting something.
    test('a failed download is reported and nothing is sent on', () async {
      final r = _build(fetchStatus: 404);
      await expectLater(
        r.api.addUrl('https://example.test/missing.torrent'),
        throwsA(isA<NetworkBadResponseException>()),
      );
      expect(r.rpc.requests, isEmpty, reason: 'nothing should reach rTorrent');
    });

    test('an empty download is reported rather than sent on', () async {
      final r = _build(torrentBytes: <int>[]);
      await expectLater(
        r.api.addUrl('https://example.test/nothing.torrent'),
        throwsA(isA<NetworkBadResponseException>()),
      );
      expect(r.rpc.requests, isEmpty, reason: 'nothing should reach rTorrent');
    });

    test('a destination becomes a d.directory.set command', () async {
      final r = _build();
      await r.api.addUrl(
        'magnet:?xt=urn:btih:ABC123',
        directory: '/downloads/films',
      );
      // Quotes need no escaping in element text, so the command reaches
      // rTorrent exactly as it must parse it.
      expect(
        r.rpc.requests.single.data as String,
        contains('d.directory.set="/downloads/films"'),
      );
    });

    test('no destination adds no extra command', () async {
      final r = _build();
      await r.api.addUrl('magnet:?xt=urn:btih:ABC123');
      expect(
        r.rpc.requests.single.data as String,
        isNot(contains('d.directory.set')),
      );
    });
  });

  group('addFile', () {
    test('sends the bytes as base64 to load.raw_start_verbose', () async {
      final r = _build();
      final Uint8List bytes = Uint8List.fromList(<int>[9, 8, 7]);
      await r.api.addFile(bytes);
      final String sent = r.rpc.requests.single.data as String;
      expect(sent, contains('load.raw_start_verbose'));
      expect(sent, contains('<base64>${base64Encode(bytes)}</base64>'));
    });

    test('adds stopped with load.raw_verbose', () async {
      final r = _build();
      await r.api.addFile(Uint8List.fromList(<int>[1]), start: false);
      expect(
        r.rpc.requests.single.data as String,
        contains('load.raw_verbose'),
      );
    });
  });

  group('folder suggestions', () {
    RtorrentTorrent at(String name, String dir) =>
        rtSeeding(name: name).copyWith(hash: name, directory: dir);

    test("strip a multi-file torrent's own folder", () {
      expect(
        rtorrentFolderSuggestions(<RtorrentTorrent>[at('Pack', '/d/Linux/Pack')]),
        <String>['/d/Linux'],
      );
    });

    test('count and cap', () {
      final List<RtorrentTorrent> all = <RtorrentTorrent>[
        at('a.iso', '/d/b'),
        at('b.iso', '/d/a/'),
        at('c.iso', '/d/a'),
        at('d.iso', '/d/c'),
      ];
      expect(rtorrentFolderSuggestions(all), <String>['/d/a', '/d/b', '/d/c']);
      expect(rtorrentFolderSuggestions(all, max: 2), <String>['/d/a', '/d/b']);
    });
  });

  group('sheet', () {
    Future<_FakeAdapter> openSheet(
      WidgetTester tester, {
      List<TorrentFileArg>? files,
      Size size = const Size(412, 915),
      double textScale = 1,
      Future<void>? gate,
      bool stacked = false,
    }) async {
      final _FakeAdapter rpc = _FakeAdapter(utf8.encode(_okResponse), gate: gate);
      final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = rpc;
      await pumpRt(
        tester,
        // Stacked: the screen with the button sits on a base screen, as the
        // rTorrent screen sits on the dashboard in the app.
        stacked
            ? Scaffold(
                body: Builder(
                  builder: (BuildContext context) => TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (BuildContext context) => Scaffold(
                          body: TextButton(
                            onPressed: () =>
                                showRtorrentAddSheet(context, rtInstance, initialFiles: files),
                            child: const Text('open'),
                          ),
                        ),
                      ),
                    ),
                    child: const Text('base'),
                  ),
                ),
              )
            : Scaffold(
                body: Builder(
                  builder: (BuildContext context) => TextButton(
                    onPressed: () => showRtorrentAddSheet(context, rtInstance, initialFiles: files),
                    child: const Text('open'),
                  ),
                ),
              ),
        overrides: <Override>[
          ...rtOverrides(
            torrents: <RtorrentTorrent>[
              rtSeeding(name: 'deb.iso', label: 'Linux').copyWith(hash: 'a', directory: '/downloads/complete/Linux'),
            ],
          ),
          rtorrentApiProvider(rtInstance).overrideWith((Ref ref) async => RtorrentApi(dio)),
          rtorrentDefaultDirectoryProvider(rtInstance)
              .overrideWith((Ref ref) async => '/downloads/temp/'),
        ],
        size: size,
        textScale: textScale,
      );
      // Load the list the chips come from before the sheet reads it.
      await tester.pump();
      if (stacked) {
        await tester.tap(find.text('base'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return rpc;
    }

    String sent(_FakeAdapter rpc, int i) => rpc.requests[i].data as String;

    testWidgets('shows label chips from the torrents in use', (WidgetTester tester) async {
      await openSheet(tester);
      expect(find.widgetWithText(ChoiceChip, 'Linux'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'No label'), findsOneWidget);
    });

    testWidgets("the default folder is the field's hint", (WidgetTester tester) async {
      await openSheet(tester);
      expect(find.text('Default: /downloads/temp/'), findsOneWidget);
    });

    testWidgets('tapping a folder suggestion fills the field', (WidgetTester tester) async {
      await openSheet(tester);
      await tester.tap(find.widgetWithText(ActionChip, '/downloads/complete/Linux'));
      await tester.pump();
      expect(
        find.widgetWithText(TextField, '/downloads/complete/Linux'),
        findsOneWidget,
      );
    });

    testWidgets('a picked label is sent with the add', (WidgetTester tester) async {
      final _FakeAdapter rpc = await openSheet(tester);
      await tester.enterText(find.byType(TextField).first, 'magnet:?xt=urn:btih:abc');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Linux'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(sent(rpc, rpc.requests.length - 1), contains('d.custom1.set="Linux"'));
    });

    testWidgets('a label is sent with every file of a batch', (WidgetTester tester) async {
      final _FakeAdapter rpc = await openSheet(
        tester,
        files: <TorrentFileArg>[
          (bytes: Uint8List.fromList(<int>[1]), name: 'a.torrent'),
          (bytes: Uint8List.fromList(<int>[2]), name: 'b.torrent'),
        ],
      );
      await tester.enterText(find.widgetWithText(TextField, 'New label'), 'ISOs');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Add 2'));
      await tester.pumpAndSettle();
      final List<String> loads = <String>[
        for (final RequestOptions r in rpc.requests)
          if ((r.data as String).contains('load.raw')) r.data as String,
      ];
      expect(loads, hasLength(2));
      for (final String body in loads) {
        expect(body, contains('d.custom1.set="ISOs"'));
      }
    });

    testWidgets('closing the sheet while an add is on its way leaves the screen alone',
        (WidgetTester tester) async {
      final Completer<void> gate = Completer<void>();
      await openSheet(tester, gate: gate.future, stacked: true);
      await tester.enterText(find.byType(TextField).first, 'magnet:?xt=urn:btih:abc');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pump();
      // The user swipes the sheet away before rTorrent answers.
      Navigator.of(tester.element(find.text('Add torrent'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Add torrent'), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The screen under the sheet is still there.
      expect(find.text('open'), findsOneWidget);
      // rTorrent took the torrent; saying it failed would be wrong.
      expect(find.textContaining('Add failed'), findsNothing);
      expect(find.text('Sent to rTorrent'), findsOneWidget);
    });

    testWidgets('the New label field keeps its name once typed in',
        (WidgetTester tester) async {
      await openSheet(tester);
      final TextField field = tester.widget<TextField>(
        find.byWidgetPredicate(
          (Widget w) => w is TextField && w.decoration?.hintText == 'New label' ||
              w is TextField && w.decoration?.labelText == 'New label',
        ),
      );
      expect(field.decoration?.labelText, 'New label');
    });

    testWidgets('the sheet fits a small phone at large text', (WidgetTester tester) async {
      await openSheet(tester, size: const Size(360, 780), textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });
}

