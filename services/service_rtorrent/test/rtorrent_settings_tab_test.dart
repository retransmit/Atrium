import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_harness.dart';

/// Records every call and answers with [body] (an ok by default).
class _Rec implements HttpClientAdapter {
  _Rec({this.fault = false});

  final bool fault;
  final List<String> sent = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options.data as String);
    return ResponseBody.fromBytes(
      utf8.encode(
        fault
            ? '<?xml version="1.0"?><methodResponse><fault><value><struct>'
                '<member><name>faultCode</name><value><i4>-500</i4></value></member>'
                '<member><name>faultString</name><value><string>nope</string></value></member>'
                '</struct></value></fault></methodResponse>'
            : '<?xml version="1.0"?><methodResponse><params><param><value><i8>0</i8>'
                '</value></param></params></methodResponse>',
      ),
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}

const RtorrentSettings _all = RtorrentSettings(
  downLimit: 0,
  upLimit: 1048576,
  minPeers: 1,
  maxPeers: 100,
  minPeersSeed: 1,
  maxPeersSeed: 50,
  maxUploads: 15,
  maxUploadsGlobal: 0,
  maxDownloadsGlobal: 0,
  udpTrackers: true,
  pex: true,
  defaultDirectory: '/downloads/temp/',
  hashOnCompletion: true,
  maxOpenFiles: 128,
  listenPorts: '50000-50000',
  dhtMode: 'auto',
);

Future<_Rec> _pump(
  WidgetTester tester, {
  RtorrentSettings settings = _all,
  bool fault = false,
  Size size = const Size(412, 915),
  double textScale = 1,
}) async {
  final _Rec rec = _Rec(fault: fault);
  final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = rec;
  await pumpRt(
    tester,
    const Scaffold(body: RtorrentSettingsTab(instance: rtInstance)),
    overrides: <Override>[
      rtorrentSettingsProvider(rtInstance).overrideWith((Ref ref) async => settings),
      rtorrentApiProvider(rtInstance).overrideWith((Ref ref) async => RtorrentApi(dio)),
    ],
    size: size,
    textScale: textScale,
  );
  await tester.pump();
  return rec;
}

Future<void> _scrollTo(WidgetTester tester, String text) async {
  await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the note and the four sections', (WidgetTester tester) async {
    await _pump(tester);
    expect(
      find.text(
        'Changes apply right away and last until rTorrent restarts. To keep them, '
        'set them in rtorrent.rc too.',
      ),
      findsOneWidget,
    );
    for (final String s in <String>['Speed', 'Peers', 'Network', 'Disk']) {
      await _scrollTo(tester, s);
      expect(find.text(s), findsOneWidget, reason: s);
    }
  });

  testWidgets('a value the server did not report has no row', (WidgetTester tester) async {
    await _pump(tester, settings: const RtorrentSettings(maxPeers: 100));
    expect(find.text('Max peers'), findsOneWidget);
    expect(find.text('Peer exchange (PEX)'), findsNothing);
    expect(find.text('Upload limit'), findsNothing);
  });

  testWidgets('toggling PEX writes protocol.pex.set 0', (WidgetTester tester) async {
    final _Rec rec = await _pump(tester);
    await _scrollTo(tester, 'Peer exchange (PEX)');
    await tester.tap(find.text('Peer exchange (PEX)'));
    await tester.pumpAndSettle();
    expect(rec.sent.single, contains('<methodName>protocol.pex.set</methodName>'));
    expect(rec.sent.single, matches(RegExp(r'<(i4|i8|int)>0</(i4|i8|int)>')));
  });

  testWidgets('editing Max peers writes the number', (WidgetTester tester) async {
    final _Rec rec = await _pump(tester);
    await _scrollTo(tester, 'Max peers');
    await tester.tap(find.text('Max peers'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '120');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(rec.sent.single, contains('<methodName>throttle.max_peers.normal.set</methodName>'));
    expect(rec.sent.single, matches(RegExp(r'<(i4|i8|int)>120</(i4|i8|int)>')));
  });

  testWidgets('a refused change shows the error', (WidgetTester tester) async {
    await _pump(tester, fault: true);
    await _scrollTo(tester, 'UDP trackers');
    await tester.tap(find.text('UDP trackers'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not update:'), findsOneWidget);
  });

  testWidgets('slot totals of 0 read Unlimited', (WidgetTester tester) async {
    await _pump(tester);
    await _scrollTo(tester, 'Download slots in total');
    expect(find.text('Unlimited'), findsNWidgets(2));
  });

  testWidgets('the listen port cannot be edited', (WidgetTester tester) async {
    final _Rec rec = await _pump(tester);
    await _scrollTo(tester, 'Listen port');
    expect(find.text('Set in rtorrent.rc; rTorrent opens it when it starts.'), findsOneWidget);
    await tester.tap(find.text('Listen port'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(rec.sent, isEmpty);
  });

  testWidgets('DHT offers Auto, On and Off', (WidgetTester tester) async {
    final _Rec rec = await _pump(tester);
    await _scrollTo(tester, 'DHT');
    await tester.tap(find.text('DHT'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Off').last);
    await tester.pumpAndSettle();
    expect(rec.sent.single, contains('<methodName>dht.mode.set</methodName>'));
    expect(rec.sent.single, contains('<string>off</string>'));
  });

  testWidgets('fits a small phone at large text', (WidgetTester tester) async {
    await _pump(tester, size: const Size(360, 780), textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
