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


String _okItem() => '<value><array><data><value><i8>0</i8></value></data></array></value>';
const String _faultItem = '<value><struct>'
    '<member><name>faultCode</name><value><i4>-501</i4></value></member>'
    '<member><name>faultString</name><value><string>Could not find info-hash.</string></value></member>'
    '</struct></value>';
String _multicallWith(List<String> items) =>
    _value('<array><data>${items.join()}</data></array>');
String _multicallOk(int n) => _multicallWith(<String>[for (int i = 0; i < n; i++) _okItem()]);

void main() {
  group('setLabel', () {
    test('sends d.custom1.set with the trimmed label', () async {
      final r = _build(<String>[_ok]);
      await r.api.setLabel(_hash, '  Linux ISOs ');
      expect(r.rpc.methods, <String>['d.custom1.set']);
      expect(r.rpc.sent.single, contains(_hash));
      expect(r.rpc.sent.single, contains('<string>Linux%20ISOs</string>'));
    });

    test('with an empty label clears it', () async {
      final r = _build(<String>[_ok]);
      await r.api.setLabel(_hash, '');
      expect(
        r.rpc.sent.single,
        anyOf(contains('<string></string>'), contains('<string/>')),
      );
    });

    test('keeps non-ASCII text, encoded like ruTorrent', () async {
      final r = _build(<String>[_ok]);
      await r.api.setLabel(_hash, '映画');
      expect(r.rpc.sent.single, contains('<string>${Uri.encodeComponent('映画')}</string>'));
    });

    test('setLabel encodes like ruTorrent', () async {
      final r = _build(<String>[_ok]);
      await r.api.setLabel(_hash, ' Linux ISOs ');
      expect(r.rpc.sent.single, contains('<string>Linux%20ISOs</string>'));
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

    test('restarts a started torrent even when the folder cannot be set',
        () async {
      const String fault = '<?xml version="1.0"?><methodResponse><fault><value>'
          '<struct><member><name>faultCode</name><value><i4>-503</i4></value>'
          '</member><member><name>faultString</name><value><string>bad path'
          '</string></value></member></struct></value></fault></methodResponse>';
      final r = _build(<String>[_int(1), _ok, _ok, fault, _ok]);
      await expectLater(r.api.setLocation(_hash, '/nope'), throwsA(anything));
      expect(r.rpc.methods.last, 'd.start');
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

  group('methods and times', () {
    test('methods is fetched once and cached', () async {
      final r = _build(<String>[_strings(<String>['d.load_date'])]);
      expect(await r.api.methods(), contains('d.load_date'));
      await r.api.methods();
      expect(r.rpc.methods, <String>['system.listMethods']);
    });

    test('a server without listMethods counts as knowing nothing', () async {
      final r = _build(<String>[
        '<?xml version="1.0"?><methodResponse><fault><value><struct>'
            '<member><name>faultCode</name><value><i8>-506</i8></value></member>'
            '<member><name>faultString</name><value><string>nope</string></value></member>'
            '</struct></value></fault></methodResponse>',
      ]);
      expect(await r.api.methods(), isEmpty);
    });

    test('getTimes asks only for commands the server has', () async {
      final r = _build(<String>[
        _strings(<String>['d.timestamp.started']),
        _value('<array><data><value><array><data><value><i8>1700000000</i8></value>'
            '</data></array></value></data></array>'),
      ]);
      final RtorrentTimes t = await r.api.getTimes(_hash);
      expect(r.rpc.methods, <String>['system.listMethods', 'system.multicall']);
      expect(r.rpc.sent[1], contains('d.timestamp.started'));
      expect(r.rpc.sent[1], isNot(contains('d.load_date')));
      expect(t, const RtorrentTimes(startedAt: 1700000000));
    });

    test('getTimes makes no call when neither command exists', () async {
      final r = _build(<String>[_strings(<String>['d.name'])]);
      expect(await r.api.getTimes(_hash), const RtorrentTimes());
      expect(r.rpc.methods, <String>['system.listMethods']);
    });

    test('getDetail leaves tracker stats out on an older server', () async {
      final String empty = _value('<array><data></data></array>');
      final r = _build(<String>[_strings(<String>['t.url']), empty, empty, empty]);
      await r.api.getDetail(_hash);
      final String trackers =
          r.rpc.sent.firstWhere((String s) => s.contains('t.multicall'));
      expect(trackers, isNot(contains('t.scrape_complete')));
    });

    test('getDetail asks for tracker stats when the server has them', () async {
      final String empty = _value('<array><data></data></array>');
      final r = _build(<String>[
        _strings(RtorrentTracker.statFields.map((String f) => f.replaceAll('=', '')).toList()),
        empty,
        empty,
        empty,
      ]);
      await r.api.getDetail(_hash);
      final String trackers =
          r.rpc.sent.firstWhere((String s) => s.contains('t.multicall'));
      expect(trackers, contains('t.scrape_complete='));
    });
  });

  test('a transport failure is not remembered as an empty method list', () async {
    final _QueueAdapter rpc = _QueueAdapter(<String>[_strings(<String>['d.load_date'])]);
    int calls = 0;
    final Dio dio = Dio(BaseOptions(baseUrl: 'http://host:8000/'))
      ..httpClientAdapter = _FailFirst(rpc, () => calls++);
    final RtorrentApi api = RtorrentApi(dio);
    expect(await api.methods(), isEmpty);
    expect(await api.methods(), contains('d.load_date'));
  });

  group('add', () {
    test('a magnet with a label carries d.custom1.set', () async {
      final r = _build(<String>[_ok]);
      await r.api.addUrl('magnet:?xt=urn:btih:abc', label: 'Linux ISOs', directory: '/d');
      expect(r.rpc.methods, <String>['load.start_verbose']);
      expect(r.rpc.sent.single, contains('d.directory.set="/d"'));
      expect(r.rpc.sent.single, contains('d.custom1.set="Linux%20ISOs"'));
    });

    test('no label adds no command', () async {
      final r = _build(<String>[_ok]);
      await r.api.addUrl('magnet:?xt=urn:btih:abc', label: '  ');
      expect(r.rpc.sent.single, isNot(contains('d.custom1.set')));
    });

    test('addFile carries the label too', () async {
      final r = _build(<String>[_ok]);
      await r.api.addFile(Uint8List.fromList(<int>[1, 2, 3]), start: false, label: 'iso');
      expect(r.rpc.methods, <String>['load.raw_verbose']);
      expect(r.rpc.sent.single, contains('d.custom1.set="iso"'));
    });

    test('quotes and backslashes in the folder are escaped for rTorrent', () async {
      final r = _build(<String>[_ok]);
      await r.api.addUrl('magnet:?xt=urn:btih:abc', directory: r'/data/a "b"\c');
      expect(r.rpc.sent.single, contains(r'd.directory.set="/data/a \"b\"\\c"'));
    });

    test('defaultDirectory reads directory.default', () async {
      final r = _build(<String>[_str('/downloads/temp/')]);
      expect(await r.api.defaultDirectory(), '/downloads/temp/');
      expect(r.rpc.methods, <String>['directory.default']);
    });
  });

  group('trackers', () {
    test('addTracker inserts in the given tier', () async {
      final r = _build(<String>[_ok]);
      await r.api.addTracker(_hash, ' udp://t.example:6969 ', 3);
      expect(r.rpc.methods, <String>['d.tracker.insert']);
      expect(r.rpc.sent.single, contains('<string>3</string>'));
      expect(r.rpc.sent.single, contains('<string>udp://t.example:6969</string>'));
    });

    test('setTrackerEnabled targets HASH:tN', () async {
      final r = _build(<String>[_ok, _ok]);
      await r.api.setTrackerEnabled(_hash, 2, enabled: false);
      await r.api.setTrackerEnabled(_hash, 2, enabled: true);
      expect(r.rpc.methods, <String>['t.is_enabled.set', 't.is_enabled.set']);
      expect(r.rpc.sent[0], contains('<string>$_hash:t2</string>'));
      expect(r.rpc.sent[0], matches(RegExp(r'<(i4|i8|int)>0</(i4|i8|int)>')));
      expect(r.rpc.sent[1], matches(RegExp(r'<(i4|i8|int)>1</(i4|i8|int)>')));
    });
  });

  group('batch', () {
    test('startAll sends one system.multicall with d.start per hash', () async {
      final r = _build(<String>[_multicallOk(2)]);
      await r.api.startAll(<String>['A', 'B']);
      expect(r.rpc.methods, <String>['system.multicall']);
      final String body = r.rpc.sent.single;
      expect(
        '<string>d.start</string>'.allMatches(body).length,
        2,
      );
      expect(body, contains('<string>A</string>'));
      expect(body, contains('<string>B</string>'));
    });

    test('stopAll, recheckAll and eraseAll use their commands', () async {
      for (final (String method, Future<void> Function(RtorrentApi, List<String>) call)
          in <(String, Future<void> Function(RtorrentApi, List<String>))>[
        ('d.stop', (RtorrentApi a, List<String> h) => a.stopAll(h)),
        ('d.check_hash', (RtorrentApi a, List<String> h) => a.recheckAll(h)),
        ('d.erase', (RtorrentApi a, List<String> h) => a.eraseAll(h)),
      ]) {
        final r = _build(<String>[_multicallOk(1)]);
        await call(r.api, <String>['A']);
        expect(r.rpc.sent.single, contains('<string>$method</string>'), reason: method);
      }
    });

    test('setLabelAll encodes like ruTorrent', () async {
      final r = _build(<String>[_multicallOk(2)]);
      await r.api.setLabelAll(<String>['A', 'B'], 'Linux ISOs');
      expect('<string>Linux%20ISOs</string>'.allMatches(r.rpc.sent.single).length, 2);
    });

    test('setLabelAll sends the trimmed label for every hash', () async {
      final r = _build(<String>[_multicallOk(2)]);
      await r.api.setLabelAll(<String>['A', 'B'], ' Linux ');
      final String body = r.rpc.sent.single;
      expect('<string>d.custom1.set</string>'.allMatches(body).length, 2);
      expect('<string>Linux</string>'.allMatches(body).length, 2);
    });

    test('an empty list sends nothing', () async {
      final r = _build(<String>[_multicallOk(0)]);
      await r.api.eraseAll(<String>[]);
      expect(r.rpc.sent, isEmpty);
    });

    test('a fault on one call throws RtorrentBatchException with the counts', () async {
      final r = _build(<String>[
        _multicallWith(<String>[_okItem(), _faultItem, _okItem()]),
      ]);
      await expectLater(
        r.api.stopAll(<String>['A', 'B', 'C']),
        throwsA(
          isA<RtorrentBatchException>()
              .having((RtorrentBatchException e) => e.failed, 'failed', 1)
              .having((RtorrentBatchException e) => e.total, 'total', 3)
              .having(
                (RtorrentBatchException e) => e.firstMessage,
                'firstMessage',
                'Could not find info-hash.',
              )
              .having(
                (RtorrentBatchException e) => e.toString(),
                'toString',
                '1 of 3 failed: Could not find info-hash.',
              ),
        ),
      );
    });
  });
}

/// Fails the first request at the transport level, then hands over to [inner].
class _FailFirst implements HttpClientAdapter {
  _FailFirst(this.inner, this.onCall);

  final HttpClientAdapter inner;
  final void Function() onCall;
  bool _failed = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    onCall();
    if (!_failed) {
      _failed = true;
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'down',
      );
    }
    return inner.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}

}

