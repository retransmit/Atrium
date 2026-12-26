import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_proxies.dart';

const String _fixtures = 'test/fixtures/mtls';

Future<HttpServer> _tlsServer() async {
  final SecurityContext ctx = SecurityContext()
    ..useCertificateChain('$_fixtures/server.pem')
    ..usePrivateKey('$_fixtures/server.key')
    ..setTrustedCertificates('$_fixtures/ca.pem');
  final HttpServer server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    ctx,
    requestClientCertificate: true,
  );
  server.listen((HttpRequest r) {
    r.response
      ..write('tls ${r.certificate?.subject ?? 'none'}')
      ..close();
  });
  return server;
}

ClientCertificate _cert() => ClientCertificate.validate(
      bytes: Uint8List.fromList(
        File('$_fixtures/client.p12').readAsBytesSync(),
      ),
      password: 'atrium-test',
      fileName: 'client.p12',
    );

Instance _instance(String externalUrl, {String localUrl = ''}) => Instance(
      id: 'sonarr',
      name: 'Sonarr',
      kind: ServiceKind.sonarr,
      localUrl: localUrl,
      externalUrl: externalUrl,
      urlMode: UrlMode.auto,
      auth: const InstanceAuth.apiKey(apiKey: 'k'),
      useProxy: true,
    );

Future<(int, String)> _get(HttpClient client, String url) async {
  final HttpClientRequest req = await client.getUrl(Uri.parse(url));
  final HttpClientResponse res = await req.close();
  final String body = await res.transform(utf8.decoder).join();
  return (res.statusCode, body);
}

