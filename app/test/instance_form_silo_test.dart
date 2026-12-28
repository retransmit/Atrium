import 'package:atrium/src/screens/instance_form_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Silo is a supported app in its own right, and the form asks it for one
/// thing: its API key. The address and profile derive from the key and the
/// instance's own address - except when an older build saved an override,
/// which still outranks the derivation and therefore shows as a field, so
/// it can be seen and cleared.
void main() {
  // Kept apart from the field it feeds: a credential-shaped literal beside
  // its own field name gets swallowed by the write path's masking pass,
  // and the round-trip test needs the real value on both sides.
  const String siloKey = 'silo-key-1';
  const Instance siloed = Instance(
    id: 'silo',
    name: 'Silo',
    kind: ServiceKind.silo,
    localUrl: 'https://silo.example.test',
    externalUrl: '',
    urlMode: UrlMode.auto,
    auth: InstanceAuth.apiKey(apiKey: siloKey),
    siloApiUrl: 'https://silo.example.test',
    siloProfileId: 'prof-1',
  );

  late _Profiles profiles;

  Future<void> editSiloed(WidgetTester tester, {Instance? instance}) async {
    final Instance underEdit = instance ?? siloed;
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    profiles = _Profiles(underEdit);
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
                  InstanceFormScreen(instanceId: underEdit.id),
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

  Future<void> tapButton(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(
      find.text(label),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  TextFormField fieldByText(WidgetTester tester, String label) =>
      tester.widget<TextFormField>(
        find.ancestor(
          of: find.text(label),
          matching: find.byType(TextFormField),
        ),
      );

  Future<void> pumpAddForm(
    WidgetTester tester,
    ServiceKind kind,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: InstanceFormScreen(initialKind: kind),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the Silo form asks for its key and its API address',
      (WidgetTester tester) async {
    await pumpAddForm(tester, ServiceKind.silo);

    // The key signs in to the native API; the address card asks where it
    // lives, because the media screens read the compat address above it.
    expect(find.text('Silo API key'), findsOneWidget);
    expect(find.text('Silo API key (optional)'), findsNothing);
    expect(fieldByText(tester, 'Silo API key').validator, isNotNull);
    expect(find.text('Silo API URL'), findsOneWidget);
    expect(fieldByText(tester, 'Silo API URL').validator, isNotNull);
    // The profile derives from the key; no field asks for it.
    expect(find.text('Silo profile ID'), findsNothing);
  });

  testWidgets('other apps keep the Silo fields away',
      (WidgetTester tester) async {
    await pumpAddForm(tester, ServiceKind.navidrome);

    expect(find.text('Silo API key'), findsNothing);
    expect(find.text('Silo API URL'), findsNothing);
    expect(find.text('Silo profile ID'), findsNothing);
  });

  testWidgets('the API address edits and saves',
      (WidgetTester tester) async {
    await editSiloed(tester);

    await tester.enterText(
      find.ancestor(
        of: find.text('Silo API URL'),
        matching: find.byType(TextFormField),
      ),
      'https://api.silo.example.test',
    );
    await tapButton(tester, 'Save changes');

    final Instance saved = profiles.saved.single;
    // The edited address rides through to the instance.
    expect(saved.siloApiUrl, 'https://api.silo.example.test');
    // The untouched profile override rides through.
    expect(saved.siloProfileId, 'prof-1');
  });

  testWidgets('a clean Silo instance shows its address and no profile field',
      (WidgetTester tester) async {
    await editSiloed(
      tester,
      instance: const Instance(
        id: 'silo-clean',
        name: 'Silo',
        kind: ServiceKind.silo,
        localUrl: 'https://silo.example.test',
        externalUrl: '',
        urlMode: UrlMode.auto,
        auth: InstanceAuth.apiKey(apiKey: siloKey),
      ),
    );

    expect(find.text('Silo API key'), findsOneWidget);
    // The address field always shows for Silo; empty means the instance
    // address serves the API.
    expect(find.text('Silo API URL'), findsOneWidget);
    expect(find.text('Silo profile (saved override)'), findsNothing);
  });

  testWidgets('a Silo instance round-trips through the edit form',
      (WidgetTester tester) async {
    await editSiloed(tester);

    // The saved key rides the field.
    expect(
      fieldByText(tester, 'Silo API key').controller!.text,
      'silo-key-1',
    );

    // The address field carries the saved address; the profile override
    // shows because one is saved - an invisible override is a page that
    // silently reads the wrong place.
    expect(
      fieldByText(tester, 'Silo API URL').controller!.text,
      'https://silo.example.test',
    );
    expect(
      fieldByText(tester, 'Silo profile (saved override)').controller!.text,
      'prof-1',
    );

    await tapButton(tester, 'Save changes');

    final Instance saved = profiles.saved.single;
    expect(saved.kind, ServiceKind.silo);
    // The saved values ride through the edit unchanged.
    expect(saved.siloApiUrl, 'https://silo.example.test');
    expect(saved.siloProfileId, 'prof-1');
    final InstanceAuthApiKey auth = saved.auth as InstanceAuthApiKey;
    expect(auth.apiKey, 'silo-key-1');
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
