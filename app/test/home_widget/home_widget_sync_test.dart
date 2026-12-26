import 'dart:io';

import 'package:atrium/src/home_widget/home_widget_sync.dart';
import 'package:atrium/src/home_widget/upcoming_snapshot.dart';
import 'package:atrium/src/home_widget/upcoming_widget_refresher.dart';
import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Host implements UpcomingWidgetHost {
  String? saved;
  int redraws = 0;

  @override
  Future<String?> readSnapshot() async => saved;

  @override
  Future<void> writeSnapshot(String json) async => saved = json;

  @override
  Future<void> redraw() async => redraws++;

  bool widgets = true;

  @override
  Future<bool> hasWidgets() async => widgets;
}

class _Profiles extends ProfileListController {
  @override
  Future<List<Profile>> build() async => <Profile>[];
}

class _Active extends Notifier<Profile?> {
  _Active(this._initial);
  final Profile? _initial;

  @override
  Profile? build() => _initial;

  void set(Profile? p) => state = p;
}

Instance _instance(String name, ServiceKind kind) => Instance(
      id: '$name-${kind.name}',
      name: name,
      kind: kind,
      localUrl: 'http://127.0.0.1:9',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: const InstanceAuth.apiKey(apiKey: 'top-secret'),
    );

Profile _profile(String id, List<Instance> instances) =>
    Profile(id: id, name: id, instances: instances);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late _Host host;
  late NotifierProvider<_Active, Profile?> active;
  late ProviderContainer container;

  Future<void> until(bool Function() done) async {
    for (int i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue);
  }

  File source() => File('${dir.path}/source.json');

  void mount(Profile? initial) {
    active = NotifierProvider<_Active, Profile?>(() => _Active(initial));
    container = ProviderContainer(overrides: [
      homeWidgetHostProvider.overrideWithValue(host),
      homeWidgetDirProvider.overrideWithValue(Future<Directory>.value(dir)),
      homeWidgetSecretsProvider
          .overrideWithValue(ProfileSecrets(AtriumSecureStorage())),
      profileListProvider.overrideWith(_Profiles.new),
      activeProfileProvider.overrideWith((Ref ref) {
        final AsyncValue<List<Profile>> list = ref.watch(profileListProvider);
        return list.isLoading ? null : ref.watch(active);
      }),
      activeInstancesProvider.overrideWith(
          (Ref ref) => ref.watch(activeProfileProvider)?.instances ?? <Instance>[]),
    ]);
    addTearDown(container.dispose);
    container.listen<void>(homeWidgetSyncProvider, (_, __) {});
  }

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    dir = await Directory.systemTemp.createTemp('home_widget_sync');
    host = _Host();
  });
  tearDown(() => dir.delete(recursive: true));

  test('switching profile rewrites the source and refreshes', () async {
    mount(_profile('a', <Instance>[_instance('qbit', ServiceKind.qbittorrent)]));
    await until(() => host.redraws == 1);
    expect(source().readAsStringSync(), isNot(contains('Box')));
    container.read(active.notifier).set(
        _profile('b', <Instance>[_instance('Box', ServiceKind.radarr)]));
    await until(() => host.redraws == 2);
    final String text = source().readAsStringSync();
    expect(text, contains('Box'));
    expect(text, isNot(contains('top-secret')));
  });

  test('renaming an instance rewrites the source', () async {
    mount(_profile('a', <Instance>[_instance('Old', ServiceKind.sonarr)]));
    await until(() => host.redraws == 1);
    container.read(active.notifier).set(
        _profile('a', <Instance>[_instance('Old', ServiceKind.sonarr).copyWith(name: 'New')]));
    await until(() => host.redraws == 2);
    expect(source().readAsStringSync(), contains('New'));
  });

  test('a profile with no calendar services writes noServices', () async {
    mount(_profile('a', <Instance>[_instance('qbit', ServiceKind.qbittorrent)]));
    await until(() => host.redraws == 1);
    expect(UpcomingSnapshot.fromJsonString(host.saved!)!.state,
        UpcomingSnapshotState.noServices);
  });

  test('fixing only an API key refreshes the widget', () async {
    mount(_profile('a', <Instance>[_instance('Home', ServiceKind.sonarr)]));
    await until(() => host.redraws == 1);
    container.read(active.notifier).set(_profile('a', <Instance>[
      _instance('Home', ServiceKind.sonarr)
          .copyWith(auth: const InstanceAuth.apiKey(apiKey: 'fixed-key')),
    ]));
    await until(() => host.redraws == 2);
    expect(source().readAsStringSync(), isNot(contains('fixed-key')));
  });
}
