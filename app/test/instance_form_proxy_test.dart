import 'package:atrium/src/screens/instance_form_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_profile/core_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// The instance form's "Use proxy" switch.
void main() {
  const Instance sonarr = Instance(
    id: 'sonarr',
    name: 'Sonarr',
    kind: ServiceKind.sonarr,
    localUrl: 'https://sonarr.example.test',
    externalUrl: 'https://sonarr.tailnet.ts.net',
    urlMode: UrlMode.auto,
    auth: InstanceAuth.apiKey(apiKey: 'k'),
  );

  late _Profiles profiles;

  tearDown(ProxyRouting.reset);

  Future<void> edit(WidgetTester tester, {bool keepProfiles = false}) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (!keepProfiles) profiles = _Profiles(sonarr);
    final GoRouter router = GoRouter(
      initialLocation: '/edit',
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (BuildContext _, GoRouterState __) =>
              const Scaffold(body: Text('home')),
          routes: <RouteBase>[
            GoRoute(
              path: 'edit',
              builder: (BuildContext _, GoRouterState __) =>
                  InstanceFormScreen(instanceId: sonarr.id),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          profileListProvider.overrideWith(() => profiles),
          activeProfileIdProvider.overrideWith(_Active.new),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder proxySwitch() => find.widgetWithText(SwitchListTile, 'Use proxy');

  Future<void> scrollTo(WidgetTester tester, Finder finder) =>
      tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).first,
      );

  testWidgets('the switch is disabled until a proxy is set',
      (WidgetTester tester) async {
    await edit(tester);
    await scrollTo(tester, proxySwitch());

    final SwitchListTile tile = tester.widget(proxySwitch());
    expect(tile.onChanged, isNull);
    expect(find.text('Set up a proxy in Settings > Network'), findsOneWidget);
  });

  testWidgets('with a proxy it saves useProxy', (WidgetTester tester) async {
    ProxyRouting.set(
      const ProxySettings(
        type: ProxyType.socks5,
        host: '127.0.0.1',
        port: 48115,
      ),
    );
    await edit(tester);
    await scrollTo(tester, proxySwitch());
    expect(
      find.text('Sends the external URL through the proxy in Settings > Network'),
      findsOneWidget,
    );
    await tester.tap(proxySwitch());
    await tester.pumpAndSettle();

    await scrollTo(tester, find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(profiles.saved.single.useProxy, isTrue);
  });

  testWidgets('without an external URL the switch is disabled',
      (WidgetTester tester) async {
    ProxyRouting.set(
      const ProxySettings(
        type: ProxyType.socks5,
        host: '127.0.0.1',
        port: 48115,
      ),
    );
    profiles = _Profiles(sonarr.copyWith(externalUrl: ''));
    await edit(tester, keepProfiles: true);
    await scrollTo(tester, proxySwitch());

    final SwitchListTile tile = tester.widget(proxySwitch());
    expect(tile.onChanged, isNull);
    expect(find.text('Needs an external URL'), findsOneWidget);
  });

  testWidgets('a saved opt-in shows without a proxy and can be turned off',
      (WidgetTester tester) async {
    profiles = _Profiles(sonarr.copyWith(useProxy: true));
    await edit(tester, keepProfiles: true);
    await scrollTo(tester, proxySwitch());

    SwitchListTile tile = tester.widget(proxySwitch());
    expect(tile.value, isTrue);
    expect(tile.onChanged, isNotNull);

    await tester.tap(proxySwitch());
    await tester.pumpAndSettle();
    tile = tester.widget(proxySwitch());
    expect(tile.onChanged, isNull, reason: 'turning it on needs a proxy');

    await scrollTo(tester, find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(profiles.saved.single.useProxy, isFalse);
  });
}

class _Profiles extends ProfileListController {
  _Profiles(this.instance);

  final Instance instance;
  final List<Instance> saved = <Instance>[];

  @override
  Future<List<Profile>> build() async => <Profile>[
        Profile(id: 'p', name: 'Default', instances: <Instance>[instance]),
      ];

  @override
  Future<void> upsertInstance(String profileId, Instance instance) async {
    saved.add(instance);
  }
}

class _Active extends ActiveProfileIdController {
  @override
  String? build() => 'p';

  @override
  Future<void> select(String? id) async => state = id;
}

