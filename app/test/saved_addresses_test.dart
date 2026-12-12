import 'dart:async';
import 'dart:io';

import 'package:atrium/src/preferences.dart';
import 'package:atrium/src/saved_addresses.dart';
import 'package:atrium/src/screens/instance_form_screen.dart';
import 'package:atrium/src/screens/saved_addresses_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive.dart';

/// In-memory preferences: the saved-address setters update state without a
/// settings box, the way the calendar persistence tests fake theirs.
class _FakePreferences extends PreferencesController {
  _FakePreferences([this._initial = const Preferences()]);

  final Preferences _initial;

  @override
  Preferences build() => _initial;

  @override
  Future<void> setSavedLocalAddress(String? address) async {
    state = state.copyWith(savedLocalAddress: () => address);
  }

  @override
  Future<void> setSavedExternalAddress(String? address) async {
    state = state.copyWith(savedExternalAddress: () => address);
  }
}

/// Preferences whose local-address write fails [failures] times first.
class _FlakyPreferences extends _FakePreferences {
  _FlakyPreferences({this.failures = 1});

  int failures;

  @override
  Future<void> setSavedLocalAddress(String? address) async {
    if (failures > 0) {
      failures--;
      throw StateError('settings box unavailable');
    }
    return super.setSavedLocalAddress(address);
  }
}

/// Preferences whose local-address write blocks until [release] completes,
/// then fails — so a second Back can arrive while the first exit flush is
/// still in flight.
class _BlockingFlakyPreferences extends _FakePreferences {
  final Completer<void> release = Completer<void>();
  int attempts = 0;

  @override
  Future<void> setSavedLocalAddress(String? address) async {
    attempts++;
    await release.future;
    throw StateError('settings box unavailable');
  }
}

const Instance _existing = Instance(
  id: 'aria2-1',
  name: 'Home aria2',
  kind: ServiceKind.aria2,
  localUrl: 'http://192.168.1.10:6800',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.apiKey(apiKey: ''),
);

class _Profiles extends ProfileListController {
  _Profiles(this.instance);

  final Instance? instance;
  final List<Instance> saved = <Instance>[];

  @override
  Future<List<Profile>> build() async => <Profile>[
        Profile(
          id: 'p',
          name: 'Default',
          instances: <Instance>[if (instance != null) instance!],
        ),
      ];

  @override
  Future<Profile> createProfile(String name) async =>
      Profile(id: 'p', name: name, instances: const <Instance>[]);

  @override
  Future<void> upsertInstance(String profileId, Instance instance) async {
    saved.add(instance);
  }

  @override
  Future<void> deleteInstance(String profileId, String instanceId) async {}
}

class _Active extends ActiveProfileIdController {
  @override
  String? build() => 'p';

  @override
  Future<void> select(String? id) async => state = id;
}

