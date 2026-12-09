import 'package:core_models/core_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

const Instance _instance = Instance(
  id: 'inst_rtorrent',
  name: 'rTorrent',
  kind: ServiceKind.rtorrent,
  localUrl: 'http://rtorrent.example.com',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuthApiKey(apiKey: 'dummy'),
);

void main() {
  test('append keeps newest 30', () {
    List<RtorrentSpeedSample> history = <RtorrentSpeedSample>[];
    for (int i = 0; i < rtorrentSpeedHistoryLength + 5; i++) {
      history = appendRtorrentSpeed(history, RtorrentSpeedSample(down: i, up: 0));
    }
    expect(rtorrentSpeedHistoryLength, 30);
    expect(history, hasLength(30));
    expect(history.first.down, 5);
    expect(history.last.down, 34);
  });

  test('adds a point per new answer', () async {
    int call = 0;
    final List<int> downs = <int>[10, 20, 30];
    final ProviderContainer container = ProviderContainer(
      overrides: [
        rtorrentGlobalProvider(_instance).overrideWith(
          (Ref ref) async => RtorrentGlobal(downRate: downs[call++], upRate: 1),
        ),
      ],
    );
    addTearDown(container.dispose);
    final ProviderSubscription<List<RtorrentSpeedSample>> sub = container
        .listen(rtorrentSpeedHistoryProvider(_instance), (_, __) {});
    addTearDown(sub.close);

    await container.read(rtorrentGlobalProvider(_instance).future);
    container.invalidate(rtorrentGlobalProvider(_instance));
    await container.read(rtorrentGlobalProvider(_instance).future);
    container.invalidate(rtorrentGlobalProvider(_instance));
    await container.read(rtorrentGlobalProvider(_instance).future);

    expect(sub.read().map((RtorrentSpeedSample s) => s.down), <int>[10, 20, 30]);
  });

  test('a failed poll adds no point', () async {
    bool fail = false;
    final ProviderContainer container = ProviderContainer(
      overrides: [
        rtorrentGlobalProvider(_instance).overrideWith((Ref ref) async {
          if (fail) throw StateError('down');
          return const RtorrentGlobal(downRate: 5);
        }),
      ],
    );
    addTearDown(container.dispose);
    final ProviderSubscription<List<RtorrentSpeedSample>> sub = container
        .listen(rtorrentSpeedHistoryProvider(_instance), (_, __) {});
    addTearDown(sub.close);
    await container.read(rtorrentGlobalProvider(_instance).future);

    fail = true;
    container.invalidate(rtorrentGlobalProvider(_instance));
    await expectLater(
      container.read(rtorrentGlobalProvider(_instance).future),
      throwsStateError,
    );
    expect(sub.read(), hasLength(1));
  });
}
