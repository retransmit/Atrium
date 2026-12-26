import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Why a SOCKS5 proxy could not open a tunnel.
class Socks5Exception implements Exception {
  const Socks5Exception(this.message);

  final String message;

  @override
  String toString() => 'Socks5Exception: $message';
}

/// Opens a tunnel to [host]:[port] through the SOCKS5 proxy at
/// [proxyHost]:[proxyPort] (RFC 1928), with username/password auth
/// (RFC 1929) when [username] is set.
///
/// [host] goes to the proxy as a name unless it is an IP literal, so the
/// proxy resolves it (MagicDNS names only resolve on the tailnet).
///
/// With [secure], TLS runs over the tunnel using [context] and
/// [onBadCertificate], and a [SecureSocket] comes back. Otherwise the
/// returned socket carries the raw tunnel.
///
/// [timeout] covers connecting to the proxy, the handshake and TLS, each.
/// [onConnected] gets the proxy connection as soon as it opens. A proxy that
/// cannot be reached throws its [SocketException]; a proxy that refuses
/// throws [Socks5Exception].
Future<Socket> socks5Connect({
  required String proxyHost,
  required int proxyPort,
  required String host,
  required int port,
  String? username,
  String? password,
  bool secure = false,
  SecurityContext? context,
  bool Function(X509Certificate certificate)? onBadCertificate,
  Duration timeout = const Duration(seconds: 15),
  void Function(Socket socket)? onConnected,
}) async {
  final Socket socket =
      await Socket.connect(proxyHost, proxyPort, timeout: timeout);
  // Lets a caller that gives up early (a cancelled connection) close it.
  onConnected?.call(socket);
  final _Reader reader = _Reader(socket);
  try {
    await _handshake(socket, reader, host, port, username, password)
        .timeout(timeout);
  } on TimeoutException {
    socket.destroy();
    throw const Socks5Exception('Proxy did not answer in time');
  } on Object {
    socket.destroy();
    rethrow;
  }
  if (secure) {
    // SecureSocket.secure takes over the connection underneath the stream
    // the handshake read from. The server sends nothing before the TLS
    // ClientHello, so no tunnel bytes are waiting in the reader.
    // Once TLS starts it owns the connection, so destroying [socket] no
    // longer closes it: a handshake that finishes after the timeout is
    // closed when it does.
    final Future<SecureSocket> securing = SecureSocket.secure(
      socket,
      host: host,
      context: context,
      onBadCertificate: onBadCertificate,
    );
    final SecureSocket tls;
    try {
      tls = await securing.timeout(timeout);
    } on TimeoutException {
      unawaited(
        securing.then(
          (SecureSocket late) => late.destroy(),
          onError: (Object _) {},
        ),
      );
      throw const Socks5Exception('TLS did not finish in time');
    } on Object {
      socket.destroy();
      rethrow;
    }
    unawaited(reader.cancel());
    return tls;
  }
  return _TunnelSocket(socket, reader.takeRest());
}

Future<void> _handshake(
  Socket socket,
  _Reader reader,
  String host,
  int port,
  String? username,
  String? password,
) async {
  final bool withAuth = (username ?? '').isNotEmpty;
  socket.add(
    withAuth ? <int>[0x05, 0x02, 0x00, 0x02] : <int>[0x05, 0x01, 0x00],
  );
  final List<int> choice = await reader.take(2);
  if (choice[0] != 0x05) {
    throw const Socks5Exception('Proxy is not a SOCKS5 proxy');
  }
  switch (choice[1]) {
    case 0x00:
      break;
    case 0x02:
      if (!withAuth) {
        throw const Socks5Exception('Proxy refused the username or password');
      }
      final List<int> user = utf8.encode(username!);
      final List<int> pass = utf8.encode(password ?? '');
      if (user.length > 255 || pass.length > 255) {
        throw const Socks5Exception('Proxy refused the username or password');
      }
      socket.add(<int>[0x01, user.length, ...user, pass.length, ...pass]);
      final List<int> status = await reader.take(2);
      if (status[1] != 0x00) {
        throw const Socks5Exception('Proxy refused the username or password');
      }
    default:
      throw const Socks5Exception('Proxy has no usable authentication method');
  }

  final InternetAddress? literal = InternetAddress.tryParse(host);
  final List<int> address;
  if (literal == null) {
    final List<int> name = utf8.encode(host);
    if (name.length > 255) {
      throw const Socks5Exception('Host name is too long for the proxy');
    }
    address = <int>[0x03, name.length, ...name];
  } else if (literal.type == InternetAddressType.IPv4) {
    address = <int>[0x01, ...literal.rawAddress];
  } else {
    address = <int>[0x04, ...literal.rawAddress];
  }
  socket.add(<int>[0x05, 0x01, 0x00, ...address, port >> 8, port & 0xFF]);

  final List<int> reply = await reader.take(4);
  if (reply[1] != 0x00) {
    throw Socks5Exception('Proxy could not reach the host (code ${reply[1]})');
  }
  // Skip the bound address and port the proxy reports.
  switch (reply[3]) {
    case 0x01:
      await reader.take(4 + 2);
    case 0x03:
      final int len = (await reader.take(1))[0];
      await reader.take(len + 2);
    case 0x04:
      await reader.take(16 + 2);
    default:
      throw const Socks5Exception('Proxy sent an unreadable reply');
  }
}

