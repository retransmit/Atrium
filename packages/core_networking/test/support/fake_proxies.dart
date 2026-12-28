import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// What the fake SOCKS5 proxy does after the client's greeting.
enum Socks5Behaviour {
  /// Normal: method selection, optional auth, CONNECT, then a pipe.
  serve,

  /// Answers the greeting with 0xFF (no acceptable method).
  noAcceptableMethod,

  /// Accepts the method, then fails username/password auth.
  refuseAuth,

  /// Answers CONNECT with a failure code ([FakeSocks5Proxy.replyCode]).
  failConnect,

  /// Closes the connection right after reading the greeting.
  closeAfterGreeting,

  /// Reads the greeting and never answers.
  silent,
}

/// One CONNECT request the fake SOCKS5 proxy received.
class Socks5Request {
  Socks5Request(this.atyp, this.host, this.port);
  final int atyp;
  final String host;
  final int port;
}

/// A SOCKS5 proxy on loopback that sends every CONNECT to [targetPort] on
/// 127.0.0.1, whatever host was asked for, and records what it saw.
class FakeSocks5Proxy {
  FakeSocks5Proxy._(this._server, this.targetPort);

  static Future<FakeSocks5Proxy> start({required int targetPort}) async {
    final ServerSocket server =
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final FakeSocks5Proxy proxy = FakeSocks5Proxy._(server, targetPort);
    server.listen((Socket client) {
      proxy._sockets.add(client);
      // A handler's error must never ride into the test zone: a reset
      // provoked by teardown is this fake's own business.
      proxy._inFlight.add(
        proxy._handle(client).catchError((Object _) {
          client.destroy();
        }),
      );
    });
    return proxy;
  }

  final ServerSocket _server;
  final int targetPort;
  bool _closing = false;
  final List<Socket> _sockets = <Socket>[];
  final List<Future<void>> _inFlight = <Future<void>>[];
  Socks5Behaviour behaviour = Socks5Behaviour.serve;
  int replyCode = 0x04;

  /// How long to wait after a successful CONNECT reply before connecting to
  /// the target. Whatever the client sends meanwhile is held, then passed on.
  Duration upstreamDelay = Duration.zero;

  /// Completes when a client that got a tunnel hangs up.
  final Completer<void> tunnelClosed = Completer<void>();

  /// When set, the proxy requires username/password (method 0x02).
  String? requireUsername;
  String? requirePassword;

  final List<List<int>> greetings = <List<int>>[];
  final List<Socks5Request> requests = <Socks5Request>[];
  final List<String> credentials = <String>[];
  int connections = 0;

  int get port => _server.port;

  Future<void> close() async {
    _closing = true;
    for (final Socket s in _sockets) {
      s.destroy();
    }
    await _server.close();
    // With the sockets dead every handler unblocks; let them finish so
    // no continuation - and no reset it provokes - arrives after the
    // test that owns this proxy is over.
    for (final Future<void> f in _inFlight) {
      await f;
    }
  }

