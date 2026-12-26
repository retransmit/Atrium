import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'connection_resolver.dart';
import 'dio_factory.dart';

/// The app's [ConnectionResolver]. Overridden in `main()` with a started
/// instance (its connectivity subscription must be live before first use):
///
/// ```dart
/// final resolver = ConnectionResolver(connectivity: Connectivity());
/// await resolver.start();
/// ProviderScope(overrides: [
///   connectionResolverProvider.overrideWithValue(resolver),
/// ], child: ...);
/// ```
final Provider<ConnectionResolver> connectionResolverProvider =
    Provider<ConnectionResolver>((Ref ref) {
  throw UnimplementedError(
    'connectionResolverProvider must be overridden in main()',
  );
});

/// Builds [Dio] clients for instances, using the resolver above.
final Provider<DioFactory> dioFactoryProvider = Provider<DioFactory>((Ref ref) {
  // Watching the headers here rebuilds the factory, and every client built
  // from it, whenever the active profile's headers change.
  // A new client certificate or proxy (or none) rebuilds every client
  // built from here, since Dio caches its connection for the client's
  // lifetime.
  ref.watch(transportRevisionProvider);
  return DioFactory(
    resolver: ref.watch(connectionResolverProvider),
    globalHeaders: ref.watch(globalHeadersProvider),
  );
});

/// Profile-wide HTTP headers applied to every instance request.
///
/// The app shell keeps this in sync with the active profile's
/// `globalHeaders`; the Dio factory and the self-built clients (Jellyfin,
/// Emby, qBittorrent) read it when constructing their clients. Per-instance
/// `customHeaders` win on key collision.
final StateProvider<Map<String, String>> globalHeadersProvider =
    StateProvider<Map<String, String>>((Ref ref) => const <String, String>{});

/// A [Dio] bound to a specific [Instance], with the right base URL and auth
/// wired in. Cached per instance value; closed automatically when no longer
/// watched.
final instanceDioProvider =
    FutureProvider.family<Dio, Instance>((Ref ref, Instance instance) async {
  final Dio dio = await ref.watch(dioFactoryProvider).create(instance);
  ref.onDispose(() => dio.close(force: true));
  return dio;
});

/// Bumped whenever the client certificate is imported, replaced or removed.
/// Providers that build long-lived clients watch it so their connections
/// pick up the change without a restart.
final StateProvider<int> clientCertificateRevisionProvider =
    StateProvider<int>((Ref ref) => 0);

/// Bumped whenever the proxy is saved, changed or removed.
final StateProvider<int> proxyRevisionProvider =
    StateProvider<int>((Ref ref) => 0);

/// Changes when the client certificate or the proxy changes. Providers that
/// build long-lived clients watch this one, so both reach every client.
final Provider<(int, int)> transportRevisionProvider =
    Provider<(int, int)>(
  (Ref ref) => (
    ref.watch(clientCertificateRevisionProvider),
    ref.watch(proxyRevisionProvider),
  ),
);
