import 'dart:async';
import 'dart:io';

import 'proxy_settings.dart';
import 'socks5.dart';

/// Checks a server certificate the client could not verify, for one host
/// and port, like [HttpClient.badCertificateCallback].
typedef BadCertificateCheck = bool Function(
  X509Certificate certificate,
  String host,
  int port,
);

/// Sends [client]'s connections to routed addresses (see
/// [ProxyRouting.routes]) through the proxy in [ProxyRouting.current], and
/// every other connection directly.
///
/// Does nothing when no proxy is set, so those users keep dart:io's own
/// client. [context] and [onBadCertificate] must be what [client] uses, so
/// TLS through a SOCKS5 tunnel checks certificates the same way.
///
/// The proxy is read when the client is built: a client built before the
/// proxy changed keeps the old one, so long-lived clients are rebuilt on
/// [ProxyRouting.revision].
void installProxyRouting(
  HttpClient client, {
  SecurityContext? context,
  required BadCertificateCheck onBadCertificate,
}) {
  final ProxySettings? proxy = ProxyRouting.current;
  if (ProxyRouting.unavailable || (proxy != null && proxy.problem != null)) {
    // A proxy is meant to be used but can't be: routed connections fail
    // here rather than go direct, and invalid settings never reach
    // dart:io, whose error would quote the password.
    _installFailClosed(client, context, onBadCertificate);
    return;
  }
  if (proxy == null) return;
  switch (proxy.type) {
    case ProxyType.http:
      // Credentials go in the proxy string rather than addProxyCredentials:
      // dart:io never marks added proxy credentials as used, so a wrong
      // password makes it retry the 407 forever. From the string it sends
      // them once and hands the 407 back.
      final String auth = proxy.hasCredentials
          ? '${proxy.username}:${proxy.password ?? ''}@'
          : '';
      final String via =
          'PROXY $auth${_hostForProxyString(proxy.host)}:${proxy.port}';
      client.findProxy =
          (Uri uri) => ProxyRouting.routes(uri) ? via : 'DIRECT';
    case ProxyType.socks5:
      // The factory decides per connection; nothing else is a proxy here.
      client.findProxy = (Uri _) => 'DIRECT';
      client.connectionFactory =
          (Uri uri, String? proxyHost, int? proxyPort) async {
        final bool secure = uri.scheme == 'https';
        bool check(X509Certificate c) =>
            onBadCertificate(c, uri.host, uri.port);
        if (ProxyRouting.routes(uri)) {
          Socket? opened;
          bool cancelled = false;
          final Future<Socket> tunnel = socks5Connect(
            proxyHost: proxy.host,
            proxyPort: proxy.port,
            host: uri.host,
            port: uri.port,
            username: proxy.username,
            password: proxy.password,
            secure: secure,
            context: context,
            onBadCertificate: check,
            onConnected: (Socket s) {
              opened = s;
              if (cancelled) s.destroy();
            },
          );
          // dart:io cancels on its connection timeout or a forced close;
          // the tunnel must not outlive that. Once TLS has started,
          // destroying the first socket does nothing, so a tunnel that
          // completes after the cancel is closed then.
          unawaited(
            tunnel.then(
              (Socket s) {
                if (cancelled) s.destroy();
              },
              onError: (Object _) {},
            ),
          );
          return ConnectionTask.fromSocket(tunnel, () {
            cancelled = true;
            opened?.destroy();
          });
        }
        return _direct(uri, context, check);
      };
  }
}

/// Connects the way dart:io would without a connection factory.
Future<ConnectionTask<Socket>> _direct(
  Uri uri,
  SecurityContext? context,
  bool Function(X509Certificate) check,
) =>
    uri.scheme == 'https'
        ? SecureSocket.startConnect(
            uri.host,
            uri.port,
            context: context,
            onBadCertificate: check,
          )
        : Socket.startConnect(uri.host, uri.port);

void _installFailClosed(
  HttpClient client,
  SecurityContext? context,
  BadCertificateCheck onBadCertificate,
) {
  client.findProxy = (Uri _) => 'DIRECT';
  client.connectionFactory =
      (Uri uri, String? proxyHost, int? proxyPort) async {
    if (ProxyRouting.routes(uri)) {
      throw const SocketException(
        'The proxy settings could not be used. Open Settings > Network > '
        'Proxy and save them again.',
      );
    }
    return _direct(
      uri,
      context,
      (X509Certificate c) => onBadCertificate(c, uri.host, uri.port),
    );
  };
}

// An IPv6 proxy address needs brackets in a "PROXY host:port" string.
String _hostForProxyString(String host) =>
    host.contains(':') && !host.startsWith('[') ? '[$host]' : host;
