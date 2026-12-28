import 'package:atrium/src/home_widget/upcoming_load.dart';
import 'package:atrium/src/home_widget/upcoming_widget_refresher.dart';
import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_sonarr/service_sonarr.dart';

void main() {
  test('an unconfigured silo entry is not an attempted source', () async {
    // The outage case the aggregate loader must not mask: the profile
    // carries a real calendar source that is down and a Silo entry whose
    // secret was not restored. The unconfigured entry answers an empty
    // list without a fetch and can never fail, so counting it would keep
    // the total above the failures and the widget would publish an empty
    // list over its last-known rows instead of keeping them marked stale.
    final Instance sonarr = Instance(
      id: 'sonarr-1',
      name: 'Sonarr',
      kind: ServiceKind.sonarr,
      localUrl: 'http://sonarr.test',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: const InstanceAuth.apiKey(apiKey: 'k'),
    );
    final Instance silo = Instance(
      id: 'silo-1',
      name: 'Silo',
      kind: ServiceKind.silo,
      localUrl: 'http://silo.test',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: const InstanceAuth.apiKey(apiKey: ''),
    );
    final ProviderContainer container = ProviderContainer(
      // No retry: the thrown answer is the state under test, and riverpod's
      // default retry timer would outlive the container.
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        activeInstancesProvider.overrideWithValue(<Instance>[sonarr, silo]),
        sonarrApiProvider(sonarr)
            .overrideWith((_) async => throw StateError('outage')),
      ],
    );
    addTearDown(container.dispose);

    final UpcomingLoadResult result = await loadUpcoming(
      container,
      now: DateTime(2026, 12, 15),
    );

    // The one real source failed; the unconfigured Silo was never
    // attempted, so the outage is total.
    expect(result.failedInstances, 1);
    expect(result.totalInstances, 1);
    expect(result.hasServices, isTrue);
    expect(result.events, isEmpty);
  });
}
