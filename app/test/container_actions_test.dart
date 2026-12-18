import 'dart:async';
import 'dart:io';

import 'package:atrium/src/terminal/container_actions.dart';
import 'package:atrium/src/terminal/docker_shell.dart';
import 'package:atrium/src/terminal/ssh_connector.dart';
import 'package:atrium/src/terminal/terminal_hub.dart';
import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const Instance _host = Instance(
  id: 'host',
  name: 'NAS',
  kind: ServiceKind.dockerHost,
  localUrl: 'ssh://nas',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.ssh(username: 'admin', password: 'pw'),
);
const Instance _service = Instance(
  id: 'sonarr',
  name: 'Sonarr',
  kind: ServiceKind.sonarr,
  localUrl: 'http://sonarr',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.apiKey(apiKey: ''),
  dockerContainer: ' sonarr ',
);

void main() {
  late _Session session;
  late _Hub hub;

  setUp(() async {
    final Directory dir =
        await Directory.systemTemp.createTemp('container-actions');
    Hive.init(dir.path);
    final Box<String> box = await Hive.openBox<String>('settings');
    final KnownHostsStore knownHosts = KnownHostsStore(box);
    session = _Session(knownHosts);
    hub = _Hub(knownHosts, session);
    addTearDown(() async {
      session.dispose();
      hub.dispose();
      await Hive.close();
      await dir.delete(recursive: true);
    });
  });

  Future<void> pump(
    WidgetTester tester, {
    Instance service = _service,
    List<Instance> hosts = const <Instance>[_host],
  }) async {
    session.result = Completer<void>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeInstancesProvider.overrideWithValue(hosts),
          terminalHubProvider.overrideWithValue(hub),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ContainerActions(instance: service),
          ),
        ),
      ),
    );
  }

  testWidgets('actions require a Docker host and a configured container',
      (WidgetTester tester) async {
    await pump(tester, hosts: const <Instance>[]);
    expect(find.byType(ListTile), findsNothing);
    await pump(tester, service: _service.copyWith(dockerContainer: ' '));
    expect(find.byType(ListTile), findsNothing);
    await pump(tester, service: _host.copyWith(dockerContainer: 'host'));
    expect(find.byType(ListTile), findsNothing);
    await pump(tester);
    expect(find.byType(ListTile), findsNWidgets(5));
  });

  testWidgets('start uses the selected host and prevents duplicate actions',
      (WidgetTester tester) async {
    final Instance secondHost = _host.copyWith(id: 'second');
    await pump(
      tester,
      service: _service.copyWith(dockerHostId: secondHost.id),
      hosts: <Instance>[_host, secondHost],
    );
    await tester.tap(find.text('Start container'));
    await tester.pump();
    expect(session.calls, <DockerAction>[DockerAction.start]);
    expect(session.host?.id, secondHost.id);
    expect(session.container, 'sonarr');
    expect(session.tabs, isEmpty);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Unpause container'));
    await tester.pump();
    expect(session.calls, hasLength(1));
    session.result.complete();
    await tester.pumpAndSettle();
    expect(find.text('Docker start completed: sonarr'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('stop can be cancelled without contacting the host',
      (WidgetTester tester) async {
    await pump(tester);
    await tester.tap(find.text('Stop container'));
    await tester.pumpAndSettle();
    expect(find.text('Stop container?'), findsOneWidget);
    expect(session.calls, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(session.calls, isEmpty);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('restart confirms and reports errors instead of success',
      (WidgetTester tester) async {
    await pump(tester);
    await tester.tap(find.text('Restart container'));
    await tester.pumpAndSettle();
    expect(session.calls, isEmpty);
    await tester.tap(
      find.widgetWithText(FilledButton, 'Restart container'),
    );
    await tester.pump();
    expect(session.calls, <DockerAction>[DockerAction.restart]);
    session.result.completeError(StateError('permission denied'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not restart sonarr:'), findsOneWidget);
    expect(find.textContaining('permission denied'), findsOneWidget);
    expect(find.textContaining('completed:'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}

class _Hub extends TerminalHub {
  _Hub(super.knownHosts, this.fakeSession);

  final _Session fakeSession;

  @override
  HostSession session(String hostId) => fakeSession;
}

class _Session extends HostSession {
  _Session(KnownHostsStore knownHosts) : super('host', knownHosts);

  final List<DockerAction> calls = <DockerAction>[];
  late Completer<void> result;
  Instance? host;
  String? container;

  @override
  Future<void> runDockerAction(
    Instance host,
    HostKeyPrompter onHostKey,
    DockerAction action,
    String container,
  ) {
    this.host = host;
    this.container = container;
    calls.add(action);
    return result.future;
  }
}
