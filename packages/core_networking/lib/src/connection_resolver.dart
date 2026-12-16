import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';
import 'package:meta/meta.dart';

import 'client_certificate.dart';
import 'network_fingerprint.dart';
import 'tls_client.dart';

typedef ProbeClientFactory = Dio Function(
  bool allowSelfSignedCerts,
  bool presentClientCertificate,
);

/// Picks between the LAN URL and WAN URL of an [Instance] for outgoing
/// requests.
///
/// Strategy:
///
/// * `UrlMode.forceLocal`  → always returns the LAN URL.
/// * `UrlMode.forceExternal` → always returns the WAN URL.
/// * `UrlMode.auto` (default) → on first request for the instance under the
///   current [NetworkFingerprint], probes the LAN URL with a short timeout.
///   If the probe gets *any* HTTP response (even 401/404), the host is
///   reachable on the LAN and we cache "use LAN" until the TTL expires or
///   connectivity changes. If the probe fails, we fall back to WAN and cache
///   "use WAN" with the same TTL.
///
/// The cache is per-instance per-network, so a phone moving from home Wi-Fi
/// to mobile data invalidates only the home-Wi-Fi entry.
class ConnectionResolver {
  ConnectionResolver({
    required Connectivity connectivity,
    Dio? probeClient,
    ProbeClientFactory? probeClientFactory,
    ConnectionCacheStore? cacheStore,
    this.probeTimeout = const Duration(milliseconds: 1500),
    this.cacheTtl = const Duration(minutes: 5),
  })  : _connectivity = connectivity,
        _store = cacheStore,
        _sharedProbeClient = probeClient,
        _probeClientFactory = probeClientFactory ??
            ((bool allowSelfSignedCerts, bool presentClientCertificate) =>
                probeClient ??
                _buildProbeClient(
                  allowSelfSignedCerts,
                  presentClientCertificate,
                ));

  final Connectivity _connectivity;
  final Dio? _sharedProbeClient;
  final ProbeClientFactory _probeClientFactory;

  /// Optional persistence for verdicts across cold starts. Null = in-memory
  /// only (the resolver works fine without it).
  final ConnectionCacheStore? _store;

  /// How long to wait for a LAN probe to respond before giving up.
  final Duration probeTimeout;

  /// How long a cached LAN/WAN verdict stays trusted for a given
  /// (instance, network) pair before being re-probed.
  final Duration cacheTtl;

  final Map<String, _CacheEntry> _cache = <String, _CacheEntry>{};
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  NetworkFingerprint _currentFingerprint = NetworkFingerprint.unknown;

  /// Begin listening to connectivity changes. Call once at app start.
  Future<void> start() async {
    final List<ConnectivityResult> initial =
        await _connectivity.checkConnectivity();
    _currentFingerprint = NetworkFingerprint(initial);
    _connectivitySub = _connectivity.onConnectivityChanged.listen((
      List<ConnectivityResult> transports,
    ) {
      final NetworkFingerprint next = NetworkFingerprint(transports);
      if (next != _currentFingerprint) {
        _currentFingerprint = next;
        // Connectivity changed - drop every cached verdict so the next
        // request re-probes under the new network.
        _cache.clear();
      }
    });
  }

  /// Release resources. Call on app dispose.
  Future<void> dispose() async {
    await _connectivitySub?.cancel();
    _sharedProbeClient?.close(force: true);
  }

  /// Resolve the URL to use for [instance] right now. Always returns a
  /// non-null `Uri` even if both URLs are blank - callers should validate
  /// instances before they get here.
  Future<Uri> resolve(Instance instance) async {
    final Uri? local = _tryParse(instance.localUrl);
    final Uri? external = _tryParse(instance.externalUrl);

    switch (instance.urlMode) {
      case UrlMode.forceLocal:
        return local ?? external ?? Uri();
      case UrlMode.forceExternal:
        return external ?? local ?? Uri();
      case UrlMode.auto:
        // If only one URL is configured, no choice to make.
        if (local == null) {
          return external ?? Uri();
        }
        if (external == null) {
          return local;
        }

        // Opted-in instances also key on the certificate: a new or removed
        // one can change whether the LAN address answers. Others keep the
        // same key as before.
        final String key = instance.useClientCertificate
            ? '${instance.id}|${_currentFingerprint.key}|cert:${ClientCertificateTrust.fingerprint}'
            : '${instance.id}|${_currentFingerprint.key}';
        final _CacheEntry? hit = _cache[key];
        if (hit != null && !hit.isExpired) {
          return hit.useLocal ? local : external;
        }

        // Survive cold starts (and mid-session network changes that cleared
        // the in-memory cache): trust a persisted verdict while within its TTL
        // before paying for a fresh LAN probe.
        final PersistedConnectionVerdict? stored = _store?.get(key);
        if (stored != null &&
            stored.expiresAtMs > DateTime.now().millisecondsSinceEpoch) {
          final _CacheEntry restored = _CacheEntry(
            useLocal: stored.useLocal,
            expiresAt: DateTime.fromMillisecondsSinceEpoch(stored.expiresAtMs),
          );
          _cache[key] = restored;
          return restored.useLocal ? local : external;
        }

        final int revisionBefore = ClientCertificateTrust.revision;
        final bool reachable = await _probe(
          local,
          allowSelfSignedCerts: instance.allowSelfSignedCerts,
          presentClientCertificate: instance.useClientCertificate,
        );
        // The probe builds its connection lazily; if the certificate changed
        // meanwhile, the verdict was made with a different one. Use it for
        // this call but don't keep it.
        // The revision catches a change that ends on the same certificate.
        if (instance.useClientCertificate &&
            (ClientCertificateTrust.revision != revisionBefore ||
                !key.endsWith('cert:${ClientCertificateTrust.fingerprint}'))) {
          return reachable ? local : external;
        }
        final _CacheEntry entry = _CacheEntry(
          useLocal: reachable,
          expiresAt: DateTime.now().add(cacheTtl),
        );
        _cache[key] = entry;
        _store?.save(
          key,
          PersistedConnectionVerdict(
            useLocal: reachable,
            expiresAtMs: entry.expiresAt.millisecondsSinceEpoch,
          ),
        );
        return reachable ? local : external;
    }
  }