/// Reads exact byte counts off the proxy connection during the handshake,
/// then hands every later byte to a stream.
class _Reader {
  _Reader(Socket socket) {
    _sub = socket.listen(
      (Uint8List data) {
        final StreamController<Uint8List>? rest = _rest;
        if (rest != null) {
          rest.add(data);
          return;
        }
        _buffer.addAll(data);
        _wake();
      },
      onError: (Object e, StackTrace s) {
        _error = e;
        _wake();
        _rest?.addError(e, s);
      },
      onDone: () {
        _done = true;
        _wake();
        _rest?.close();
      },
    );
  }

  late final StreamSubscription<Uint8List> _sub;
  final List<int> _buffer = <int>[];
  Completer<void>? _waiter;
  bool _done = false;
  Object? _error;
  StreamController<Uint8List>? _rest;

  void _wake() {
    final Completer<void>? w = _waiter;
    _waiter = null;
    w?.complete();
  }

  Future<List<int>> take(int n) async {
    while (_buffer.length < n) {
      if (_error != null || _done) {
        throw const Socks5Exception('Proxy closed the connection');
      }
      _waiter = Completer<void>();
      await _waiter!.future;
    }
    final List<int> out = _buffer.sublist(0, n);
    _buffer.removeRange(0, n);
    return out;
  }

  /// The tunnel's incoming bytes from here on, starting with any already
  /// read past the handshake.
  Stream<Uint8List> takeRest() {
    final StreamController<Uint8List> rest = StreamController<Uint8List>(
      onPause: _sub.pause,
      onResume: _sub.resume,
      onCancel: _sub.cancel,
    );
    _rest = rest;
    if (_buffer.isNotEmpty) {
      rest.add(Uint8List.fromList(_buffer));
      _buffer.clear();
    }
    if (_done) rest.close();
    return rest.stream;
  }

  Future<void> cancel() => _sub.cancel();
}

/// The proxy connection after the handshake: reads come from the tunnel
/// stream, everything else goes to the socket.
class _TunnelSocket extends StreamView<Uint8List> implements Socket {
  _TunnelSocket(this._socket, Stream<Uint8List> incoming) : super(incoming);

  final Socket _socket;

  @override
  Encoding get encoding => _socket.encoding;

  @override
  set encoding(Encoding value) => _socket.encoding = value;

  @override
  void add(List<int> data) => _socket.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _socket.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) =>
      _socket.addStream(stream);

  @override
  Future<void> close() => _socket.close();

  @override
  Future<void> get done => _socket.done;

  @override
  Future<void> flush() => _socket.flush();

  @override
  void write(Object? object) => _socket.write(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _socket.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _socket.writeln(object);

  @override
  InternetAddress get address => _socket.address;

  @override
  int get port => _socket.port;

  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;

  @override
  int get remotePort => _socket.remotePort;

  @override
  void destroy() => _socket.destroy();

  @override
  bool setOption(SocketOption option, bool enabled) =>
      _socket.setOption(option, enabled);

  @override
  Uint8List getRawOption(RawSocketOption option) =>
      _socket.getRawOption(option);

  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);
}
