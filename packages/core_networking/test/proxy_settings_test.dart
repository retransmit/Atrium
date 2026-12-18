import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

Instance _instance({
  String id = 'i1',
  String localUrl = 'http://192.168.1.2:8989',
  String externalUrl = 'https://sonarr.tailnet.ts.net',
  bool useProxy = true,
}) =>
    Instance(
      id: id,
      name: 'Sonarr',
      kind: ServiceKind.sonarr,
      localUrl: localUrl,
      externalUrl: externalUrl,
      urlMode: UrlMode.auto,
      auth: const InstanceAuth.apiKey(apiKey: ''),
      useProxy: useProxy,
    );

const ProxySettings _socks = ProxySettings(
  type: ProxyType.socks5,
  host: '127.0.0.1',
  port: 48115,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(ProxyRouting.reset);

  group('ProxySettings', () {
    test('round-trips through JSON without credentials', () {
      expect(ProxySettings.fromJson(_socks.toJson()), _socks);
    });

    test('round-trips through JSON with credentials', () {
      const ProxySettings withAuth = ProxySettings(
        type: ProxyType.http,
        host: 'proxy.lan',
        port: 3128,
        username: 'me',
        password: 's3cret',
      );
      expect(ProxySettings.fromJson(withAuth.toJson()), withAuth);
    });

    test('toString never shows the password', () {
      const ProxySettings withAuth = ProxySettings(
        type: ProxyType.socks5,
        host: '127.0.0.1',
        port: 48115,
        username: 'me',
        password: 's3cret',
      );
      expect(withAuth.toString(), isNot(contains('s3cret')));
      expect(withAuth.toString(), contains('127.0.0.1'));
    });
  });

  group('credentialsProblem', () {
    ProxySettings http(String user, String pass) => ProxySettings(
          type: ProxyType.http,
          host: '127.0.0.1',
          port: 3128,
          username: user,
          password: pass,
        );

    test('no credentials or plain ones are fine', () {
      expect(_socks.credentialsProblem, isNull);
      expect(http('me', 'p@ss:word').credentialsProblem, isNull);
    });

    test('rejects what the HTTP proxy string cannot carry', () {
      expect(http('m:e', 'x').credentialsProblem, "The username can't contain : or ;");
      expect(http('me', '').credentialsProblem, 'Enter the password');
      expect(http('me', 'a;b').credentialsProblem, "The password can't contain ;");
      expect(
        http('me', ' x').credentialsProblem,
        "The username and password can't start or end with a space",
      );
    });

    test('SOCKS5 limits each to 255 bytes', () {
      final ProxySettings long = ProxySettings(
        type: ProxyType.socks5,
        host: '127.0.0.1',
        port: 48115,
        username: 'u' * 256,
        password: 'p',
      );
      expect(long.credentialsProblem, isNotNull);
    });
  });

  group('ProxyStore', () {
    late ProxyStore store;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      store = ProxyStore(AtriumSecureStorage());
    });

    test('loads null when nothing is saved', () async {
      expect(await store.load(), isNull);
    });

    test('saves, loads and removes', () async {
      const ProxySettings withAuth = ProxySettings(
        type: ProxyType.socks5,
        host: '127.0.0.1',
        port: 48115,
        username: 'me',
        password: 's3cret',
      );
      await store.save(withAuth);
      expect(await store.load(), withAuth);
      await store.remove();
      expect(await store.load(), isNull);
    });

    test('a corrupt entry loads as null', () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'proxy': 'not json',
      });
      expect(await ProxyStore(AtriumSecureStorage()).load(), isNull);
    });
  });

  group('ProxyRouting', () {
    test('routes nothing without settings', () {
      ProxyRouting.updateRoutes(<Instance>[_instance()]);
      expect(
        ProxyRouting.routes(Uri.parse('https://sonarr.tailnet.ts.net/api')),
        isFalse,
      );
    });

    test('routes the external URL of an instance that opted in', () {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[_instance()]);
      expect(
        ProxyRouting.routes(Uri.parse('https://sonarr.tailnet.ts.net/api/v3')),
        isTrue,
      );
    });

    test('never routes the local URL', () {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[_instance()]);
      expect(
        ProxyRouting.routes(Uri.parse('http://192.168.1.2:8989/api')),
        isFalse,
      );
    });

    test('ignores instances that did not opt in', () {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[_instance(useProxy: false)]);
      expect(
        ProxyRouting.routes(Uri.parse('https://sonarr.tailnet.ts.net/api')),
        isFalse,
      );
    });

    test('an explicit default port and host case match', () {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[
        _instance(externalUrl: 'https://SONARR.tailnet.ts.net:443/base'),
      ]);
      expect(
        ProxyRouting.routes(Uri.parse('https://sonarr.tailnet.ts.net/other')),
        isTrue,
      );
    });

    test('another scheme or port on the same host is not routed', () {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[_instance()]);
      expect(
        ProxyRouting.routes(Uri.parse('http://sonarr.tailnet.ts.net/api')),
        isFalse,
      );
      expect(
        ProxyRouting.routes(Uri.parse('https://sonarr.tailnet.ts.net:8443/')),
        isFalse,
      );
    });

    test('an empty external URL adds no route', () {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[_instance(externalUrl: '')]);
      expect(
        ProxyRouting.routes(Uri.parse('http://192.168.1.2:8989/')),
        isFalse,
      );
    });

    test('whileTesting applies an unsaved opt-in, then restores', () async {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[_instance(useProxy: false)]);
      final Uri api = Uri.parse('https://sonarr.tailnet.ts.net/api');

      final bool during = await ProxyRouting.whileTesting(
        _instance(),
        () async => ProxyRouting.routes(api),
      );

      expect(during, isTrue);
      expect(ProxyRouting.routes(api), isFalse);
    });

    test('whileTesting applies an unsaved opt-out and a new URL', () async {
      ProxyRouting.set(_socks);
      ProxyRouting.updateRoutes(<Instance>[_instance()]);
      final Uri old = Uri.parse('https://sonarr.tailnet.ts.net/api');
      final Uri edited = Uri.parse('https://new.tailnet.ts.net/api');

      await ProxyRouting.whileTesting(
        _instance(externalUrl: 'https://new.tailnet.ts.net'),
        () async {
          expect(ProxyRouting.routes(old), isFalse);
          expect(ProxyRouting.routes(edited), isTrue);
        },
      );
      await ProxyRouting.whileTesting(_instance(useProxy: false), () async {
        expect(ProxyRouting.routes(old), isFalse);
      });
      expect(ProxyRouting.routes(old), isTrue);
    });

    test('set bumps the revision', () {
      final int before = ProxyRouting.revision;
      ProxyRouting.set(_socks);
      expect(ProxyRouting.revision, before + 1);
      ProxyRouting.set(null);
      expect(ProxyRouting.revision, before + 2);
      expect(ProxyRouting.current, isNull);
    });
  });
}
