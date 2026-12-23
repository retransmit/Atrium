import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'aurral_api.dart';
import 'models/aurral_models.dart';

/// The Aurral API key carried on this instance's auth, or empty when the
/// instance is plain Navidrome or its owner has not pasted a key.
///
/// The key rides on [InstanceAuthUserPass] (the Subsonic u/p pair Aurral also
/// accepts) because secure storage already persists the whole auth object; an
/// empty string means "no Aurral surface here".
String aurralApiKey(Instance instance) {
  final InstanceAuth auth = instance.auth;
  if (auth is InstanceAuthUserPass) return auth.apiKey;
  return '';
}

/// Whether this instance has an Aurral request surface to show. The Navidrome
/// home gates its Requests tab on this, so a plain Navidrome instance never
/// sees a tab that would only error.
final aurralRequestsConfiguredProvider =
    Provider.family<bool, Instance>((Ref ref, Instance instance) {
  return aurralApiKey(instance).isNotEmpty;
});

/// The Aurral private-API client for one instance. It rides the instance's
/// shared dio (base URL, proxy, TLS) like [navidromeClientProvider] does, but
/// authenticates with the `X-Api-Key` header per request instead of the
/// Subsonic u/p pair.
final aurralClientProvider = FutureProvider.family<AurralClient, Instance>(
    (Ref ref, Instance instance) async {
  final Dio dio = await ref.watch(instanceDioProvider(instance).future);
  return AurralClient(
    instance: instance,
    dio: dio,
    apiKey: aurralApiKey(instance),
  );
});

/// One page of the instance's Aurral request queue.
final aurralQueueProvider = FutureProvider.family<AurralQueuePage, Instance>(
    (Ref ref, Instance instance) async {
  final AurralClient client =
      await ref.watch(aurralClientProvider(instance).future);
  return client.requestsQueue();
});

/// The artists the user follows (monitors) on this instance.
final aurralFollowedArtistsProvider =
    FutureProvider.family<List<AurralArtist>, Instance>(
        (Ref ref, Instance instance) async {
  final AurralClient client =
      await ref.watch(aurralClientProvider(instance).future);
  return client.followedArtists();
});
