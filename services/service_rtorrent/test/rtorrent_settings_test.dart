import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

/// Answers calls in order with canned bodies, recording what was sent.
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
String _one(String inner) => _v('<array><data>${_v(inner)}</data></array>');
String _i(int n) => '<i8>$n</i8>';
String _s(String s) => '<string>$s</string>';
String _strings(List<String> v) =>
    _value('<array><data>${v.map((String s) => _v(_s(s))).join()}</data></array>');
String _multicall(List<String> items) => _value('<array><data>${items.join()}</data></array>');
final String _ok = _value(_i(0));

({RtorrentApi api, _Queue rpc}) _build(List<String> bodies) {
  final _Queue rpc = _Queue(bodies);
  final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = rpc;
  return (api: RtorrentApi(dio), rpc: rpc);
}

/// Every getter the screen reads, as `system.listMethods` would list them.
final List<String> _all = <String>[...RtorrentSettings.getters.values, 'dht.statistics'];

void main() {
  test('reads every reported setting', () async {
    final List<String> order = RtorrentSettings.getters.values.toList();
    final Map<String, String> answer = <String, String>{
      'throttle.global_down.max_rate': _i(1024),
      'throttle.global_up.max_rate': _i(2048),
      'throttle.min_peers.normal': _i(1),
      'throttle.max_peers.normal': _i(100),
      'throttle.min_peers.seed': _i(2),
      'throttle.max_peers.seed': _i(50),
      'throttle.max_uploads': _i(15),
      'throttle.max_uploads.global': _i(0),
      'throttle.max_downloads.global': _i(3),
      'trackers.use_udp': _i(1),
      'protocol.pex': _i(0),
      'directory.default': _s('/downloads/temp/'),
      'pieces.hash.on_completion': _i(1),
      'network.max_open_files': _i(128),
      'network.listen.port.range': _s('50000-50000'),
    };
    final String stats = _v('<struct><member><name>dht</name><value>${_s('auto')}</value></member>'
        '<member><name>nodes</name><value>${_i(153)}</value></member></struct>');
    final r = _build(<String>[
      _strings(_all),
      _multicall(<String>[for (final String c in order) _one(answer[c]!), _one(stats.substring(7, stats.length - 8))]),
    ]);
    final RtorrentSettings s = await r.api.getSettings();
    expect(s.downLimit, 1024);
    expect(s.upLimit, 2048);
    expect(s.minPeers, 1);
    expect(s.maxPeers, 100);
    expect(s.minPeersSeed, 2);
    expect(s.maxPeersSeed, 50);
    expect(s.maxUploads, 15);
    expect(s.maxUploadsGlobal, 0);
    expect(s.maxDownloadsGlobal, 3);
    expect(s.udpTrackers, isTrue);
    expect(s.pex, isFalse);
    expect(s.defaultDirectory, '/downloads/temp/');
    expect(s.hashOnCompletion, isTrue);
    expect(s.maxOpenFiles, 128);
    expect(s.listenPorts, '50000-50000');
    expect(s.dhtMode, 'auto');
  });

  test('only listed getters are asked for', () async {
    final List<String> listed = <String>[
      for (final String c in _all)
        if (c != 'protocol.pex' && c != 'dht.statistics') c,
    ];
    final r = _build(<String>[
      _strings(listed),
      _multicall(<String>[for (int i = 0; i < listed.length; i++) _one(_i(0))]),
    ]);
    final RtorrentSettings s = await r.api.getSettings();
    expect(r.rpc.sent[1], isNot(contains('protocol.pex')));
    expect(r.rpc.sent[1], isNot(contains('dht.statistics')));
    expect(s.pex, isNull);
    expect(s.dhtMode, isNull);
  });

  test('setSetting sends the command with an empty target', () async {
    final r = _build(<String>[_ok]);
    await r.api.setSetting('throttle.max_peers.normal', 120);
    expect(r.rpc.sent.single, contains('<methodName>throttle.max_peers.normal.set</methodName>'));
    expect(r.rpc.sent.single, contains('<string></string>'));
    expect(r.rpc.sent.single, matches(RegExp(r'<(i4|i8|int)>120</(i4|i8|int)>')));
  });

  test('setDhtMode sends dht.mode.set', () async {
    final r = _build(<String>[_ok]);
    await r.api.setDhtMode('off');
    expect(r.rpc.sent.single, contains('<methodName>dht.mode.set</methodName>'));
    expect(r.rpc.sent.single, contains('<string>off</string>'));
  });

  test('a server that cannot be reached is an error, not empty settings', () async {
    final _Queue rpc = _Queue(<String>['Bad Gateway']);
    final RtorrentApi api = RtorrentApi(
      Dio(BaseOptions(baseUrl: 'http://host:8000/'))..httpClientAdapter = _Status(rpc, 502),
    );
    await expectLater(api.getSettings(), throwsA(anything));
  });
}

/// Wraps [_Queue] and answers with [status].
class _Status implements HttpClientAdapter {
  _Status(this.inner, this.status);

  final _Queue inner;
  final int status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    inner.sent.add(options.data as String);
    return ResponseBody.fromBytes(utf8.encode('Bad Gateway'), status);
  }

  @override
  void close({bool force = false}) {}
}

