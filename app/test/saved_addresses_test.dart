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
  Future<void> addLocalSavedAddress(String address) async {
    final bool first = state.localSavedAddresses.isEmpty;
    state = state.copyWith(
      localSavedAddresses: <String>[...state.localSavedAddresses, address],
      defaultLocalAddress: first ? () => address : null,
    );
  }

  @override
  Future<void> addExternalSavedAddress(String address) async {
    final bool first = state.externalSavedAddresses.isEmpty;
    state = state.copyWith(
      externalSavedAddresses: <String>[
        ...state.externalSavedAddresses,
        address,
      ],
      defaultExternalAddress: first ? () => address : null,
    );
  }

  @override
  Future<void> removeLocalSavedAddress(String address) async {
    state = state.copyWith(
      localSavedAddresses: state.localSavedAddresses
          .where((String a) => a != address)
          .toList(),
      defaultLocalAddress:
          state.defaultLocalAddress == address ? () => null : null,
      lastLocalAddress: state.lastLocalAddress == address ? () => null : null,
    );
  }

  @override
  Future<void> removeExternalSavedAddress(String address) async {
    state = state.copyWith(
      externalSavedAddresses: state.externalSavedAddresses
          .where((String a) => a != address)
          .toList(),
      defaultExternalAddress:
          state.defaultExternalAddress == address ? () => null : null,
      lastExternalAddress:
          state.lastExternalAddress == address ? () => null : null,
    );
  }

  @override
  Future<void> setDefaultLocalAddress(String? address) async {
    state = state.copyWith(defaultLocalAddress: () => address);
  }

  @override
  Future<void> setDefaultExternalAddress(String? address) async {
    state = state.copyWith(defaultExternalAddress: () => address);
  }

  @override
  Future<void> recordLocalAddressUsed(String address) async {
    state = state.copyWith(
      localSavedAddresses: state.localSavedAddresses.contains(address)
          ? null
          : <String>[...state.localSavedAddresses, address],
      lastLocalAddress: () => address,
    );
  }

  @override
  Future<void> recordExternalAddressUsed(String address) async {
    state = state.copyWith(
      externalSavedAddresses: state.externalSavedAddresses.contains(address)
          ? null
          : <String>[...state.externalSavedAddresses, address],
      lastExternalAddress: () => address,
    );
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
          isLocal: true,
        ),
        'http://192.168.1.10:7878',
      );
    });

    test('external hostnames behind a proxy take no port', () {
      expect(
        urlForSavedAddress(
          'https://sonarr.example.com',
          defaultPort: 7878,
          isLocal: false,
        ),
        'https://sonarr.example.com',
      );
    });

    test('external IP literals are reached directly, with the port', () {
      expect(
        urlForSavedAddress(
          'http://203.0.113.5',
          defaultPort: 8989,
          isLocal: false,
        ),
        'http://203.0.113.5:8989',
      );
    });

    test('the scheme default port is never written out', () {
      expect(
        urlForSavedAddress(
          'http://192.168.1.10',
          defaultPort: 80,
          isLocal: true,
        ),
        'http://192.168.1.10',
      );
      expect(
        urlForSavedAddress(
          'https://192.168.1.10',
          defaultPort: 443,
          isLocal: true,
        ),
        'https://192.168.1.10',
      );
    });

    test('no default port means the bare origin', () {
      expect(
        urlForSavedAddress(
          'https://example.com',
          defaultPort: null,
          isLocal: true,
        ),
        'https://example.com',
      );
      expect(urlForSavedAddress(null, defaultPort: 8989, isLocal: true),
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

    test('first saved becomes default; chosen default wins over later adds',
        () async {
      final ProviderContainer first = container();
      final PreferencesController prefs =
          first.read(preferencesProvider.notifier);

      await prefs.addLocalSavedAddress('http://192.168.1.10');
      await prefs.addLocalSavedAddress('http://192.168.1.20');
      expect(first.read(preferencesProvider).defaultLocalAddress,
          'http://192.168.1.10');

      await prefs.setDefaultLocalAddress('http://192.168.1.20');
      expect(first.read(preferencesProvider).defaultLocalAddress,
          'http://192.168.1.20');

      // Relaunch: everything above survived, and the list kept its order.
      final Preferences relaunched = container().read(preferencesProvider);
      expect(relaunched.localSavedAddresses,
          <String>['http://192.168.1.10', 'http://192.168.1.20']);
      expect(relaunched.defaultLocalAddress, 'http://192.168.1.20');
    });

    test('recording a used address sets last and keeps it saved', () async {
      final ProviderContainer first = container();
      final PreferencesController prefs =
          first.read(preferencesProvider.notifier);

      await prefs.addExternalSavedAddress('https://a.example.com');
      await prefs.recordExternalAddressUsed('https://b.example.com');

      final Preferences state = first.read(preferencesProvider);
      expect(state.lastExternalAddress, 'https://b.example.com');
      expect(state.externalSavedAddresses,
          <String>['https://a.example.com', 'https://b.example.com']);
      // Recording does not steal the user's chosen default.
      expect(state.defaultExternalAddress, 'https://a.example.com');

      final Preferences relaunched = container().read(preferencesProvider);
      expect(relaunched.lastExternalAddress, 'https://b.example.com');
    });

    test('removing the default address clears the default', () async {
      final ProviderContainer first = container();
      final PreferencesController prefs =
          first.read(preferencesProvider.notifier);

      await prefs.addLocalSavedAddress('http://192.168.1.10');
      await prefs.removeLocalSavedAddress('http://192.168.1.10');

      final Preferences relaunched = container().read(preferencesProvider);
      expect(relaunched.localSavedAddresses, isEmpty);
      expect(relaunched.defaultLocalAddress, isNull);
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
            profileRepositoryProvider.overrideWith((Ref ref) => _Repository()),
          ],
          child: MaterialApp(
            home: InstanceFormScreen(initialKind: kind),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    String fieldText(WidgetTester tester, String label) =>
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, label),
            )
            .controller!
            .text;

    testWidgets('pre-fills from the default, with the service port', (
      WidgetTester tester,
    ) async {
      final _FakePreferences prefs = _FakePreferences(
        const Preferences(
          localSavedAddresses: <String>[
            'http://192.168.1.10',
            'http://192.168.1.20',
          ],
          defaultLocalAddress: 'http://192.168.1.10',
          lastLocalAddress: 'http://192.168.1.20',
          externalSavedAddresses: <String>['https://sonarr.example.com'],
          defaultExternalAddress: 'https://sonarr.example.com',
        ),
      );
      await pumpForm(tester, prefs: prefs);

      // Sonarr's own port on the default host; the proxied external
      // hostname stays portless.
      expect(fieldText(tester, 'Local URL'), 'http://192.168.1.10:8989');
      expect(fieldText(tester, 'External URL'), 'https://sonarr.example.com');

      // The other saved address is offered as a chip under the field.
      final Finder chip = find.text('http://192.168.1.20:8989');
      expect(chip, findsOneWidget);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(fieldText(tester, 'Local URL'), 'http://192.168.1.20:8989');
    });

    testWidgets('switching service re-points a pre-filled port', (
      WidgetTester tester,
    ) async {
      final _FakePreferences prefs = _FakePreferences(
        const Preferences(defaultLocalAddress: 'http://192.168.1.10'),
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

    testWidgets('an external IP default is pre-filled with the port', (
      WidgetTester tester,
    ) async {
      final _FakePreferences prefs = _FakePreferences(
        const Preferences(defaultExternalAddress: 'http://203.0.113.5'),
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

    testWidgets('saving remembers the addresses used', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final _FakePreferences prefs = _FakePreferences();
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
            profileRepositoryProvider.overrideWith((Ref ref) => _Repository()),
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
      expect(prefs.state.lastLocalAddress, 'http://192.168.1.99');
      expect(prefs.state.localSavedAddresses,
          <String>['http://192.168.1.99']);
    });
  });

  group('SavedAddressesScreen', () {
    testWidgets('add, default and delete round-trip through preferences', (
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

      expect(find.text('None saved yet.'), findsNWidgets(2));

      await tester.enterText(
        find.byKey(const Key('add-local-address-field')),
        '192.168.1.10',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add').first);
      await tester.pumpAndSettle();

      expect(find.text('http://192.168.1.10'), findsOneWidget);
      expect(find.text('Default'), findsOneWidget);
      expect(prefs.state.defaultLocalAddress, 'http://192.168.1.10');

      await tester.enterText(
        find.byKey(const Key('add-external-address-field')),
        'sonarr.example.com',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add').last);
      await tester.pumpAndSettle();

      expect(find.text('https://sonarr.example.com'), findsOneWidget);
      expect(
        prefs.state.externalSavedAddresses,
        <String>['https://sonarr.example.com'],
      );

      // A second local address can take over as default via its star.
      await tester.enterText(
        find.byKey(const Key('add-local-address-field')),
        '192.168.1.20',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add').first);
      await tester.pumpAndSettle();
      expect(prefs.state.defaultLocalAddress, 'http://192.168.1.10');

      // The first outlined star is the second local row's: the first row is
      // the filled default, and the external section renders after it.
      await tester.tap(find.byIcon(Icons.star_border_outlined).first);
      await tester.pumpAndSettle();
      expect(prefs.state.defaultLocalAddress, 'http://192.168.1.20');

      await tester.tap(
        find.byTooltip('Delete http://192.168.1.10'),
      );
      await tester.pumpAndSettle();
      expect(prefs.state.localSavedAddresses,
          <String>['http://192.168.1.20']);
      expect(find.text('http://192.168.1.10'), findsNothing);
    });
  });
}
