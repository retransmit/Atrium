import 'package:atrium/src/proxy.dart';
import 'package:atrium/src/screens/proxy_screen.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Settings > Network > Proxy.
void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues(<String, String>{}));
  tearDown(ProxyRouting.reset);

  Future<ProviderContainer> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ProviderContainer c = ProviderContainer(
      overrides: <Override>[
        proxyStoreProvider.overrideWithValue(ProxyStore(AtriumSecureStorage())),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: ProxyScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return c;
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('saves a SOCKS5 proxy', (WidgetTester tester) async {
    final ProviderContainer c = await open(tester);
    await tester.enterText(field('Host'), '127.0.0.1');
    await tester.enterText(field('Port'), '48115');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(
      c.read(proxySettingsProvider),
      const ProxySettings(
        type: ProxyType.socks5,
        host: '127.0.0.1',
        port: 48115,
      ),
    );
    expect(find.text('Remove'), findsOneWidget);
  });

  testWidgets('saves an HTTP proxy with credentials',
      (WidgetTester tester) async {
    final ProviderContainer c = await open(tester);
    await tester.tap(find.text('HTTP'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Host'), 'proxy.lan');
    await tester.enterText(field('Port'), '3128');
    await tester.enterText(field('Username (optional)'), 'me');
    await tester.enterText(field('Password'), 's3cret');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(
      c.read(proxySettingsProvider),
      const ProxySettings(
        type: ProxyType.http,
        host: 'proxy.lan',
        port: 3128,
        username: 'me',
        password: 's3cret',
      ),
    );
  });

  testWidgets('a bad port saves nothing', (WidgetTester tester) async {
    final ProviderContainer c = await open(tester);
    await tester.enterText(field('Host'), '127.0.0.1');
    await tester.enterText(field('Port'), '70000');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Enter a port from 1 to 65535'), findsOneWidget);
    expect(c.read(proxySettingsProvider), isNull);
  });

  testWidgets('credentials an HTTP proxy cannot take are refused',
      (WidgetTester tester) async {
    final ProviderContainer c = await open(tester);
    await tester.tap(find.text('HTTP'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Host'), 'proxy.lan');
    await tester.enterText(field('Port'), '3128');
    await tester.enterText(field('Username (optional)'), 'm:e');
    await tester.enterText(field('Password'), 'x');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text("The username can't contain : or ;"), findsOneWidget);
    expect(c.read(proxySettingsProvider), isNull);
  });

  testWidgets('a host with a scheme or ; is refused',
      (WidgetTester tester) async {
    final ProviderContainer c = await open(tester);
    await tester.enterText(field('Host'), 'http://proxy.lan');
    await tester.enterText(field('Port'), '3128');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(
      find.text('Enter just the host name or IP address, like 127.0.0.1'),
      findsOneWidget,
    );
    expect(c.read(proxySettingsProvider), isNull);
  });

  testWidgets('remove clears the saved proxy', (WidgetTester tester) async {
    final ProviderContainer c = await open(tester);
    await tester.enterText(field('Host'), '127.0.0.1');
    await tester.enterText(field('Port'), '48115');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(c.read(proxySettingsProvider), isNull);
    expect(ProxyRouting.current, isNull);
  });
}