  Future<void> _handle(Socket client) async {
    connections++;
    final _Bytes input = _Bytes(client);
    try {
      final List<int> head = await input.take(2);
      final List<int> methods = await input.take(head[1]);
      greetings.add(<int>[...head, ...methods]);
      switch (behaviour) {
        case Socks5Behaviour.silent:
          return;
        case Socks5Behaviour.closeAfterGreeting:
          await client.close();
          client.destroy();
          return;
        case Socks5Behaviour.noAcceptableMethod:
          client.add(<int>[0x05, 0xFF]);
          await client.flush();
          return;
        case Socks5Behaviour.serve:
        case Socks5Behaviour.refuseAuth:
        case Socks5Behaviour.failConnect:
          break;
      }
      final bool wantsAuth =
          requireUsername != null || behaviour == Socks5Behaviour.refuseAuth;
      if (wantsAuth) {
        client.add(<int>[0x05, 0x02]);
        final List<int> ver = await input.take(2);
        final String user = utf8.decode(await input.take(ver[1]));
        final int plen = (await input.take(1))[0];
        final String pass = utf8.decode(await input.take(plen));
        credentials.add('$user:$pass');
        final bool ok = behaviour != Socks5Behaviour.refuseAuth &&
            user == requireUsername &&
            pass == requirePassword;
        client.add(<int>[0x01, ok ? 0x00 : 0x01]);
        if (!ok) {
          await client.flush();
          return;
        }
      } else {
        client.add(<int>[0x05, 0x00]);
      }
      final List<int> req = await input.take(4);
      final int atyp = req[3];
      String host;
      if (atyp == 0x01) {
        host = (await input.take(4)).join('.');
      } else if (atyp == 0x03) {
        final int len = (await input.take(1))[0];
        host = utf8.decode(await input.take(len));
      } else {
        host = InternetAddress.fromRawAddress(
          Uint8List.fromList(await input.take(16)),
        ).address;
      }
      final List<int> p = await input.take(2);
      requests.add(Socks5Request(atyp, host, (p[0] << 8) | p[1]));
      if (behaviour == Socks5Behaviour.failConnect) {
        client.add(<int>[0x05, replyCode, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
        await client.flush();
        return;
      }
      // Reply with a domain-name bound address, to exercise that path.
      client
          .add(<int>[0x05, 0x00, 0x00, 0x03, 4, ...ascii.encode('bind'), 0, 1]);
      input.onDone = () {
        if (!tunnelClosed.isCompleted) tunnelClosed.complete();
      };
      // The test may already be over and the target gone when this runs:
      // a closing proxy bails out quietly instead of connecting to a
      // server teardown already closed.
      if (upstreamDelay > Duration.zero) {
        await Future<void>.delayed(upstreamDelay);
      }
      if (_closing) {
        client.destroy();
        return;
      }
      final Socket upstream =
          await Socket.connect(InternetAddress.loopbackIPv4, targetPort);
      _sockets.add(upstream);
      input.pipeTo(upstream);
      upstream.listen(
        (Uint8List data) {
          try {
            client.add(data);
          } on Object {
            // The client hung up mid-tunnel.
          }
        },
        onDone: client.destroy,
        onError: (_) {},
      );
    } on Object {
      client.destroy();
    }
  }
}

/// One request the fake HTTP proxy received.
class HttpProxyRequest {
  HttpProxyRequest(this.line, this.proxyAuthorization);
  final String line;
  final String? proxyAuthorization;
}

/// An HTTP proxy on loopback. CONNECT tunnels to [targetPort] on 127.0.0.1
/// whatever host was asked for; absolute-URI requests are forwarded there
/// too. [requireAuth] answers 407 until the right Basic header arrives.
class FakeHttpProxy {
  FakeHttpProxy._(this._server, this.targetPort);

  static Future<FakeHttpProxy> start({required int targetPort}) async {
    final ServerSocket server =
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final FakeHttpProxy proxy = FakeHttpProxy._(server, targetPort);
    server.listen((Socket client) {
      proxy._sockets.add(client);
      // As the SOCKS5 fake: a handler's error must never ride into the
      // test zone after its test is over.
      proxy._inFlight.add(
        proxy._handle(client).catchError((Object _) {
          client.destroy();
        }),
      );
    });
    return proxy;
  }

  final ServerSocket _server;
  final int targetPort;
  bool _closing = false;
  final List<Socket> _sockets = <Socket>[];
  final List<Future<void>> _inFlight = <Future<void>>[];
  String? requireAuth;
  final List<HttpProxyRequest> requests = <HttpProxyRequest>[];

  int get port => _server.port;

  Future<void> close() async {
    _closing = true;
    for (final Socket s in _sockets) {
      s.destroy();
    }
    await _server.close();
    for (final Future<void> f in _inFlight) {
      await f;
    }
  }

  Future<void> _handle(Socket client) async {
    final _Bytes input = _Bytes(client);
    try {
      final List<int> headBytes =
          await input.takeUntil(ascii.encode('\r\n\r\n'));
      final List<String> lines = latin1.decode(headBytes).split('\r\n');
      String? auth;
      for (final String l in lines.skip(1)) {
        final int i = l.indexOf(':');
        if (i > 0 && l.substring(0, i).toLowerCase() == 'proxy-authorization') {
          auth = l.substring(i + 1).trim();
        }
      }
      requests.add(HttpProxyRequest(lines.first, auth));
      if (requireAuth != null && auth != requireAuth) {
        client.add(
          ascii.encode(
            'HTTP/1.1 407 Proxy Authentication Required\r\n'
            'Proxy-Authenticate: Basic realm="proxy"\r\n'
            'Content-Length: 0\r\nConnection: close\r\n\r\n',
          ),
        );
        // Close, not destroy, so the client reads the whole 407.
        await client.close();
        return;
      }
      if (_closing) {
        client.destroy();
        return;
      }
      final Socket upstream =
          await Socket.connect(InternetAddress.loopbackIPv4, targetPort);
      _sockets.add(upstream);
      if (lines.first.startsWith('CONNECT ')) {
        client.add(ascii.encode('HTTP/1.1 200 Connection established\r\n\r\n'));
      } else {
        // Forward the request as origin-form to the target.
        final List<String> parts = lines.first.split(' ');
        final Uri uri = Uri.parse(parts[1]);
        final String path =
            uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
        final String rewritten = <String>[
          '${parts[0]} ${path.isEmpty ? '/' : path} ${parts[2]}',
          ...lines.skip(1).where(
                (String l) => !l.toLowerCase().startsWith('proxy-'),
              ),
        ].join('\r\n');
        upstream.add(latin1.encode(rewritten));
      }
      input.pipeTo(upstream);
      upstream.listen(
        (Uint8List data) {
          try {
            client.add(data);
          } on Object {
            // The client hung up mid-tunnel.
          }
        },
        onDone: client.destroy,
        onError: (_) {},
      );
    } on Object {
      client.destroy();
    }
  }
}

/// Reads exact byte counts off a socket, then hands the rest to a pipe.
class _Bytes {
  _Bytes(Socket socket) {
    _sub = socket.listen(
      (Uint8List data) {
        if (_pipe != null) {
          _pipe!.add(data);
          return;
        }
        _buffer.addAll(data);
        _wake();
      },
      onDone: () {
        _done = true;
        _wake();
        _pipe?.destroy();
        onDone?.call();
      },
      onError: (_) {},
    );
  }

  late final StreamSubscription<Uint8List> _sub;
  final List<int> _buffer = <int>[];
  Completer<void>? _waiter;
  bool _done = false;
  Socket? _pipe;
  void Function()? onDone;

  void _wake() {
    final Completer<void>? w = _waiter;
    _waiter = null;
    w?.complete();
  }

  Future<List<int>> take(int n) async {
    while (_buffer.length < n) {
      if (_done) throw StateError('closed');
      _waiter = Completer<void>();
      await _waiter!.future;
    }
    final List<int> out = _buffer.sublist(0, n);
    _buffer.removeRange(0, n);
    return out;
  }

  Future<List<int>> takeUntil(List<int> marker) async {
    while (true) {
      final int i = _indexOf(marker);
      if (i >= 0) return take(i + marker.length);
      if (_done) throw StateError('closed');
      _waiter = Completer<void>();
      await _waiter!.future;
    }
  }

  int _indexOf(List<int> marker) {
    outer:
    for (int i = 0; i + marker.length <= _buffer.length; i++) {
      for (int j = 0; j < marker.length; j++) {
        if (_buffer[i + j] != marker[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  void pipeTo(Socket upstream) {
    _pipe = upstream;
    if (_buffer.isNotEmpty) {
      upstream.add(_buffer.toList());
      _buffer.clear();
    }
    if (_done) upstream.destroy();
  }

  Future<void> cancel() => _sub.cancel();
}
