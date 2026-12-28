import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_silo/service_silo.dart';

/// The instance fixture: a key on a LAN address, the shape the provider
/// resolves from.
Instance _silo() => const Instance(
      id: 'silo-1',
      name: 'Silo',
      kind: ServiceKind.silo,
      localUrl: 'http://silo.example.test',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: InstanceAuth.apiKey(apiKey: 'silo-fixture-key'),
    );

void main() {
  group('siloClientProvider', () {
    test('rebuilds the client when the transport revision changes', () {
      // The dio caches its connection for the client's lifetime, so the
      // provider must rebuild when the client certificate or the proxy
      // changes - a client built under the old transport would otherwise
      // keep routing and presenting under it. Every sibling self-built
      // client watches the same revision.
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final Instance instance = _silo();

      final SiloClient first = container.read(siloClientProvider(instance));
      container.read(clientCertificateRevisionProvider.notifier).state++;
      final SiloClient second = container.read(siloClientProvider(instance));

      expect(identical(first, second), isFalse);
    });
  });
}