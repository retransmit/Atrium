import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_qbittorrent/service_qbittorrent.dart';

/// The qBittorrent client keeps its connection, and its login, for the whole
/// session. Importing or removing a client certificate has to rebuild it, or
/// the change only lands after a restart.
void main() {
  test('a certificate change rebuilds the client', () async {
    const Instance qbit = Instance(
      id: 'qbit',
      name: 'qBittorrent',
      kind: ServiceKind.qbittorrent,
      localUrl: 'https://qbit.example.test',
      externalUrl: '',
      urlMode: UrlMode.forceLocal,
      auth: InstanceAuth.apiKey(apiKey: 'k'),
      useClientCertificate: true,
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        connectionResolverProvider.overrideWithValue(
          ConnectionResolver(connectivity: Connectivity()),
        ),
      ],
    );
    addTearDown(container.dispose);
    final ProviderSubscription<AsyncValue<Object>> sub = container.listen(
      qbittorrentClientProvider(qbit),
      (_, __) {},
    );
    addTearDown(sub.close);

    final Object first = await container.read(qbittorrentClientProvider(qbit).future);
    container.read(clientCertificateRevisionProvider.notifier).state++;
    final Object second = await container.read(qbittorrentClientProvider(qbit).future);

    expect(identical(first, second), isFalse);
  });

  test('the client is rebuilt when the proxy changes', () async {
    const Instance qbit = Instance(
      id: 'qbit',
      name: 'qBittorrent',
      kind: ServiceKind.qbittorrent,
      localUrl: 'https://qbit.example.test',
      externalUrl: '',
      urlMode: UrlMode.forceLocal,
      auth: InstanceAuth.apiKey(apiKey: 'k'),
      useProxy: true,
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        connectionResolverProvider.overrideWithValue(
          ConnectionResolver(connectivity: Connectivity()),
        ),
      ],
    );
    addTearDown(container.dispose);
    final ProviderSubscription<AsyncValue<Object>> sub = container.listen(
      qbittorrentClientProvider(qbit),
      (_, __) {},
    );
    addTearDown(sub.close);

    final Object first = await container.read(qbittorrentClientProvider(qbit).future);
    container.read(proxyRevisionProvider.notifier).state++;
    final Object second = await container.read(qbittorrentClientProvider(qbit).future);

    expect(identical(first, second), isFalse);
  });
}
