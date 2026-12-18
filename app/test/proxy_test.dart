import 'dart:io';

import 'package:atrium/src/home_widget/home_widget_background.dart';
import 'package:atrium/src/proxy.dart';
import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const Instance _opted = Instance(
  id: 'sonarr',
  name: 'Sonarr',
  kind: ServiceKind.sonarr,
  localUrl: 'http://192.168.1.2:8989',
  externalUrl: 'http://nas.tailnet.ts.net:8989',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.apiKey(apiKey: 'k'),
  useProxy: true,
);

const ProxySettings _socks = ProxySettings(
  type: ProxyType.socks5,
  host: '127.0.0.1',
  port: 48115,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues(<String, String>{}));
  tearDown(ProxyRouting.reset);

  ProviderContainer container() {
    final ProviderContainer c = ProviderContainer(
      overrides: <Override>[
        proxyStoreProvider.overrideWithValue(ProxyStore(AtriumSecureStorage())),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  group('ProxyController', () {
    test('save stores the proxy, applies it and rebuilds clients', () async {
      final ProviderContainer c = container();
      final int before = c.read(proxyRevisionProvider);
      await c.read(proxySettingsProvider.notifier).save(_socks);

      expect(await ProxyStore(AtriumSecureStorage()).load(), _socks);
      expect(ProxyRouting.current, _socks);
      expect(c.read(proxySettingsProvider), _socks);
      expect(c.read(proxyRevisionProvider), before + 1);
    });

    test('remove clears it everywhere', () async {
      final ProviderContainer c = container();
      await c.read(proxySettingsProvider.notifier).save(_socks);
      await c.read(proxySettingsProvider.notifier).remove();

      expect(await ProxyStore(AtriumSecureStorage()).load(), isNull);
      expect(ProxyRouting.current, isNull);
      expect(c.read(proxySettingsProvider), isNull);
    });

    test('testing with no service on the proxy says so', () async {
      final ProviderContainer c = container();
      await c.read(proxySettingsProvider.notifier).save(_socks);
      expect(
        await c.read(proxySettingsProvider.notifier).test(const <Instance>[]),
        'No service uses the proxy yet',
      );
    });

    test('testing reaches the first opted-in service through the proxy',
        () async {
      // A plain HttpServer stands in for an HTTP proxy: it gets the request
      // in absolute form and answers it.
      final HttpServer proxy =
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => proxy.close(force: true));
      final List<Uri> seen = <Uri>[];
      proxy.listen((HttpRequest r) {
        seen.add(r.requestedUri);
        r.response.close();
      });
      final ProviderContainer c = container();
      await c.read(proxySettingsProvider.notifier).save(
            ProxySettings(
              type: ProxyType.http,
              host: '127.0.0.1',
              port: proxy.port,
            ),
          );
      ProxyRouting.updateRoutes(const <Instance>[_opted]);

      final String result = await c
          .read(proxySettingsProvider.notifier)
          .test(const <Instance>[_opted]);

      expect(result, 'Reached Sonarr through the proxy');
      expect(seen.single.host, 'nas.tailnet.ts.net');
    });
  });

  group('background job', () {
    test('loads the saved proxy and the routed addresses', () async {
      await ProxyStore(AtriumSecureStorage()).save(_socks);
      await prepareBackgroundTls(
        const <Instance>[_opted],
        ClientCertificateStore(AtriumSecureStorage()),
        proxyStore: ProxyStore(AtriumSecureStorage()),
      );
      expect(ProxyRouting.current, _socks);
      expect(
        ProxyRouting.routes(Uri.parse('http://nas.tailnet.ts.net:8989/api')),
        isTrue,
      );
    });

    test('a storage failure means no proxy rather than a failed refresh',
        () async {
      ProxyRouting.set(_socks);
      await prepareBackgroundTls(
        const <Instance>[_opted],
        ClientCertificateStore(AtriumSecureStorage()),
        proxyStore: _ThrowingProxyStore(),
      );
      expect(ProxyRouting.current, isNull);
    });
  });
}

class _ThrowingProxyStore implements ProxyStore {
  @override
  Future<ProxySettings?> load() => throw StateError('keystore gone');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
