import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

class _Queue implements HttpClientAdapter {
  _Queue(this.bodies);

  final List<String> bodies;
  final List<String> sent = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options.data as String);
    final String body = bodies[sent.length - 1 < bodies.length ? sent.length - 1 : bodies.length - 1];
    return ResponseBody.fromBytes(utf8.encode(body), 200);
  }

  @override
  void close({bool force = false}) {}
}

String _value(String inner) => '<?xml version="1.0"?><methodResponse><params>'
    '<param><value>$inner</value></param></params></methodResponse>';
String _v(String inner) => '<value>$inner</value>';
String _strings(List<String> v) =>
    _value('<array><data>${v.map((String s) => _v('<string>$s</string>')).join()}</data></array>');
String _rows(List<List<String>> rows) => _value(
      '<array><data>${rows.map((List<String> r) => _v('<array><data>${r.map(_v).join()}</data></array>')).join()}</data></array>',
    );

({RtorrentApi api, _Queue rpc}) _build(List<String> bodies) {
  final _Queue rpc = _Queue(bodies);
  final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = rpc;
  return (api: RtorrentApi(dio), rpc: rpc);
}

RtorrentTorrent _t(String hash, {String message = ''}) =>
    rtSeeding(name: 'n$hash').copyWith(hash: hash, message: message);

void main() {
  group('buildRtorrentActivity', () {
    test('errors list torrents with a message', () {
      final RtorrentActivity a = buildRtorrentActivity(
        <RtorrentTorrent>[_t('b', message: 'Tracker: timed out'), _t('a'), _t('c', message: 'disk full')],
        const <String, ({int finished, int added})>{},
        hasTimes: false,
      );
      expect(a.errors.map((RtorrentTorrent t) => t.hash), <String>['b', 'c']);
    });

    test('a torrent that never finished has no Finished event', () {
      final RtorrentActivity a = buildRtorrentActivity(
        <RtorrentTorrent>[_t('a')],
        const <String, ({int finished, int added})>{'a': (finished: 0, added: 100)},
        hasTimes: true,
      );
      expect(a.events.map((RtorrentActivityEvent e) => e.kind), <RtorrentActivityKind>[RtorrentActivityKind.added]);
    });

    test('events are newest first and capped', () {
      final RtorrentActivity a = buildRtorrentActivity(
        <RtorrentTorrent>[_t('a'), _t('b')],
        const <String, ({int finished, int added})>{
          'a': (finished: 300, added: 100),
          'b': (finished: 0, added: 200),
        },
        hasTimes: true,
        max: 2,
      );
      expect(a.events.map((RtorrentActivityEvent e) => (e.hash, e.kind, e.at)), <(String, RtorrentActivityKind, int)>[
        ('a', RtorrentActivityKind.finished, 300),
        ('b', RtorrentActivityKind.added, 200),
      ]);
      expect(a.events.first.name, 'na');
    });
  });

  group('getActivityTimes', () {
    test('no timestamp commands means no call and hasTimes false', () async {
      final r = _build(<String>[_strings(<String>['d.hash', 'd.name'])]);
      final times = await r.api.getActivityTimes();
      expect(times.hasTimes, isFalse);
      expect(times.times, isEmpty);
      // Only the method list and a reachability check; no list call.
      expect(r.rpc.sent.any((String b) => b.contains('d.multicall2')), isFalse);
      expect(r.rpc.sent.last, contains('system.client_version'));
    });

    test('asks only the listed columns', () async {
      final r = _build(<String>[
        _strings(<String>['d.hash', 'd.load_date']),
        _rows(<List<String>>[
          <String>['<string>A</string>', '<i8>100</i8>'],
        ]),
      ]);
      final times = await r.api.getActivityTimes();
      expect(r.rpc.sent[1], contains('d.multicall2'));
      expect(r.rpc.sent[1], contains('d.load_date='));
      expect(r.rpc.sent[1], isNot(contains('d.timestamp.finished')));
      expect(times.hasTimes, isTrue);
      expect(times.times['A'], (finished: 0, added: 100));
    });
  });

  test('a list refresh does not ask rTorrent for the times again', () async {
    final _Queue rpc = _Queue(<String>[
      _strings(<String>['d.hash', 'd.load_date']),
      _rows(<List<String>>[
        <String>['<string>A</string>', '<i8>100</i8>'],
      ]),
    ]);
    final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = rpc;
    final ProviderContainer c = ProviderContainer(
      overrides: <Override>[
        rtorrentApiProvider(rtInstance).overrideWith((Ref ref) async => RtorrentApi(dio)),
        rtorrentRawTorrentsProvider(rtInstance)
            .overrideWith((Ref ref) async => <RtorrentTorrent>[_t('A')]),
      ],
    );
    addTearDown(c.dispose);
    final ProviderSubscription<AsyncValue<RtorrentActivity>> sub =
        c.listen(rtorrentActivityProvider(rtInstance), (_, __) {});
    addTearDown(sub.close);
    await c.read(rtorrentActivityProvider(rtInstance).future);
    final int before = rpc.sent.where((String b) => b.contains('d.multicall2')).length;
    for (int i = 0; i < 3; i++) {
      c.invalidate(rtorrentRawTorrentsProvider(rtInstance));
      await c.read(rtorrentActivityProvider(rtInstance).future);
    }
    expect(rpc.sent.where((String b) => b.contains('d.multicall2')).length, before);
  });

  test('a server that cannot be reached is an error, not empty times', () async {
    final RtorrentApi api = RtorrentApi(
      Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = _Down(),
    );
    await expectLater(api.getActivityTimes(), throwsA(anything));
  });
}

/// A proxy in front of rTorrent answering 502 to everything.
class _Down implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromBytes(utf8.encode('Bad Gateway'), 502);

  @override
  void close({bool force = false}) {}
}

