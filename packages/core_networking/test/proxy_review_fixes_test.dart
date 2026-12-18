import 'dart:async';
import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_storage/core_storage.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_proxies.dart';

Instance _instance(String externalUrl, {String id = 'sonarr', bool on = true}) =>
    Instance(
      id: id,
      name: 'Sonarr',
      kind: ServiceKind.sonarr,
      localUrl: '',
      externalUrl: externalUrl,
      urlMode: UrlMode.auto,
      auth: const InstanceAuth.apiKey(apiKey: 'k'),
      useProxy: on,
    );

Future<int> _status(String url) async {
  final HttpClient client = AtriumHttpOverrides().createHttpClient(null);
  try {
    final HttpClientRequest req = await client.getUrl(Uri.parse(url));
    final HttpClientResponse res = await req.close();
    await res.drain<void>();
    return res.statusCode;
  } finally {
    client.close(force: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(ProxyRouting.reset);

  group('host validation', () {
    ProxySettings at(String host) =>
        ProxySettings(type: ProxyType.http, host: host, port: 3128);

    test('plain hosts and IP literals are fine', () {
      expect(at('127.0.0.1').hostProblem, isNull);
      expect(at('proxy.lan').hostProblem, isNull);
      expect(at('::1').hostProblem, isNull);
    });

    test('rejects what is not a bare host', () {
      for (final String bad in <String>[
        '',
        'proxy.lan;x',
        'me@proxy.lan',
        'http://proxy.lan',
        'proxy lan',
        'proxy.lan:3128',
        '[::1]',
      ]) {
        expect(at(bad).hostProblem, isNotNull, reason: bad);
      }
    });

    test('problem covers the host and the credentials', () {
      expect(at('a;b').problem, at('a;b').hostProblem);
      const ProxySettings badCreds = ProxySettings(
        type: ProxyType.http,
        host: 'proxy.lan',
        port: 3128,
        username: 'm:e',
        password: 'x',
      );
      expect(badCreds.problem, badCreds.credentialsProblem);
    });

    test('invalid settings fail routed requests without the password',
        () async {
      final HttpServer server =
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      int hits = 0;
      server.listen((HttpRequest r) {
        hits++;
        r.response.close();
      });
      ProxyRouting.set(
        const ProxySettings(
          type: ProxyType.http,
          host: 'proxy.lan;x',
          port: 3128,
          username: 'me',
          password: 's3cret',
        ),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance('http://127.0.0.1:${server.port}'),
      ]);
      Object? error;
      try {
        await _status('http://127.0.0.1:${server.port}/x');
      } on Object catch (e) {
        error = e;
      }
      expect(error, isNotNull);
      expect('$error', isNot(contains('s3cret')));
      expect(hits, 0, reason: 'never falls back to a direct connection');
    });
  });

  group('unreadable saved proxy', () {
    test('a corrupt entry throws rather than reading as no proxy', () {
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'proxy': 'not json',
      });
      expect(
        ProxyStore(AtriumSecureStorage()).load(),
        throwsA(isA<FormatException>()),
      );
    });

    test('marking it unavailable fails routed requests closed', () async {
      final HttpServer server =
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      int hits = 0;
      server.listen((HttpRequest r) {
        hits++;
        r.response.close();
      });
      ProxyRouting.markUnavailable();
      ProxyRouting.updateRoutes(<Instance>[
        _instance('http://127.0.0.1:${server.port}'),
      ]);
      expect(ProxyRouting.current, isNull);
      expect(ProxyRouting.unavailable, isTrue);

      await expectLater(
        _status('http://127.0.0.1:${server.port}/x'),
        throwsA(isA<SocketException>()),
      );
      expect(hits, 0);
      // Other hosts still connect directly.
      final HttpServer other =
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => other.close(force: true));
      other.listen((HttpRequest r) => r.response.close());
      expect(await _status('http://localhost:${other.port}/'), 200);
    });

    test('saving a proxy clears the unavailable state', () {
      ProxyRouting.markUnavailable();
      ProxyRouting.set(null);
      expect(ProxyRouting.unavailable, isFalse);
    });
  });

  group('SOCKS5 tunnel cleanup', () {
    test('a TLS handshake that never finishes times out', () async {
      // Accepts TCP and then says nothing, so TLS stalls.
      final ServerSocket mute =
          await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final List<Socket> held = <Socket>[];
      mute.listen(held.add);
      addTearDown(() async {
        for (final Socket s in held) {
          s.destroy();
        }
        await mute.close();
      });
      final FakeSocks5Proxy proxy =
          await FakeSocks5Proxy.start(targetPort: mute.port);
      addTearDown(proxy.close);

      await expectLater(
        socks5Connect(
          proxyHost: '127.0.0.1',
          proxyPort: proxy.port,
          host: 'nas.tailnet.ts.net',
          port: 443,
          secure: true,
          timeout: const Duration(milliseconds: 400),
        ),
        throwsA(isA<Socks5Exception>().having(
          (Socks5Exception e) => e.message,
          'message',
          'TLS did not finish in time',
        ),),
      );
    });
  });

  group('errors reach the user', () {
    test('a SOCKS5 refusal keeps its message through Dio', () {
      final NetworkException e = NetworkException.fromDio(
        DioException(
          requestOptions: RequestOptions(),
          error: const Socks5Exception('Proxy refused the username or password'),
        ),
      );
      expect(e, isA<NetworkUnreachableException>());
      expect(e.message, 'Proxy refused the username or password');
    });
  });

  group('overlapping connection tests', () {
    test('each test restores only its own entry', () async {
      ProxyRouting.set(
        const ProxySettings(
          type: ProxyType.socks5,
          host: '127.0.0.1',
          port: 48115,
        ),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance('https://a.ts.net', id: 'a', on: false),
        _instance('https://b.ts.net', id: 'b', on: false),
      ]);
      final Uri a = Uri.parse('https://a.ts.net/');
      final Uri b = Uri.parse('https://b.ts.net/');
      final Completer<void> releaseA = Completer<void>();
      final Completer<void> releaseB = Completer<void>();

      final Future<void> testA = ProxyRouting.whileTesting(
        _instance('https://a.ts.net', id: 'a'),
        () => releaseA.future,
      );
      final Future<bool> testB = ProxyRouting.whileTesting(
        _instance('https://b.ts.net', id: 'b'),
        () async {
          await releaseB.future;
          return ProxyRouting.routes(b);
        },
      );
      // A finishes first; B's unsaved opt-in must survive it.
      releaseA.complete();
      await testA;
      releaseB.complete();
      expect(await testB, isTrue);

      expect(ProxyRouting.routes(a), isFalse);
      expect(ProxyRouting.routes(b), isFalse);
    });
  });
}
