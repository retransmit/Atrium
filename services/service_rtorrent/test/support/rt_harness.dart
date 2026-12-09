import 'package:core_models/core_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

const Instance rtInstance = Instance(
  id: 'inst_rtorrent',
  name: 'homeserver',
  kind: ServiceKind.rtorrent,
  localUrl: 'http://rtorrent.example.com',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuthApiKey(apiKey: 'dummy'),
);

/// Overrides that feed the screen fixed data instead of a server.
List<Override> rtOverrides({
  List<RtorrentTorrent> torrents = const <RtorrentTorrent>[],
  RtorrentGlobal global = const RtorrentGlobal(),
}) =>
    <Override>[
      rtorrentRawTorrentsProvider(rtInstance)
          .overrideWith((Ref ref) async => torrents),
      rtorrentGlobalProvider(rtInstance).overrideWith((Ref ref) async => global),
    ];

/// Pumps [child] in a themed app at a phone size, returning the container so a
/// test can read providers.
Future<ProviderContainer> pumpRt(
  WidgetTester tester,
  Widget child, {
  List<Override> overrides = const <Override>[],
  Size size = const Size(412, 915),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size * tester.view.devicePixelRatio;
  addTearDown(tester.view.reset);
  final ProviderContainer container = ProviderContainer(overrides: overrides);
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData(colorSchemeSeed: Colors.blue, brightness: Brightness.dark),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: child,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return container;
}
