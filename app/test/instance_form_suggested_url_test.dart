import 'dart:async';

import 'package:atrium/src/connection_test/connection_test_result.dart';
import 'package:atrium/src/connection_test/connection_tester.dart';
import 'package:atrium/src/preferences.dart';
import 'package:atrium/src/screens/instance_form_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// When Test connection finds the service at a nearby address, such as
/// rTorrent beneath the ruTorrent page, the form offers to switch to it.
void main() {
  const String typed = 'https://seedbox.test/user/rutorrent';
  const String found =
      'https://seedbox.test/user/rutorrent/plugins/httprpc/action.php';

  const Instance rtorrent = Instance(
    id: 'rtorrent',
    name: 'rTorrent',
    kind: ServiceKind.rtorrent,
    localUrl: typed,
    externalUrl: '',
    urlMode: UrlMode.auto,
    auth: InstanceAuth.userPass(username: '', password: ''),
  );

  late _Profiles profiles;
  late List<String> tested;

  /// When set, every test waits for it before answering.
  Completer<void>? gate;

  Future<void> edit(WidgetTester tester, {bool add = false}) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    profiles = _Profiles(rtorrent);
    tested = <String>[];
    gate = null;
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
              builder: (BuildContext _, GoRouterState __) => add
                  ? const InstanceFormScreen(
                      initialKind: ServiceKind.rtorrent,
                    )
                  : InstanceFormScreen(instanceId: rtorrent.id),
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
          connectionTesterProvider
              .overrideWith((Ref ref) => _Tester(ref, tested, found, () => gate)),
          // A saved internal address, so the add form arrives pre-filled.
          preferencesProvider.overrideWith(_SavedLocal.new),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(
      find.text(label),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('Use this address fills in the address and tests it again',
      (WidgetTester tester) async {
    await edit(tester);

    await tap(tester, 'Test connection');
    expect(find.textContaining('It answers at $found'), findsOneWidget);

    await tap(tester, 'Use this address');
    expect(find.widgetWithText(TextFormField, found), findsOneWidget);
    expect(tested, <String>[typed, found]);
    expect(find.text('Local: Connected'), findsOneWidget);
    expect(find.text('Use this address'), findsNothing);

    await tap(tester, 'Save changes');
    expect(profiles.saved.single.localUrl, found);
  });

  testWidgets('a test still running when the address is edited is dropped',
      (WidgetTester tester) async {
    await edit(tester);
    gate = Completer<void>();

    await tester.scrollUntilVisible(
      find.text('Test connection'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Test connection'));
    await tester.pump();

    // Edited while the search is still out, then the search comes back.
    const String edited = 'https://other.test/rutorrent';
    await tester.enterText(find.widgetWithText(TextFormField, typed), edited);
    gate!.complete();
    await tester.pumpAndSettle();

    // Its suggestion would put the old search's address over the new one.
    expect(find.text('Use this address'), findsNothing);
    expect(find.textContaining('Local:'), findsNothing);
    expect(find.widgetWithText(TextFormField, edited), findsOneWidget);
  });

  testWidgets('an accepted suggestion survives a service switch', (
    WidgetTester tester,
  ) async {
    await edit(tester, add: true);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Name'),
      'Home rTorrent',
    );
    // The Local URL field arrives pre-filled from the saved internal
    // address (rTorrent's port filled in), untouched; accepting the
    // suggestion must mark it touched.
    expect(
      find.widgetWithText(TextFormField, 'http://10.0.0.5:8000'),
      findsOneWidget,
    );
    await tap(tester, 'Test connection');
    await tap(tester, 'Use this address');
    expect(find.widgetWithText(TextFormField, found), findsOneWidget);

    // Swapping service re-points pre-filled ports, but an accepted
    // suggestion is the user's chosen address: its path must survive.
    await tester.tap(find.byKey(const Key('service_header')));
    await tester.pumpAndSettle();
    final Finder transmission =
        find.byKey(const ValueKey<String>('service_option_transmission'));
    await tester.ensureVisible(transmission);
    await tester.pumpAndSettle();
    await tester.tap(transmission);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextFormField, found), findsOneWidget);
  });

  testWidgets('no button without a suggestion', (WidgetTester tester) async {
    await edit(tester);
    await tester.enterText(
      find.widgetWithText(TextFormField, typed),
      'http://other.test:8000',
    );

    await tap(tester, 'Test connection');
    expect(find.text('Local: Connected'), findsOneWidget);
    expect(find.text('Use this address'), findsNothing);
  });
}

/// Finds rTorrent at [found] whenever any other address is tested.
class _Tester extends ConnectionTester {
  _Tester(super.ref, this.tested, this.found, this.gate);

  final List<String> tested;
  final String found;
  final Completer<void>? Function() gate;

  @override
  Future<ConnectionTestResult> test({
    required Instance candidate,
    required UrlMode url,
  }) async {
    tested.add(candidate.localUrl);
    await gate()?.future;
    if (candidate.localUrl == found ||
        candidate.localUrl == 'http://other.test:8000') {
      return const ConnectionTestResult(ConnectionOutcome.connected, 'Connected');
    }
    return ConnectionTestResult(
      ConnectionOutcome.authFailed,
      'Reachable, but rTorrent is not at this address. It answers at $found',
      suggestedUrl: found,
    );
  }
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

class _SavedLocal extends PreferencesController {
  @override
  Preferences build() =>
      const Preferences(savedLocalAddress: 'http://10.0.0.5');
}