void main() {
  late HttpServer plain;
  late HttpServer tls;
  int plainHits = 0;

  setUp(() async {
    plainHits = 0;
    plain = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    plain.listen((HttpRequest r) {
      plainHits++;
      r.response
        ..write('plain ${r.uri.path}')
        ..close();
    });
    tls = await _tlsServer();
  });

  tearDown(() async {
    ProxyRouting.reset();
    ClientCertificateTrust.set(null);
    SelfSignedCertTrust.reset();
    await plain.close(force: true);
    await tls.close(force: true);
  });

  group('SOCKS5', () {
    late FakeSocks5Proxy proxy;

    tearDown(() => proxy.close());

    test('a routed http URL goes through the proxy by name', () async {
      proxy = await FakeSocks5Proxy.start(targetPort: plain.port);
      ProxyRouting.set(
        ProxySettings(type: ProxyType.socks5, host: '127.0.0.1', port: proxy.port),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance('http://nas.tailnet.ts.net:8989'),
      ]);
      final HttpClient client = AtriumHttpOverrides().createHttpClient(null);
      final (int status, String body) =
          await _get(client, 'http://nas.tailnet.ts.net:8989/api');
      client.close(force: true);
      expect(status, 200);
      expect(body, 'plain /api');
      expect(proxy.requests.single.host, 'nas.tailnet.ts.net');
      expect(proxy.requests.single.port, 8989);
    });

    test('https through the proxy honours the self-signed switch', () async {
      proxy = await FakeSocks5Proxy.start(targetPort: tls.port);
      ProxyRouting.set(
        ProxySettings(type: ProxyType.socks5, host: '127.0.0.1', port: proxy.port),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance('https://nas.tailnet.ts.net'),
      ]);
      final HttpClient client = buildTlsHttpClient(
        allowSelfSigned: true,
        presentClientCertificate: false,
      );
      final (int status, String body) =
          await _get(client, 'https://nas.tailnet.ts.net/');
      client.close(force: true);
      expect(status, 200);
      expect(body, 'tls none');
      expect(proxy.requests.single.port, 443);
    });

    test('the client certificate is presented through the proxy', () async {
      proxy = await FakeSocks5Proxy.start(targetPort: tls.port);
      ClientCertificateTrust.set(_cert());
      ProxyRouting.set(
        ProxySettings(type: ProxyType.socks5, host: '127.0.0.1', port: proxy.port),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance('https://nas.tailnet.ts.net'),
      ]);
      final HttpClient client = buildTlsHttpClient(
        allowSelfSigned: true,
        presentClientCertificate: true,
      );
      final (int _, String body) =
          await _get(client, 'https://nas.tailnet.ts.net/');
      client.close(force: true);
      expect(body, contains('Atrium Test Client'));
    });

    test('the local URL and other hosts connect directly', () async {
      proxy = await FakeSocks5Proxy.start(targetPort: plain.port);
      ProxyRouting.set(
        ProxySettings(type: ProxyType.socks5, host: '127.0.0.1', port: proxy.port),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance(
          'http://nas.tailnet.ts.net:8989',
          localUrl: 'http://127.0.0.1:${plain.port}',
        ),
      ]);
      final HttpClient client = AtriumHttpOverrides().createHttpClient(null);
      final (int status, String _) =
          await _get(client, 'http://127.0.0.1:${plain.port}/local');
      expect(status, 200);
      // An untrusted https host stays untrusted when not routed.
      await expectLater(
        _get(client, 'https://127.0.0.1:${tls.port}/'),
        throwsA(isA<HandshakeException>()),
      );
      client.close(force: true);
      expect(proxy.connections, 0);
    });

    test('a proxy that is down fails the request, never goes direct',
        () async {
      proxy = await FakeSocks5Proxy.start(targetPort: plain.port);
      final int deadPort = proxy.port;
      await proxy.close();
      ProxyRouting.set(
        ProxySettings(type: ProxyType.socks5, host: '127.0.0.1', port: deadPort),
      );
      // The external URL is the real server, so a direct fallback would
      // reach it.
      ProxyRouting.updateRoutes(<Instance>[
        _instance('http://127.0.0.1:${plain.port}'),
      ]);
      final HttpClient client = AtriumHttpOverrides().createHttpClient(null);
      await expectLater(
        _get(client, 'http://127.0.0.1:${plain.port}/x'),
        throwsA(isA<SocketException>()),
      );
      client.close(force: true);
      expect(plainHits, 0);
    });
  });

  group('HTTP proxy', () {
    late FakeHttpProxy proxy;

    tearDown(() => proxy.close());

    test('a routed http URL is sent to the proxy in absolute form', () async {
      proxy = await FakeHttpProxy.start(targetPort: plain.port);
      ProxyRouting.set(
        ProxySettings(type: ProxyType.http, host: '127.0.0.1', port: proxy.port),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance('http://nas.tailnet.ts.net:8989'),
      ]);
      final HttpClient client = AtriumHttpOverrides().createHttpClient(null);
      final (int status, String body) =
          await _get(client, 'http://nas.tailnet.ts.net:8989/api');
      client.close(force: true);
      expect(status, 200);
      expect(body, 'plain /api');
      expect(
        proxy.requests.single.line,
        startsWith('GET http://nas.tailnet.ts.net:8989/api'),
      );
    });

    test('a routed https URL is tunnelled with CONNECT', () async {
      proxy = await FakeHttpProxy.start(targetPort: tls.port);
      ProxyRouting.set(
        ProxySettings(type: ProxyType.http, host: '127.0.0.1', port: proxy.port),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance('https://nas.tailnet.ts.net'),
      ]);
      final HttpClient client = buildTlsHttpClient(
        allowSelfSigned: true,
        presentClientCertificate: false,
      );
      final (int status, String body) =
          await _get(client, 'https://nas.tailnet.ts.net/');
      client.close(force: true);
      expect(status, 200);
      expect(body, 'tls none');
      expect(
        proxy.requests.single.line,
        startsWith('CONNECT nas.tailnet.ts.net:443'),
      );
    });

    test('sends the proxy username and password', () async {
      proxy = await FakeHttpProxy.start(targetPort: plain.port)
        ..requireAuth = 'Basic ${base64Encode(utf8.encode('me:s3cret'))}';
      ProxyRouting.set(
        ProxySettings(
          type: ProxyType.http,
          host: '127.0.0.1',
          port: proxy.port,
          username: 'me',
          password: 's3cret',
        ),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance('http://nas.tailnet.ts.net:8989'),
      ]);
      final HttpClient client = AtriumHttpOverrides().createHttpClient(null);
      final (int status, String _) =
          await _get(client, 'http://nas.tailnet.ts.net:8989/api');
      client.close(force: true);
      expect(status, 200);
      expect(proxy.requests.last.proxyAuthorization, proxy.requireAuth);
    });

    test('wrong credentials end in a 407, not a retry loop', () async {
      proxy = await FakeHttpProxy.start(targetPort: plain.port)
        ..requireAuth = 'Basic ${base64Encode(utf8.encode('me:right'))}';
      ProxyRouting.set(
        ProxySettings(
          type: ProxyType.http,
          host: '127.0.0.1',
          port: proxy.port,
          username: 'me',
          password: 'wrong',
        ),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance('http://nas.tailnet.ts.net:8989'),
      ]);
      final HttpClient client = AtriumHttpOverrides().createHttpClient(null);
      final (int status, String _) =
          await _get(client, 'http://nas.tailnet.ts.net:8989/api');
      client.close(force: true);
      expect(status, 407);
      expect(proxy.requests, hasLength(1));
      expect(plainHits, 0);
    });

    test('the local URL connects directly', () async {
      proxy = await FakeHttpProxy.start(targetPort: plain.port);
      ProxyRouting.set(
        ProxySettings(type: ProxyType.http, host: '127.0.0.1', port: proxy.port),
      );
      ProxyRouting.updateRoutes(<Instance>[
        _instance(
          'http://nas.tailnet.ts.net:8989',
          localUrl: 'http://127.0.0.1:${plain.port}',
        ),
      ]);
      final HttpClient client = AtriumHttpOverrides().createHttpClient(null);
      final (int status, String _) =
          await _get(client, 'http://127.0.0.1:${plain.port}/local');
      client.close(force: true);
      expect(status, 200);
      expect(proxy.requests, isEmpty);
    });
  });
}
