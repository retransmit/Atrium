import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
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
  // Rebuild when the client certificate or the proxy changes, like every
  // sibling self-built client: the dio caches its connection for the
  // client's lifetime, so a client built under the old transport would
  // otherwise keep routing and presenting under it.
  ref.watch(transportRevisionProvider);
  final String key = siloApiKey(instance);
  // The configured headers ride the native client exactly as they ride
  // the instance's media surface: the profile's globals with the
  // instance's own merged over them, the same merge every sibling
  // self-built client makes.
  final Map<String, String> customHeaders = mergeHeaders(
    ref.watch(globalHeadersProvider),
    instance.customHeaders,
  );
  return SiloClient(
    baseUrl: siloNativeUrl(instance),
    apiKey: key,
    profileId: instance.siloProfileId,
    allowSelfSigned: instance.allowSelfSignedCerts,
    presentClientCertificate: instance.useClientCertificate,
    customHeaders: customHeaders,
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

/// The native artwork route an item carries, resolved against the
/// instance's native address. The calendar's routes are pre-signed by the
/// server - an expiry and a signature, not credentials - so they load in
/// a plain image widget with none of our headers attached.
String? siloNativeArtworkUrl(Instance instance, String? path) {
  final String p = path?.trim() ?? '';
  if (p.isEmpty) return null;
  if (p.startsWith('http://') || p.startsWith('https://')) return p;
  final String base = siloNativeUrl(instance);
  if (base.isEmpty) return null;
  final String trimmed =
      base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  return '$trimmed${p.startsWith('/') ? p : '/$p'}';
}

/// One month of the instance's calendar: the episodes and movies Silo has
/// scheduled to land in the key's month. The third slot (the arr calendar
/// providers' monitored-only toggle) has no meaning here - the calendar is
/// the server's own curated window - and is kept only for symmetry. An
/// instance without a Silo surface contributes nothing instead of erroring.
final siloCalendarProvider = FutureProvider.autoDispose
    .family<List<SiloCalendarItem>, (Instance, DateTime, bool)>(
        (Ref ref, (Instance, DateTime, bool) key) async {
  final (Instance instance, DateTime month, bool _) = key;
  if (!siloRequestsConfigured(instance)) return const <SiloCalendarItem>[];
  final SiloClient client = ref.watch(siloClientProvider(instance));
  return client.calendar(
    DateTime(month.year, month.month),
    DateTime(month.year, month.month + 1, 0),
  );
});
