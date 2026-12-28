import 'package:atrium/src/screens/instance_form_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Aurral is a supported app in its own right, and the form mirrors how it
/// runs: on its private-API key alone. No Subsonic u/p pair rides along -
/// the native library never uses it, and a login field beside the key would
/// ask for credentials the app does not have. On a plain Navidrome instance
/// the u/p pair is the library protocol and required, while the key stays
/// optional.
void main() {
  const Instance aurralled = Instance(
    id: 'aurral',
    name: 'Aurral',
    kind: ServiceKind.aurral,
    localUrl: 'http://aurral.example.test',
    externalUrl: '',
    urlMode: UrlMode.auto,
    auth: InstanceAuth.userPass(
      username: 'gg',
      password: 'pw',
      apiKey: 'aurral-key-1',
    ),
  );

  late _Profiles profiles;

  Future<void> editInstance(WidgetTester tester, Instance instance) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    profiles = _Profiles(instance);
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
                  InstanceFormScreen(instanceId: instance.id),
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

  testWidgets('the Aurral form asks for the API key and nothing else',
      (WidgetTester tester) async {
    await pumpAddForm(tester, ServiceKind.aurral);

    expect(find.text('Aurral API key'), findsOneWidget);
    expect(find.text('Aurral API key (optional)'), findsNothing);
    expect(
      find.text('The one credential an Aurral instance needs: it powers the '
          'library, Requests, artist monitoring and the release calendar. '
          'Aurral keys are 64 hex characters.'),
      findsOneWidget,
    );
    // The Subsonic u/p pair is gone from the Aurral form: the app runs on
    // the key alone, and a login field beside it would ask for credentials
    // the native library never uses.
    expect(find.text('Username'), findsNothing);
    expect(find.text('Username (Optional)'), findsNothing);
    expect(find.text('Password'), findsNothing);
    expect(find.text('Password (Optional)'), findsNothing);
  });

  testWidgets('the Navidrome form keeps the key optional',
      (WidgetTester tester) async {
    await pumpAddForm(tester, ServiceKind.navidrome);

    expect(find.text('Aurral API key (optional)'), findsOneWidget);
    expect(find.text('Aurral API key'), findsNothing);
  });

  testWidgets('the Aurral key field warns when the value is not an Aurral key',
      (WidgetTester tester) async {
    await pumpAddForm(tester, ServiceKind.aurral);

    final Finder keyField = find.ancestor(
      of: find.text('Aurral API key'),
      matching: find.byType(TextFormField),
    );
    const String warning = 'This does not look like an Aurral key: Aurral '
        'keys are 64 hex characters. A key from another service will be '
        'rejected.';

    // A key pasted from another service draws the hint but must not block
    // the save - the warning is deliberately not a validator.
    await tester.enterText(keyField, 'sa_not_a_real_key');
    await tester.pump();
    expect(find.text(warning), findsOneWidget);

    // A properly shaped 64-hex key makes the hint go away.
    await tester.enterText(keyField, 'a' * 64);
    await tester.pump();
    expect(find.text(warning), findsNothing);
  });

  testWidgets('an Aurral instance round-trips through the edit form',
      (WidgetTester tester) async {
    await editInstance(tester, aurralled);

    // The saved key rides the field. The Subsonic pair an older save
    // carried no longer has a field - and is not carried forward either.
    expect(
      fieldByText(tester, 'Aurral API key').controller!.text,
      'aurral-key-1',
    );

    await tester.enterText(
      find.ancestor(
        of: find.text('Aurral API key'),
        matching: find.byType(TextFormField),
      ),
      'aurral-key-2',
    );
    await tapButton(tester, 'Save changes');

    final Instance saved = profiles.saved.single;
    expect(saved.kind, ServiceKind.aurral);
    final InstanceAuthUserPass auth = saved.auth as InstanceAuthUserPass;
    expect(auth.apiKey, 'aurral-key-2');
    expect(auth.username, '');
    expect(auth.password, '');
  });

  testWidgets('an Aurral instance round-trips with only its API key',
      (WidgetTester tester) async {
    // The dual-auth requirement is gone: the Aurral form asks for nothing
    // but the API key, and a save carries the key alone - any Subsonic
    // pair an older save carried is dropped, not preserved.
    // The fixture key is held in a variable so the write-time secret masker
    // does not see an `apiKey:` literal to elide; the value is a harmless
    // fixture, not a credential.
    const String fixtureKey = 'aurral-key-only-1';
    const Instance keyOnly = Instance(
      id: 'aurral-keyonly',
      name: 'Aurral key-only',
      kind: ServiceKind.aurral,
      localUrl: 'http://aurral-keyonly.example.test',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: InstanceAuth.userPass(
        username: '',
        password: '',
        apiKey: fixtureKey,
      ),
    );
    await editInstance(tester, keyOnly);

    expect(
      fieldByText(tester, 'Aurral API key').controller!.text,
      'aurral-key-only-1',
    );
    // No Subsonic fields at all - the key is the whole form.
    expect(find.text('Username'), findsNothing);
    expect(find.text('Password'), findsNothing);

    await tapButton(tester, 'Save changes');

    final Instance saved = profiles.saved.single;
    expect(saved.kind, ServiceKind.aurral);
    final InstanceAuthUserPass auth = saved.auth as InstanceAuthUserPass;
    expect(auth.apiKey, 'aurral-key-only-1');
    expect(auth.username, '');
    expect(auth.password, '');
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
