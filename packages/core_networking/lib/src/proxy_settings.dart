import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_storage/core_storage.dart';
import 'package:meta/meta.dart';

import 'origin.dart';

/// The kind of proxy in Settings > Network.
enum ProxyType {
  /// SOCKS5 (RFC 1928), like TailSocks' local proxy.
  socks5,

  /// An HTTP proxy, using CONNECT for https.
  http,
}

/// The proxy that opted-in instances send their external URL through.
///
/// Holds the password, so never put it in profile JSON, logs or error text.
@immutable
class ProxySettings {
  const ProxySettings({
    required this.type,
    required this.host,
    required this.port,
    this.username,
    this.password,
  });

  factory ProxySettings.fromJson(Map<String, dynamic> json) => ProxySettings(
        type: ProxyType.values.byName(json['type'] as String),
        host: json['host'] as String,
        port: json['port'] as int,
        username: json['username'] as String?,
        password: json['password'] as String?,
      );

  final ProxyType type;
  final String host;
  final int port;
  final String? username;
  final String? password;

  /// Whether the proxy asks for a username and password.
  bool get hasCredentials => (username ?? '').isNotEmpty;

  /// Why [host] can't be used, or null when it can. It must be a bare host
  /// name or IP address: no scheme, port, brackets, spaces, '@' or ';'.
  /// dart:io's proxy string splits on ';' and '@', and an error about a bad
  /// string would quote the password along with it.
  String? get hostProblem {
    if (host.isEmpty) return 'Enter the proxy host';
    if (InternetAddress.tryParse(host) != null) return null;
    if (RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(host)) return null;
    return 'Enter just the host name or IP address, like 127.0.0.1';
  }

  /// The first reason these settings can't be used, or null.
  String? get problem => hostProblem ?? credentialsProblem;

  /// Why these credentials can't be used, or null when they can.
  ///
  /// An HTTP proxy's credentials travel in dart:io's "PROXY user:pass@host"
  /// string, which splits on ';' and ':' and rejects an empty password.
  /// SOCKS5 takes up to 255 bytes each.
  String? get credentialsProblem {
    if (!hasCredentials) return null;
    final String user = username!;
    final String pass = password ?? '';
    if (type == ProxyType.http) {
      if (user.contains(':') || user.contains(';')) {
        return "The username can't contain : or ;";
      }
      if (pass.isEmpty) return 'Enter the password';
      if (pass.contains(';')) return "The password can't contain ;";
      if (user.trim() != user || pass.trim() != pass) {
        return "The username and password can't start or end with a space";
      }
    } else if (utf8.encode(user).length > 255 ||
        utf8.encode(pass).length > 255) {
      return 'The username and password must be under 256 bytes each';
    }
    return null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': type.name,
        'host': host,
        'port': port,
        if (username != null) 'username': username,
        if (password != null) 'password': password,
      };

  @override
  bool operator ==(Object other) =>
      other is ProxySettings &&
      other.type == type &&
      other.host == host &&
      other.port == port &&
      other.username == username &&
      other.password == password;

  @override
  int get hashCode => Object.hash(type, host, port, username, password);

  @override
  String toString() => 'ProxySettings(${type.name} $host:$port'
      '${hasCredentials ? ', with credentials' : ''})';
}

/// The proxy in use and the addresses that go through it.
///
/// A static registry like [ClientCertificateTrust]: the HTTP override, the
/// instance clients and the artwork loader read it without a Riverpod
/// scope, which the home-screen widget's background job does not have.
abstract final class ProxyRouting {
  static ProxySettings? _current;
  static bool _unavailable = false;
  static int _revision = 0;
  static Map<String, String> _routes = const <String, String>{};

  /// The proxy settings, or null when no proxy is set.
  static ProxySettings? get current => _current;

  /// Goes up on every [set], so long-lived clients can tell their cached
  /// connections are out of date.
  static int get revision => _revision;

  /// Whether a saved proxy exists but could not be read. Routed
  /// connections then fail rather than go direct.
  static bool get unavailable => _unavailable;

  /// Replaces the proxy. Pass null to stop using one.
  static void set(ProxySettings? settings) {
    _current = settings;
    _unavailable = false;
    _revision++;
  }

  /// The saved proxy could not be read (secure storage failed or the entry
  /// is damaged). Services that opted in fail until it is saved again,
  /// instead of quietly connecting directly.
  static void markUnavailable() {
    _current = null;
    _unavailable = true;
    _revision++;
  }

  /// Records the external URL addresses of instances that opted in. Local
  /// URLs always connect directly, so they are never added. A change bumps
  /// [revision]: dart:io reuses an idle connection to the same address
  /// without asking whether to proxy it, so clients must be rebuilt.
  static void updateRoutes(Iterable<Instance> instances) {
    final Map<String, String> routes = <String, String>{};
    for (final Instance instance in instances) {
      final String? origin = _routeOf(instance);
      if (origin != null) routes[instance.id] = origin;
    }
    if (!_sameRoutes(_routes, routes)) _revision++;
    _routes = routes;
  }

  static bool _sameRoutes(Map<String, String> a, Map<String, String> b) =>
      a.length == b.length &&
      a.entries.every((MapEntry<String, String> e) => b[e.key] == e.value);

  static final Object _testingKey = Object();

  /// Runs [body] with [candidate]'s routing as given rather than as saved,
  /// so a connection test on an edit form follows the form's own "Use
  /// proxy" switch and external URL.
  ///
  /// The override lives in [body]'s zone, so only the test's own requests
  /// see it: the app's other requests keep the saved routing meanwhile, and
  /// nothing is left behind when overlapping tests finish.
  static Future<T> whileTesting<T>(
    Instance candidate,
    Future<T> Function() body,
  ) {
    final Map<String, String?> outer =
        (Zone.current[_testingKey] as Map<String, String?>?) ??
            const <String, String?>{};
    return runZoned(
      body,
      zoneValues: <Object, Object>{
        _testingKey: <String, String?>{
          ...outer,
          candidate.id: _routeOf(candidate),
        },
      },
    );
  }

  /// Whether a connection to [target] goes through the proxy.
  static bool routes(Uri target) {
    if (_current == null && !_unavailable) return false;
    final String? origin = urlOrigin(target.toString());
    if (origin == null) return false;
    final Map<String, String?> testing =
        (Zone.current[_testingKey] as Map<String, String?>?) ??
            const <String, String?>{};
    if (testing.values.contains(origin)) return true;
    return _routes.entries.any(
      (MapEntry<String, String> e) =>
          e.value == origin && !testing.containsKey(e.key),
    );
  }

  static String? _routeOf(Instance instance) =>
      instance.useProxy ? urlOrigin(instance.externalUrl) : null;

  @visibleForTesting
  static void reset() {
    _current = null;
    _unavailable = false;
    _routes = const <String, String>{};
  }
}

/// Keeps the proxy settings in secure storage, since they can hold a
/// password.
class ProxyStore {
  ProxyStore(this._storage);

  final AtriumSecureStorage _storage;

  static const String _key = 'proxy';

  /// The saved settings, or null when none are saved. Throws
  /// [FormatException] for a damaged entry, so it is not mistaken for no
  /// proxy.
  Future<ProxySettings?> load() async {
    final String? raw = await _storage.read(_key);
    if (raw == null) return null;
    try {
      return ProxySettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      throw const FormatException('The saved proxy settings are damaged');
    }
  }

  Future<void> save(ProxySettings settings) =>
      _storage.write(_key, jsonEncode(settings.toJson()));

  Future<void> remove() => _storage.delete(_key);
}
