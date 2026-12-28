import 'package:core_models/core_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'silo_client.dart';
import 'silo_models.dart';

/// The Silo API key carried on this instance's auth, or empty when the
/// instance has none.
///
/// One key serves both surfaces: it acts as the Jellyfin-compatible token
/// on the instance's media address, and as the Bearer key of Silo's own
/// API.
String siloApiKey(Instance instance) {
  final InstanceAuth auth = instance.auth;
  // Trimmed so a whitespace-only key - an imported profile can carry one -
  // counts as absent here too.
  if (auth is InstanceAuthApiKey) return auth.apiKey.trim();
  return '';
}

/// The address Silo's native API answers on for this instance: the
/// dedicated field when one is set, else the instance's own address -
/// Silo serves the native API beside its web UI, so the address a user
/// types is normally the API's address too.
String siloNativeUrl(Instance instance) {
  final String dedicated = instance.siloApiUrl.trim();
  if (dedicated.isNotEmpty) return dedicated;
  final String local = instance.localUrl.trim();
  if (local.isNotEmpty) return local;
  return instance.externalUrl.trim();
}

/// Whether this instance has a Silo request surface to show: a key to
/// authenticate with and an address to reach the API at. The profile
/// resolves itself from the key when the instance does not name one, so
/// an instance missing either of the two contributes no rows instead of
/// erroring.
bool siloRequestsConfigured(Instance instance) =>
    siloApiKey(instance).isNotEmpty && siloNativeUrl(instance).isNotEmpty;

/// Whether this instance has a Silo request surface to show.
final siloRequestsConfiguredProvider =
    Provider.family<bool, Instance>((Ref ref, Instance instance) {
  return siloRequestsConfigured(instance);
});

/// The Silo native-API client for one instance.
final siloClientProvider =
    Provider.family<SiloClient, Instance>((Ref ref, Instance instance) {
  final String key = siloApiKey(instance);
  return SiloClient(
    baseUrl: siloNativeUrl(instance),
    apiKey: key,
    profileId: instance.siloProfileId,
  );
});

/// One page of the instance's request list. [args] carries the instance
/// and a filter slot kept for symmetry with the other request sources -
/// Silo's list is not filtered client-side.
final siloRequestsProvider =
    FutureProvider.family<SiloRequestPage, (Instance, String)>(
        (Ref ref, (Instance, String) args) async {
  final (Instance instance, String _) = args;
  final SiloClient client = ref.watch(siloClientProvider(instance));
  return client.requests();
});

/// One page of the catalog search behind the request flow: the titles a
/// query matches, each carrying the server's verdict on whether the
/// viewer may request it now. The search's requestable section filters on
/// that verdict alone - it already accounts for library presence and
/// active requests.
final siloRequestSearchProvider =
    FutureProvider.family<SiloRequestSearchPage, (Instance, String)>(
        (Ref ref, (Instance, String) args) async {
  final (Instance instance, String query) = args;
  final SiloClient client = ref.watch(siloClientProvider(instance));
  return client.requestSearch(query);
});
