import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_bazarr/src/bazarr_api.dart';
import 'package:service_bazarr/src/bazarr_providers.dart';
import 'package:service_bazarr/src/models/bazarr_models.dart';

import 'subtitle_test_support.dart';

/// Language profiles and languages are kept once loaded, but a failed load
/// must not stick: Bazarr being down once shouldn't need an app restart.
void main() {
  late _ListsApi api;
  late ProviderContainer container;

  setUp(() {
    api = _ListsApi();
    container = ProviderContainer(
      retry: (int _, Object __) => null,
      overrides: <Override>[
        bazarrApiProvider.overrideWith((Ref ref, Instance _) async => api),
      ],
    );
    addTearDown(container.dispose);
  });

  /// Listens to [provider] until it settles, then stops listening.
  Future<void> loadOnce<T>(
    ProviderListenable<AsyncValue<T>> provider,
    Future<T> Function() future,
  ) async {
    final ProviderSubscription<AsyncValue<T>> sub =
        container.listen(provider, (_, __) {});
    try {
      await future();
    } on Object {
      // The failure is what some tests are after.
    }
    sub.close();
    await Future<void>.delayed(Duration.zero);
  }

  test('profiles: a failure is dropped, a success is kept', () async {
    final provider = bazarrProfilesProvider(bazarr);
    await loadOnce(provider, () => container.read(provider.future));
    expect(api.profileLoads, 1);

    api.fail = false;
    await loadOnce(provider, () => container.read(provider.future));
    expect(api.profileLoads, 2, reason: 'the failure was not kept');

    await loadOnce(provider, () => container.read(provider.future));
    expect(api.profileLoads, 2, reason: 'the profiles were kept');
    expect(container.read(provider).value, profilesFixture);
  });

  test('languages: a failure is dropped, a success is kept', () async {
    final provider = bazarrLanguagesProvider(bazarr);
    await loadOnce(provider, () => container.read(provider.future));
    expect(api.languageLoads, 1);

    api.fail = false;
    await loadOnce(provider, () => container.read(provider.future));
    expect(api.languageLoads, 2, reason: 'the failure was not kept');

    await loadOnce(provider, () => container.read(provider.future));
    expect(api.languageLoads, 2, reason: 'the languages were kept');
  });

  test('reloadFailedBazarrLists reloads only what failed', () async {
    final provider = bazarrProfilesProvider(bazarr);
    // A page still showing the failure keeps it from being dropped.
    container.listen(provider, (_, __) {});
    await expectLater(container.read(provider.future), throwsStateError);
    expect(api.profileLoads, 1);

    api.fail = false;
    reloadFailedBazarrLists(container, bazarr);
    expect(await container.read(provider.future), profilesFixture);
    expect(api.profileLoads, 2);

    reloadFailedBazarrLists(container, bazarr);
    await container.read(provider.future);
    expect(api.profileLoads, 2, reason: 'nothing failed this time');
  });
}

class _ListsApi extends BazarrApi {
  _ListsApi() : super(Dio());

  bool fail = true;
  int profileLoads = 0;
  int languageLoads = 0;

  @override
  Future<List<BazarrLanguageProfile>> getProfiles() async {
    profileLoads++;
    if (fail) throw StateError('offline');
    return profilesFixture;
  }

  @override
  Future<List<BazarrLanguage>> getLanguages() async {
    languageLoads++;
    if (fail) throw StateError('offline');
    // The provider sorts the list in place, as Bazarr's JSON gives one.
    return List<BazarrLanguage>.of(languagesFixture);
  }
}