  /// Force the next [resolve] for [instanceId] to re-probe instead of using
  /// any cached verdict. Useful when the user just edited the URLs.
  void invalidate(String instanceId) {
    final String prefix = '$instanceId|';
    _cache.removeWhere((String k, _) => k.startsWith(prefix));
    _store?.deleteWhereKeyStartsWith(prefix);
  }

  Future<bool> _probe(
    Uri url, {
    required bool allowSelfSignedCerts,
    required bool presentClientCertificate,
  }) async {
    final Dio client = _probeClientFactory(
      allowSelfSignedCerts,
      presentClientCertificate,
    );
    try {
      final Response<dynamic> response = await client.requestUri(
        url,
        options: Options(
          method: 'GET',
          sendTimeout: probeTimeout,
          receiveTimeout: probeTimeout,
          // Treat any HTTP response (even 401 / 404) as "host is up".
          validateStatus: (_) => true,
        ),
      );
      // Any non-zero status means we got bytes back from the host.
      return response.statusCode != null;
    } on Exception {
      return false;
    } finally {
      if (!identical(client, _sharedProbeClient)) {
        client.close(force: true);
      }
    }
  }

  static Uri? _tryParse(String raw) {
    if (raw.trim().isEmpty) {
      return null;
    }
    try {
      final Uri uri = Uri.parse(raw);
      if (!uri.hasScheme || uri.host.isEmpty) {
        return null;
      }
      return uri;
    } on FormatException {
      return null;
    }
  }

  static Dio _buildProbeClient(
    bool allowSelfSignedCerts,
    bool presentClientCertificate,
  ) {
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(milliseconds: 1500),
        sendTimeout: const Duration(milliseconds: 1500),
        receiveTimeout: const Duration(milliseconds: 1500),
        followRedirects: false,
      ),
    );
    configureTlsAdapter(
      dio,
      allowSelfSigned: allowSelfSignedCerts,
      presentClientCertificate: presentClientCertificate,
    );
    return dio;
  }

  @visibleForTesting
  NetworkFingerprint get currentFingerprint => _currentFingerprint;

  @visibleForTesting
  int get cacheSize => _cache.length;
}

/// Persistence hook so [ConnectionResolver]'s LAN/WAN verdicts survive a cold
/// start (within their TTL) instead of forcing a fresh LAN probe on launch.
///
/// Calls happen on the request path, so implementations must be cheap and
/// synchronous. The app provides a Hive-backed implementation; tests can pass
/// a fake or omit it entirely.
abstract interface class ConnectionCacheStore {
  /// The verdict stored under [key], or null if absent.
  PersistedConnectionVerdict? get(String key);

  /// Persist (or overwrite) the verdict under [key].
  void save(String key, PersistedConnectionVerdict verdict);

  /// Remove every verdict whose key begins with [prefix] - used to drop all of
  /// one instance's cached networks when its URLs change.
  void deleteWhereKeyStartsWith(String prefix);
}

/// A serialisable LAN/WAN verdict: whether to use the LAN URL, and the epoch
/// millisecond after which the verdict is no longer trusted.
class PersistedConnectionVerdict {
  const PersistedConnectionVerdict({
    required this.useLocal,
    required this.expiresAtMs,
  });

  final bool useLocal;
  final int expiresAtMs;
}

class _CacheEntry {
  const _CacheEntry({required this.useLocal, required this.expiresAt});

  final bool useLocal;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}
