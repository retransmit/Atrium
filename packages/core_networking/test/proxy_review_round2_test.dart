import 'dart:async';
import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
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

const ProxySettings _socks = ProxySettings(
  type: ProxyType.socks5,
  host: '127.0.0.1',
  port: 48115,
);

void main() {
  tearDown(ProxyRouting.reset);

  group('connection test routing stays inside the test', () {
    test('other requests keep the saved routing while a test runs', () async {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[_instance('https://a.ts.net')]);
      final Uri api = Uri.parse('https://a.ts.net/api');
      final Completer<void> release = Completer<void>();

      bool? inside;
      final Future<void> running = ProxyRouting.whileTesting(
        _instance('https://a.ts.net', on: false),
        () async {
          inside = ProxyRouting.routes(api);
          await release.future;
        },
      );
      // Live traffic, outside the test, still follows the saved switch.
      expect(ProxyRouting.routes(api), isTrue);
      release.complete();
      await running;
      expect(inside, isFalse);
    });

    test('overlapping tests of one service leave the saved route intact',
        () async {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[_instance('https://a.ts.net')]);
      final Uri api = Uri.parse('https://a.ts.net/api');
      final Completer<void> releaseA = Completer<void>();
      final Completer<void> releaseB = Completer<void>();
      final Future<void> a = ProxyRouting.whileTesting(
        _instance('https://a.ts.net', on: false),
        () => releaseA.future,
      );
      final Future<void> b = ProxyRouting.whileTesting(
        _instance('https://a.ts.net', on: false),
        () => releaseB.future,
      );
      releaseA.complete();
      await a;
      releaseB.complete();
      await b;
      expect(ProxyRouting.routes(api), isTrue);
    });
  });

  group('routing changes refresh clients', () {
    test('a change in routed addresses bumps the revision', () {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[_instance('https://a.ts.net')]);
      final int before = ProxyRouting.revision;
      ProxyRouting.updateRoutes(<Instance>[_instance('https://a.ts.net')]);
      expect(ProxyRouting.revision, before, reason: 'nothing changed');
      ProxyRouting.updateRoutes(<Instance>[_instance('https://b.ts.net')]);
      expect(ProxyRouting.revision, before + 1);
      ProxyRouting.updateRoutes(const <Instance>[]);
      expect(ProxyRouting.revision, before + 2);
    });
  });

  group('SOCKS5 TLS cleanup', () {
    test('a TLS connection that finishes after the timeout is closed',
        () async {
      const String dir = 'test/fixtures/mtls';
      final HttpServer tls = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        SecurityContext()
          ..useCertificateChain('$dir/server.pem')
          ..usePrivateKey('$dir/server.key'),
      );
      tls.listen((HttpRequest r) => r.response.close());
      addTearDown(() => tls.close(force: true));
      final FakeSocks5Proxy proxy =
          await FakeSocks5Proxy.start(targetPort: tls.port)
            ..upstreamDelay = const Duration(milliseconds: 700);
      addTearDown(proxy.close);

      await expectLater(
        socks5Connect(
          proxyHost: '127.0.0.1',
          proxyPort: proxy.port,
          host: 'nas.tailnet.ts.net',
          port: 443,
          secure: true,
          onBadCertificate: (_) => true,
          timeout: const Duration(milliseconds: 300),
        ),
        throwsA(isA<Socks5Exception>()),
      );
      await proxy.tunnelClosed.future.timeout(const Duration(seconds: 5));
    });
  });
}