class _Repository implements ProfileRepository {
  @override
  String newInstanceId() => 'new-instance';

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

void main() {
  group('baseAddressOf', () {
    test('strips port, path and query, keeping scheme and host', () {
      expect(
        baseAddressOf('http://192.168.1.10:8989/api?x=1'),
        'http://192.168.1.10',
      );
      expect(
        baseAddressOf('https://sonarr.example.com/sonarr'),
        'https://sonarr.example.com',
      );
    });

    test('keeps IPv6 brackets', () {
      expect(baseAddressOf('http://[::1]:8989/'), 'http://[::1]');
    });

    test('rejects missing scheme or host', () {
      expect(baseAddressOf('192.168.1.10'), isNull);
      expect(baseAddressOf('not a url'), isNull);
      expect(baseAddressOf(''), isNull);
      expect(baseAddressOf(null), isNull);
    });
  });

  group('normalizeBaseAddress', () {
    test('adds the default scheme to a bare host or IP', () {
      expect(
        normalizeBaseAddress('192.168.1.10', defaultScheme: 'http'),
        'http://192.168.1.10',
      );
      expect(
        normalizeBaseAddress('sonarr.example.com', defaultScheme: 'https'),
        'https://sonarr.example.com',
      );
    });

    test('drops a typed port and path', () {
      expect(
        normalizeBaseAddress('http://nas.local:8989/sonarr',
            defaultScheme: 'http'),
        'http://nas.local',
      );
    });

    test('rejects junk and non-http schemes', () {
      expect(normalizeBaseAddress('', defaultScheme: 'http'), isNull);
      expect(
        normalizeBaseAddress('not a host', defaultScheme: 'http'),
        isNull,
      );
      expect(
        normalizeBaseAddress('ftp://192.168.1.10', defaultScheme: 'http'),
        isNull,
      );
    });
  });

  group('urlForSavedAddress', () {
    test('local addresses take the service default port', () {
      expect(
        urlForSavedAddress(
          'http://192.168.1.10',
          defaultPort: 7878,
        ),
        'http://192.168.1.10:7878',
      );
    });

    test('external hostnames behind a proxy take no port', () {
      expect(
        urlForSavedAddress(
          'https://sonarr.example.com',
          defaultPort: 7878,
        ),
        'https://sonarr.example.com',
      );
    });

    test('external IP literals are reached directly, with the port', () {
      expect(
        urlForSavedAddress(
          'http://203.0.113.5',
          defaultPort: 8989,
        ),
        'http://203.0.113.5:8989',
      );
    });

    test('the scheme default port is never written out', () {
      expect(
        urlForSavedAddress(
          'http://192.168.1.10',
          defaultPort: 80,
        ),
        'http://192.168.1.10',
      );
      expect(
        urlForSavedAddress(
          'https://192.168.1.10',
          defaultPort: 443,
        ),
        'https://192.168.1.10',
      );
    });

    test('an https address takes no port, even an IP', () {
      // https on a service's own port (8989 serves plain http) can never
      // work; https means a proxy on 443.
      expect(
        urlForSavedAddress(
          'https://203.0.113.5',
          defaultPort: 8989,
        ),
        'https://203.0.113.5',
      );
    });

    test('an http hostname takes the service port, local or external', () {
      // A DDNS name with port-forwards, or a Tailscale MagicDNS name.
      expect(
        urlForSavedAddress(
          'http://myhome.duckdns.org',
          defaultPort: 8989,
        ),
        'http://myhome.duckdns.org:8989',
      );
      expect(
        urlForSavedAddress(
          'http://nas.tail1234.ts.net',
          defaultPort: 7878,
        ),
        'http://nas.tail1234.ts.net:7878',
      );
    });

    test('no default port means the bare origin', () {
      expect(
        urlForSavedAddress(
          'https://example.com',
          defaultPort: 7878,
        ),
        'https://example.com',
      );
      expect(
        urlForSavedAddress(
          'https://example.com',
          defaultPort: null,
        ),
        'https://example.com',
      );
      expect(urlForSavedAddress(null, defaultPort: 8989,),
          isNull);
    });
  });

  group('rankedBaseAddresses', () {
    test('most-used host first, first-seen order on ties', () {
      expect(
        rankedBaseAddresses(<String?>[
          'http://192.168.1.10:8989',
          'http://192.168.1.20:7878',
          'http://192.168.1.10:5055',
          '',
          null,
        ]),
        <String>['http://192.168.1.10', 'http://192.168.1.20'],
      );
    });
  });

  group('saved addresses in the settings box', () {
    late Directory tempDir;
    late Box<String> box;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('atrium_saved_addr');
      Hive.init(tempDir.path);
      box = await Hive.openBox<String>('settings');
    });

    tearDown(() async {
      await box.close();
      await Hive.deleteBoxFromDisk('settings');
      tempDir.deleteSync(recursive: true);
    });

    ProviderContainer container() {
      final ProviderContainer c = ProviderContainer(
        overrides: <Override>[settingsBoxProvider.overrideWithValue(box)],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('the two saved addresses survive a relaunch', () async {
      final ProviderContainer first = container();
      final PreferencesController prefs =
          first.read(preferencesProvider.notifier);

      await prefs.setSavedLocalAddress('http://192.168.1.10');
      await prefs.setSavedExternalAddress('https://sonarr.example.com');

      final Preferences relaunched = container().read(preferencesProvider);
      expect(relaunched.savedLocalAddress, 'http://192.168.1.10');
      expect(relaunched.savedExternalAddress, 'https://sonarr.example.com');
    });

    test('clearing one address leaves the other', () async {
      final ProviderContainer first = container();
      final PreferencesController prefs =
          first.read(preferencesProvider.notifier);

      await prefs.setSavedLocalAddress('http://192.168.1.10');
      await prefs.setSavedExternalAddress('https://sonarr.example.com');
      await prefs.setSavedLocalAddress(null);

      final Preferences relaunched = container().read(preferencesProvider);
      expect(relaunched.savedLocalAddress, isNull);
      expect(relaunched.savedExternalAddress, 'https://sonarr.example.com');
    });
  });

  group('InstanceFormScreen saved addresses', () {
    Future<void> pumpForm(
      WidgetTester tester, {
      required _FakePreferences prefs,
      _Profiles? profiles,
      ServiceKind kind = ServiceKind.sonarr,
    }) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      profiles ??= _Profiles(null);
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            preferencesProvider.overrideWith(() => prefs),
            profileListProvider.overrideWith(() => profiles!),
            activeProfileIdProvider.overrideWith(_Active.new),
            profileRepositoryProvider
                .overrideWith((Ref ref) => _Repository()),
          ],
          child: MaterialApp(
            home: InstanceFormScreen(initialKind: kind),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    String fieldText(WidgetTester tester, String label) => tester
        .widget<TextFormField>(
          find.widgetWithText(TextFormField, label),
        )
        .controller!
        .text;

    testWidgets('pre-fills from the saved addresses, with the service port', (
      WidgetTester tester,
    ) async {
      final _FakePreferences prefs = _FakePreferences(
        const Preferences(
          savedLocalAddress: 'http://192.168.1.10',
          savedExternalAddress: 'https://sonarr.example.com',
        ),
      );
      await pumpForm(tester, prefs: prefs);

      // Sonarr's own port on the saved host; the proxied external
      // hostname stays portless. The address lives only in the field:
      // clearing it after touching stays cleared.
      expect(fieldText(tester, 'Local URL'), 'http://192.168.1.10:8989');
      expect(fieldText(tester, 'External URL'), 'https://sonarr.example.com');
      expect(find.byType(ActionChip), findsNothing);
      // The only dropdown on the form is URL selection.
      expect(find.byType(DropdownMenu<UrlMode>), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Local URL'),
        '',
      );
      await tester.pumpAndSettle();
      expect(fieldText(tester, 'Local URL'), '');
    });

    testWidgets('switching service re-points a pre-filled port', (
      WidgetTester tester,
    ) async {
      final _FakePreferences prefs = _FakePreferences(
        const Preferences(savedLocalAddress: 'http://192.168.1.10'),
      );
      await pumpForm(tester, prefs: prefs);
      expect(fieldText(tester, 'Local URL'), 'http://192.168.1.10:8989');

      await tester.tap(find.byKey(const Key('service_header')));
      await tester.pumpAndSettle();
      final Finder radarr =
          find.byKey(const ValueKey<String>('service_option_radarr'));
      await tester.ensureVisible(radarr);
      await tester.pumpAndSettle();
      await tester.tap(radarr);
      await tester.pumpAndSettle();

      expect(fieldText(tester, 'Local URL'), 'http://192.168.1.10:7878');
    });

    testWidgets('an external IP is pre-filled with the port', (
      WidgetTester tester,
    ) async {
      final _FakePreferences prefs = _FakePreferences(
        const Preferences(savedExternalAddress: 'http://203.0.113.5'),
      );
      await pumpForm(tester, prefs: prefs);

      expect(fieldText(tester, 'External URL'), 'http://203.0.113.5:8989');
    });

    testWidgets('falls back to the host existing services live on', (
      WidgetTester tester,
    ) async {
      await pumpForm(
        tester,
        prefs: _FakePreferences(),
        profiles: _Profiles(_existing),
      );

      // aria2 lives on 192.168.1.10:6800; adding Sonarr suggests the same
      // host with Sonarr's port, not aria2's.
      expect(fieldText(tester, 'Local URL'), 'http://192.168.1.10:8989');
    });

    testWidgets('the fallback skips hostnames that belong to one service', (
      WidgetTester tester,
    ) async {
      await pumpForm(
        tester,
        prefs: _FakePreferences(),
        profiles: _Profiles(
          const Instance(
            id: 'sonarr-1',
            name: 'Sonarr',
            kind: ServiceKind.sonarr,
            localUrl: 'http://sonarr:8989',
            externalUrl: 'https://sonarr.example.com',
            urlMode: UrlMode.auto,
            auth: InstanceAuth.apiKey(apiKey: ''),
          ),
        ),
        kind: ServiceKind.radarr,
      );

      expect(fieldText(tester, 'Local URL'), '');
      expect(fieldText(tester, 'External URL'), '');
    });

    testWidgets('an external IP of an existing service is offered', (
      WidgetTester tester,
    ) async {
      await pumpForm(
        tester,
        prefs: _FakePreferences(),
        profiles: _Profiles(
          const Instance(
            id: 'aria2-1',
            name: 'Home aria2',
            kind: ServiceKind.aria2,
            localUrl: 'http://192.168.1.10:6800',
            externalUrl: 'http://100.64.0.10:6800',
            urlMode: UrlMode.auto,
            auth: InstanceAuth.apiKey(apiKey: ''),
          ),
        ),
      );

      expect(fieldText(tester, 'External URL'), 'http://100.64.0.10:8989');
    });

    testWidgets('saving a service does not overwrite the saved addresses', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FakePreferences prefs = _FakePreferences(
        const Preferences(savedLocalAddress: 'http://192.168.1.10'),
      );
      final _Profiles profiles = _Profiles(null);
      final GoRouter router = GoRouter(
        initialLocation: '/form',
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            name: 'dashboard',
            builder: (BuildContext _, GoRouterState __) =>
                const Scaffold(body: Text('home')),
          ),
          GoRoute(
            path: '/form',
            builder: (BuildContext _, GoRouterState __) =>
                const InstanceFormScreen(initialKind: ServiceKind.radarr),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            preferencesProvider.overrideWith(() => prefs),
            profileListProvider.overrideWith(() => profiles),
            activeProfileIdProvider.overrideWith(_Active.new),
            profileRepositoryProvider
                .overrideWith((Ref ref) => _Repository()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Home Radarr',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Local URL'),
        'http://192.168.1.99:7878',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'API key'),
        'test-key',
      );
      final Finder save = find.widgetWithText(FilledButton, 'Add service');
      await tester.scrollUntilVisible(
        save,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(profiles.saved.single.localUrl, 'http://192.168.1.99:7878');
      // The two saved addresses are the user's to change, in Settings.
      expect(prefs.state.savedLocalAddress, 'http://192.168.1.10');
    });
  });

