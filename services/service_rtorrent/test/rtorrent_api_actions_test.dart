import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

/// Answers each request with the next queued body (the last one repeats) and
/// records what was sent.
class _QueueAdapter implements HttpClientAdapter {
  _QueueAdapter(this.bodies);

  final List<String> bodies;
  final List<String> sent = <String>[];

  /// The method name of each request, in order.
  List<String> get methods => <String>[
        for (final String s in sent)
          RegExp('<methodName>([^<]*)</methodName>').firstMatch(s)!.group(1)!,
      ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options.data as String);
    final String body =
        bodies[sent.length - 1 < bodies.length ? sent.length - 1 : bodies.length - 1];
    return ResponseBody.fromBytes(utf8.encode(body), 200);
  }

  @override
  void close({bool force = false}) {}
}

String _value(String inner) => '<?xml version="1.0"?><methodResponse><params>'
    '<param><value>$inner</value></param></params></methodResponse>';

String _int(int v) => _value('<i8>$v</i8>');
String _str(String v) => _value('<string>$v</string>');
String _strings(List<String> v) => _value(
      '<array><data>${v.map((String s) => '<value><string>$s</string></value>').join()}'
      '</data></array>',
    );

final String _ok = _int(0);
const String _hash = 'ABCDEF0123456789ABCDEF0123456789ABCDEF01';

({RtorrentApi api, _QueueAdapter rpc}) _build(List<String> bodies) {
  final _QueueAdapter rpc = _QueueAdapter(bodies);
  final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))
    ..httpClientAdapter = rpc;
  return (api: RtorrentApi(dio), rpc: rpc);
}

void main() {
  group('setLabel', () {
    test('sends d.custom1.set with the trimmed label', () async {
      final r = _build(<String>[_ok]);
      await r.api.setLabel(_hash, '  Linux ISOs ');
      expect(r.rpc.methods, <String>['d.custom1.set']);
      expect(r.rpc.sent.single, contains(_hash));
      expect(r.rpc.sent.single, contains('<string>Linux ISOs</string>'));
    });

    test('with an empty label clears it', () async {
      final r = _build(<String>[_ok]);
      await r.api.setLabel(_hash, '');
      expect(
        r.rpc.sent.single,
        anyOf(contains('<string></string>'), contains('<string/>')),
      );
    });

    test('keeps non-ASCII text', () async {
      final r = _build(<String>[_ok]);
      await r.api.setLabel(_hash, '映画');
      expect(r.rpc.sent.single, contains('映画'));
    });
  });

  group('location', () {
    test('of a multi-file torrent is the parent folder', () async {
      final r = _build(<String>[_int(1), _str('/downloads/complete/Show')]);
      expect(await r.api.location(_hash), '/downloads/complete');
    });

    test('of a single-file torrent is its directory', () async {
      final r = _build(<String>[_int(0), _str('/downloads/complete')]);
      expect(await r.api.location(_hash), '/downloads/complete');
    });
  });

  group('setLocation', () {
    test('restarts a started torrent', () async {
      final r = _build(<String>[_int(1), _ok]);
      await r.api.setLocation(_hash, '/data/new');
      expect(r.rpc.methods, <String>[
        'd.state',
        'd.stop',
        'd.close',
        'd.directory.set',
        'd.start',
      ]);
      expect(r.rpc.sent[3], contains('<string>/data/new</string>'));
    });

    test('leaves a stopped torrent stopped', () async {
      final r = _build(<String>[_int(0), _ok]);
      await r.api.setLocation(_hash, '/data/new');
      expect(r.rpc.methods, <String>[
        'd.state',
        'd.stop',
        'd.close',
        'd.directory.set',
      ]);
    });
  });

  test('setFilePriorities sends one multicall then update_priorities', () async {
    final r = _build(<String>[_strings(<String>[]), _ok]);
    await r.api.setFilePriorities(_hash, <int>[0, 3], 2);
    expect(r.rpc.methods, <String>['system.multicall', 'd.update_priorities']);
    expect(r.rpc.sent.first, contains('$_hash:f0'));
    expect(r.rpc.sent.first, contains('$_hash:f3'));
    expect(r.rpc.sent.first, contains('f.priority.set'));
  });
}
