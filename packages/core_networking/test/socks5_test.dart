import 'dart:convert';
import 'dart:io';

import 'package:core_networking/core_networking.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_proxies.dart';

/// Sends a bare HTTP/1.0 GET over [socket] and returns the whole response.
Future<String> _get(Socket socket, String host) async {
  socket.write('GET /hello HTTP/1.0\r\nHost: $host\r\n\r\n');
  await socket.flush();
  return utf8.decode(await socket.fold<List<int>>(
    <int>[],
    (List<int> all, List<int> chunk) => all..addAll(chunk),
  ),);
}

void main() {
  late HttpServer target;
  late FakeSocks5Proxy proxy;

  setUp(() async {
    target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    target.listen((HttpRequest r) {
      r.response
        ..write('hello from ${r.uri.path}')
        ..close();
    });
    proxy = await FakeSocks5Proxy.start(targetPort: target.port);
  });

  tearDown(() async {
    await proxy.close();
    await target.close(force: true);
  });

  test('connects by host name and carries the request', () async {
    final Socket socket = await socks5Connect(
      proxyHost: '127.0.0.1',
      proxyPort: proxy.port,
      host: 'nas.tailnet.ts.net',
      port: 8989,
    );
    final String response = await _get(socket, 'nas.tailnet.ts.net');
    expect(response, contains('hello from /hello'));
    expect(proxy.greetings.single, <int>[0x05, 0x01, 0x00]);
    final Socks5Request req = proxy.requests.single;
    expect(req.atyp, 0x03);
    expect(req.host, 'nas.tailnet.ts.net');
    expect(req.port, 8989);
  });

  test('sends an IPv4 literal as an address, not a name', () async {
    final Socket socket = await socks5Connect(
      proxyHost: '127.0.0.1',
      proxyPort: proxy.port,
      host: '100.64.0.7',
      port: 443,
    );
    socket.destroy();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(proxy.requests.single.atyp, 0x01);
    expect(proxy.requests.single.host, '100.64.0.7');
    expect(proxy.requests.single.port, 443);
  });

  test('sends the username and password when the proxy asks', () async {
    proxy
      ..requireUsername = 'me'
      ..requirePassword = 's3cret';
    final Socket socket = await socks5Connect(
      proxyHost: '127.0.0.1',
      proxyPort: proxy.port,
      host: 'nas.tailnet.ts.net',
      port: 80,
      username: 'me',
      password: 's3cret',
    );
    expect(await _get(socket, 'nas'), contains('hello from /hello'));
    expect(proxy.greetings.single, <int>[0x05, 0x02, 0x00, 0x02]);
    expect(proxy.credentials.single, 'me:s3cret');
  });

  test('a refused username or password fails with a clear message', () {
    proxy.behaviour = Socks5Behaviour.refuseAuth;
    expect(
      socks5Connect(
        proxyHost: '127.0.0.1',
        proxyPort: proxy.port,
        host: 'nas',
        port: 80,
        username: 'me',
        password: 'wrong',
      ),
      throwsA(isA<Socks5Exception>().having(
        (Socks5Exception e) => e.message,
        'message',
        'Proxy refused the username or password',
      ),),
    );
  });

  test('no acceptable method fails with a clear message', () {
    proxy.behaviour = Socks5Behaviour.noAcceptableMethod;
    expect(
      socks5Connect(
        proxyHost: '127.0.0.1',
        proxyPort: proxy.port,
        host: 'nas',
        port: 80,
      ),
      throwsA(isA<Socks5Exception>().having(
        (Socks5Exception e) => e.message,
        'message',
        'Proxy has no usable authentication method',
      ),),
    );
  });

  test('a failed CONNECT reports the proxy reply code', () {
    proxy
      ..behaviour = Socks5Behaviour.failConnect
      ..replyCode = 0x04;
    expect(
      socks5Connect(
        proxyHost: '127.0.0.1',
        proxyPort: proxy.port,
        host: 'nas',
        port: 80,
      ),
      throwsA(isA<Socks5Exception>().having(
        (Socks5Exception e) => e.message,
        'message',
        'Proxy could not reach the host (code 4)',
      ),),
    );
  });

  test('a proxy that hangs up mid-handshake fails, not hangs', () {
    proxy.behaviour = Socks5Behaviour.closeAfterGreeting;
    expect(
      socks5Connect(
        proxyHost: '127.0.0.1',
        proxyPort: proxy.port,
        host: 'nas',
        port: 80,
      ),
      throwsA(isA<Socks5Exception>().having(
        (Socks5Exception e) => e.message,
        'message',
        'Proxy closed the connection',
      ),),
    );
  });

  test('a silent proxy times out', () async {
    proxy.behaviour = Socks5Behaviour.silent;
    final Stopwatch watch = Stopwatch()..start();
    await expectLater(
      socks5Connect(
        proxyHost: '127.0.0.1',
        proxyPort: proxy.port,
        host: 'nas',
        port: 80,
        timeout: const Duration(milliseconds: 300),
      ),
      throwsA(isA<Socks5Exception>().having(
        (Socks5Exception e) => e.message,
        'message',
        'Proxy did not answer in time',
      ),),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('nothing listening on the proxy port fails', () async {
    final ServerSocket gone =
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final int port = gone.port;
    await gone.close();
    await expectLater(
      socks5Connect(proxyHost: '127.0.0.1', proxyPort: port, host: 'nas', port: 80),
      throwsA(isA<SocketException>()),
    );
  });
}