  group('SavedAddressesScreen', () {
    testWidgets('autosaves one internal and one external address', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FakePreferences prefs = _FakePreferences();
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            preferencesProvider.overrideWith(() => prefs),
          ],
          child: const MaterialApp(home: SavedAddressesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Internal address'), findsOneWidget);
      expect(find.text('External address'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);

      // Lets the debounced autosave fire.
      Future<void> settleSave() async {
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pumpAndSettle();
      }

      await tester.enterText(
        find.byKey(const Key('saved-local-address-field')),
        '192.168.1.10',
      );
      await settleSave();
      expect(prefs.state.savedLocalAddress, 'http://192.168.1.10');

      // Leaving the field shows the address as saved.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('saved-local-address-field')),
            )
            .controller!
            .text,
        'http://192.168.1.10',
      );

      // A bare external address is http too: a Tailscale or VPN address is
      // reached directly. A proxy is typed with https://.
      await tester.enterText(
        find.byKey(const Key('saved-external-address-field')),
        '100.64.0.10',
      );
      await settleSave();
      expect(prefs.state.savedExternalAddress, 'http://100.64.0.10');

      await tester.enterText(
        find.byKey(const Key('saved-external-address-field')),
        'https://sonarr.example.com',
      );
      await settleSave();
      expect(prefs.state.savedExternalAddress, 'https://sonarr.example.com');

      // Clearing the field clears the saved address.
      await tester.enterText(
        find.byKey(const Key('saved-external-address-field')),
        '',
      );
      await settleSave();
      expect(prefs.state.savedExternalAddress, isNull);
      expect(prefs.state.savedLocalAddress, 'http://192.168.1.10');
    });

