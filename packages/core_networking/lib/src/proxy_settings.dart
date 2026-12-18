import 'dart:convert';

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
  static int _revision = 0;
  static Map<String, String> _routes = const <String, String>{};
  static Map<String, String?> _testing = const <String, String?>{};

  /// The proxy settings, or null when no proxy is set.
  static ProxySettings? get current => _current;

  /// Goes up on every [set], so long-lived clients can tell their cached
  /// connections are out of date.
  static int get revision => _revision;

  /// Replaces the proxy. Pass null to stop using one.
  static void set(ProxySettings? settings) {
    _current = settings;
    _revision++;
  }

  /// Records the external URL addresses of instances that opted in. Local
  /// URLs always connect directly, so they are never added.
  static void updateRoutes(Iterable<Instance> instances) {
    final Map<String, String> routes = <String, String>{};
    for (final Instance instance in instances) {
      final String? origin = _routeOf(instance);
      if (origin != null) routes[instance.id] = origin;
    }
    _routes = routes;
  }

  /// Runs [body] with [candidate]'s routing as given rather than as saved,
  /// so a connection test on an edit form follows the form's own "Use
  /// proxy" switch and external URL.
  static Future<T> whileTesting<T>(
    Instance candidate,
    Future<T> Function() body,
  ) async {
    final Map<String, String?> before = _testing;
    _testing = <String, String?>{...before, candidate.id: _routeOf(candidate)};
    try {
      return await body();
    } finally {
      _testing = before;
    }
  }

  /// Whether a connection to [target] goes through the proxy.
  static bool routes(Uri target) {
    if (_current == null) return false;
    final String? origin = urlOrigin(target.toString());
    if (origin == null) return false;
    for (final MapEntry<String, String?> e in _testing.entries) {
      if (e.value == origin) return true;
    }
    return _routes.entries.any(
      (MapEntry<String, String> e) =>
          e.value == origin && !_testing.containsKey(e.key),
    );
  }

  static String? _routeOf(Instance instance) =>
      instance.useProxy ? urlOrigin(instance.externalUrl) : null;

  @visibleForTesting
  static void reset() {
    _current = null;
    _routes = const <String, String>{};
    _testing = const <String, String?>{};
  }
}

/// Keeps the proxy settings in secure storage, since they can hold a
/// password.
class ProxyStore {
  ProxyStore(this._storage);

  final AtriumSecureStorage _storage;

  static const String _key = 'proxy';

  /// The saved settings, or null when none are saved or they don't parse.
  Future<ProxySettings?> load() async {
    final String? raw = await _storage.read(_key);
    if (raw == null) return null;
    try {
      return ProxySettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  Future<void> save(ProxySettings settings) =>
      _storage.write(_key, jsonEncode(settings.toJson()));

  Future<void> remove() => _storage.delete(_key);
}
