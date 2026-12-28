import 'dart:io';

import 'package:atrium/src/home_widget/widget_source_store.dart';
import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

Instance _instance(String id, ServiceKind kind, InstanceAuth auth) => Instance(
      id: id,
      name: id,
      kind: kind,
      localUrl: 'http://$id.test',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: auth,
    );

final Profile _profile = Profile(
  id: 'p1',
  name: 'Home',
  instances: <Instance>[
    _instance('sonarr', ServiceKind.sonarr,
        const InstanceAuth.apiKey(apiKey: 'sonarr-secret')),
    _instance('radarr', ServiceKind.radarr,
        const InstanceAuth.userPass(username: 'me', password: 'radarr-pass')),
    _instance('silo', ServiceKind.silo,
        const InstanceAuth.apiKey(apiKey: 'silo-secret')),
    _instance('qbit', ServiceKind.qbittorrent,
        const InstanceAuth.userPass(username: 'me', password: 'qbit-pass')),
  ],
);

void main() {
  late Directory dir;
  late ProfileSecrets secrets;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    dir = await Directory.systemTemp.createTemp('widget_source');
    secrets = ProfileSecrets(AtriumSecureStorage());
    for (final Instance i in _profile.instances) {
      await secrets.writeAuth(i);
    }
  });
  tearDown(() => dir.delete(recursive: true));

  test('redact blanks every secret and rehydrate restores it', () async {
    final Profile redacted = ProfileSecrets.redact(_profile);
    final String text = redacted.toJson().toString();
    expect(text, isNot(contains('sonarr-secret')));
    expect(text, isNot(contains('radarr-pass')));
    expect(text, isNot(contains('silo-secret')));
    expect(await secrets.rehydrate(redacted), _profile);
  });

  test('write keeps only calendar services and no secrets', () async {
    await WidgetSourceStore(dir, secrets).write(_profile);
    final String text =
        await File('${dir.path}/source.json').readAsString();
    expect(text, isNot(contains('sonarr-secret')));
    expect(text, isNot(contains('radarr-pass')));
    expect(text, isNot(contains('qbit')));
  });

  test('read rehydrates from secure storage', () async {
    final WidgetSourceStore store = WidgetSourceStore(dir, secrets);
    await store.write(_profile);
    final Profile? back = await store.read();
    expect(back!.instances.map((Instance i) => i.auth), <InstanceAuth>[
      const InstanceAuth.apiKey(apiKey: 'sonarr-secret'),
      const InstanceAuth.userPass(username: 'me', password: 'radarr-pass'),
      const InstanceAuth.apiKey(apiKey: 'silo-secret'),
    ]);
  });

  test('write(null) removes the source', () async {
    final WidgetSourceStore store = WidgetSourceStore(dir, secrets);
    await store.write(_profile);
    await store.write(null);
    expect(File('${dir.path}/source.json').existsSync(), isFalse);
    expect(await store.read(), isNull);
  });

  test('read of a corrupt file is null', () async {
    await File('${dir.path}/source.json').writeAsString('{not json');
    expect(await WidgetSourceStore(dir, secrets).read(), isNull);
  });
}