    testWidgets('leaving right after typing still saves the pending edit', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FakePreferences prefs = _FakePreferences();
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            preferencesProvider.overrideWith(() => prefs),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) =>
                          const SavedAddressesScreen(),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Valid text whose debounce hasn't fired yet, then straight back.
      await tester.enterText(
        find.byKey(const Key('saved-local-address-field')),
        '192.168.1.10',
      );
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(prefs.state.savedLocalAddress, 'http://192.168.1.10');
      expect(find.text('Open'), findsOneWidget);
    });

    Future<void> openScreen(
      WidgetTester tester,
      _FakePreferences prefs,
    ) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            preferencesProvider.overrideWith(() => prefs),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (BuildContext _) =>
                          const SavedAddressesScreen(),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('a failed save on leaving offers Retry, which then saves', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FlakyPreferences prefs = _FlakyPreferences(failures: 1);
      await openScreen(tester, prefs);

      await tester.enterText(
        find.byKey(const Key('saved-local-address-field')),
        '192.168.1.10',
      );
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      // Still on the screen, with a way out offered.
      expect(find.text("Couldn't save your addresses"), findsOneWidget);
      expect(find.text('Open'), findsNothing);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(prefs.state.savedLocalAddress, 'http://192.168.1.10');
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('Discard leaves without saving when the write keeps failing', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FlakyPreferences prefs = _FlakyPreferences(failures: 99);
      await openScreen(tester, prefs);

      await tester.enterText(
        find.byKey(const Key('saved-local-address-field')),
        '192.168.1.10',
      );
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't save your addresses"), findsOneWidget);

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      expect(prefs.state.savedLocalAddress, isNull);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('a second Back during a failing exit flush is ignored', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _BlockingFlakyPreferences prefs = _BlockingFlakyPreferences();
      await openScreen(tester, prefs);

      await tester.enterText(
        find.byKey(const Key('saved-local-address-field')),
        '192.168.1.10',
      );
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pump();
      expect(prefs.attempts, 1);

      // The first flush is still blocked in its write; a second Back must
      // not start another exit handler.
      await tester.tap(find.byIcon(Icons.arrow_back));
      prefs.release.complete();
      await tester.pumpAndSettle();

      expect(prefs.attempts, 1);
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      expect(find.text('Open'), findsOneWidget);
      expect(prefs.state.savedLocalAddress, isNull);
    });

    testWidgets('no debounced save runs while the recovery dialog is open', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // The exit flush fails once; the next write would succeed.
      final _FlakyPreferences prefs = _FlakyPreferences(failures: 1);
      await openScreen(tester, prefs);

      await tester.enterText(
        find.byKey(const Key('saved-local-address-field')),
        '192.168.1.10',
      );
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't save your addresses"), findsOneWidget);

      // The dialog takes focus from the field, whose blur handler rewrites
      // the typed text with its normalized form. That must not start a
      // debounced save behind the dialog's back.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(prefs.state.savedLocalAddress, isNull);

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      expect(prefs.state.savedLocalAddress, isNull);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('shows the saved addresses when reopened', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FakePreferences prefs = _FakePreferences(
        const Preferences(
          savedLocalAddress: 'http://192.168.1.10',
          savedExternalAddress: 'https://sonarr.example.com',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            preferencesProvider.overrideWith(() => prefs),
          ],
          child: const MaterialApp(home: SavedAddressesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      String fieldText(Key key) => tester
          .widget<TextField>(find.byKey(key))
          .controller!
          .text;
      expect(
        fieldText(const Key('saved-local-address-field')),
        'http://192.168.1.10',
      );
      expect(
        fieldText(const Key('saved-external-address-field')),
        'https://sonarr.example.com',
      );
    });
  });
}
