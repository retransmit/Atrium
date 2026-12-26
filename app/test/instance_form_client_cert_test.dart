import 'dart:io';
import 'dart:typed_data';

import 'package:atrium/src/screens/instance_form_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_profile/core_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// The instance form's "Use client certificate" switch.
void main() {
  const Instance sonarr = Instance(
    id: 'sonarr',
    name: 'Sonarr',
    kind: ServiceKind.sonarr,
    localUrl: 'https://sonarr.example.test',
    externalUrl: '',
    urlMode: UrlMode.auto,
    auth: InstanceAuth.apiKey(apiKey: 'k'),
  );

  late _Profiles profiles;

  tearDown(() => ClientCertificateTrust.set(null));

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

  Finder certSwitch() => find.widgetWithText(
        SwitchListTile,
        'Use client certificate',
      );

  Future<void> scrollTo(WidgetTester tester, Finder finder) =>
      tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).first,
      );

  testWidgets('the switch is off and disabled without a certificate',
      (WidgetTester tester) async {
    await edit(tester);
    await scrollTo(tester, certSwitch());

    final SwitchListTile tile = tester.widget(certSwitch());
    expect(tile.onChanged, isNull);
    expect(
      find.textContaining('Settings > Network > Client certificate'),
      findsOneWidget,
    );
  });

  testWidgets('with a certificate it saves useClientCertificate',
      (WidgetTester tester) async {
    ClientCertificateTrust.set(ClientCertificate.validate(
      bytes: Uint8List.fromList(File(
        '../packages/core_networking/test/fixtures/mtls/client.p12',
      ).readAsBytesSync()),
      password: 'atrium-test',
      fileName: 'client.p12',
    ));
    await edit(tester);
    await scrollTo(tester, certSwitch());
    await tester.tap(certSwitch());
    await tester.pumpAndSettle();

    await scrollTo(tester, find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();

    expect(profiles.saved.single.useClientCertificate, isTrue);
  });

  testWidgets('a saved opt-in shows without a certificate and can be turned off',
      (WidgetTester tester) async {
    profiles = _Profiles(sonarr.copyWith(useClientCertificate: true));
    await edit(tester, keepProfiles: true);
    await scrollTo(tester, certSwitch());

    SwitchListTile tile = tester.widget(certSwitch());
    expect(tile.value, isTrue);
    expect(tile.onChanged, isNotNull);

    await tester.tap(certSwitch());
    await tester.pumpAndSettle();
    tile = tester.widget(certSwitch());
    expect(tile.value, isFalse);
    expect(tile.onChanged, isNull, reason: 'turning it on needs a certificate');

    await scrollTo(tester, find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(profiles.saved.single.useClientCertificate, isFalse);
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

