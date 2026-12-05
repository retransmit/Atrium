import 'package:core_models/core_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_glances/service_glances.dart';

GlancesStats _stats(double cpu, {int rx = 0}) => GlancesStats(
      cpu: GlancesCpu(
        physicalCores: 4,
        logicalCores: 8,
        totalUsage: cpu,
        packageTemp: 0,
        cores: const <GlancesCpuCore>[],
      ),
      memory: const GlancesMemory(percentage: 50, used: 1, total: 2),
      swap: const GlancesSwap(percentage: 0, used: 0, total: 0),
      network: <GlancesNetwork>[
        GlancesNetwork(interface: 'eth0', rxSpeed: rx, txSpeed: 0),
      ],
      disks: const <GlancesDisk>[],
      uptime: const GlancesUptime(
        days: 0,
        hours: 0,
        minutes: 0,
        seconds: 0,
        totalSeconds: 0,
      ),
    );

void main() {
  const Instance instance = Instance(
    id: 'inst_glances',
    name: 'Glances',
    kind: ServiceKind.glances,
    localUrl: 'http://glances.example.com',
    externalUrl: '',
    urlMode: UrlMode.auto,
    auth: InstanceAuthApiKey(apiKey: 'dummy'),
  );

  test('adds a point for each new answer from Glances', () async {
    int call = 0;
    final List<double> cpus = <double>[10, 20, 30];
    final ProviderContainer container = ProviderContainer(
      overrides: [
        glancesStatsProvider(instance)
            .overrideWith((Ref ref) async => _stats(cpus[call++], rx: call)),
      ],
    );
    addTearDown(container.dispose);
    final ProviderSubscription<List<GlancesSample>> sub =
        container.listen(glancesHistoryProvider(instance), (_, __) {});
    addTearDown(sub.close);

    await container.read(glancesStatsProvider(instance).future);
    expect(sub.read().map((GlancesSample s) => s.cpu), <double>[10]);

    container.invalidate(glancesStatsProvider(instance));
    await container.read(glancesStatsProvider(instance).future);
    container.invalidate(glancesStatsProvider(instance));
    await container.read(glancesStatsProvider(instance).future);

    expect(sub.read().map((GlancesSample s) => s.cpu), <double>[10, 20, 30]);
    expect(sub.read().map((GlancesSample s) => s.rx), <int>[1, 2, 3]);
  });

  test('a failed poll adds no point', () async {
    bool fail = false;
    final ProviderContainer container = ProviderContainer(
      overrides: [
        glancesStatsProvider(instance).overrideWith((Ref ref) async {
          if (fail) {
            throw StateError('down');
          }
          return _stats(10);
        }),
      ],
    );
    addTearDown(container.dispose);
    final ProviderSubscription<List<GlancesSample>> sub =
        container.listen(glancesHistoryProvider(instance), (_, __) {});
    addTearDown(sub.close);
    await container.read(glancesStatsProvider(instance).future);

    fail = true;
    container.invalidate(glancesStatsProvider(instance));
    await expectLater(
      container.read(glancesStatsProvider(instance).future),
      throwsStateError,
    );

    expect(sub.read(), hasLength(1));
  });
}
