import 'dart:async';
import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where the proxy settings are kept. Overridden in tests.
final Provider<ProxyStore> proxyStoreProvider = Provider<ProxyStore>(
  (Ref ref) => ProxyStore(AtriumSecureStorage()),
);

/// The proxy that opted-in instances send their external URL through, or
/// null.
///
/// Mirrors [ProxyRouting], which the networking code reads, and rebuilds the
/// clients when it changes so instances pick it up at once.
final NotifierProvider<ProxyController, ProxySettings?> proxySettingsProvider =
    NotifierProvider<ProxyController, ProxySettings?>(ProxyController.new);

const String _refused = 'The proxy refused the username or password';

class ProxyController extends Notifier<ProxySettings?> {
  @override
  ProxySettings? build() => ProxyRouting.current;

  Future<void> save(ProxySettings settings) async {
    await ref.read(proxyStoreProvider).save(settings);
    _apply(settings);
  }

  Future<void> remove() async {
    await ref.read(proxyStoreProvider).remove();
    _apply(null);
  }

  void _apply(ProxySettings? settings) {
    ProxyRouting.set(settings);
    state = settings;
    // Clients fix the proxy in when built, so rebuild them.
    ref.read(proxyRevisionProvider.notifier).state++;
  }

  /// Opens the first opted-in instance's external URL through the saved
  /// proxy and says what happened, in a sentence for the settings screen.
  Future<String> test(
    List<Instance> instances, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final ProxySettings? proxy = state;
    if (proxy == null) return 'Save the proxy first';
    final Instance? target = instances
        .where((Instance i) => i.useProxy && i.externalUrl.trim().isNotEmpty)
        .firstOrNull;
    if (target == null) return 'No service uses the proxy yet';
    final Uri? url = Uri.tryParse(target.externalUrl.trim());
    if (url == null || url.host.isEmpty) {
      return "${target.name}'s external URL is not a valid address";
    }
    // Built like the service's own client, so its self-signed and client
    // certificate settings apply.
    final HttpClient client = buildTlsHttpClient(
      allowSelfSigned: target.allowSelfSignedCerts,
      presentClientCertificate: target.useClientCertificate,
    )..connectionTimeout = timeout;
    try {
      final HttpClientRequest request =
          await client.getUrl(url).timeout(timeout);
      final HttpClientResponse response = await request.close().timeout(timeout);
      // The status is all the test needs. Closing the client below drops
      // the body, so a body that stalls can't hold the screen.
      final int status = response.statusCode;
      if (status == HttpStatus.proxyAuthenticationRequired) {
        return _refused;
      }
      if (status >= 500) {
        return 'Got HTTP $status through the proxy. ${target.name} may be '
            'down.';
      }
      return 'Reached ${target.name} through the proxy';
    } on Socks5Exception catch (e) {
      return e.message;
    } on HttpException catch (e) {
      // dart:io reports a refused CONNECT (https through an HTTP proxy) as
      // an exception rather than a response.
      if (e.message.contains('407')) return _refused;
      return 'Could not reach ${target.name} through the proxy';
    } on HandshakeException {
      return 'Reached ${target.name} through the proxy, but its certificate '
          'was refused. Check its certificate settings.';
    } on TimeoutException {
      return 'No answer in time';
    } on SocketException {
      return 'Could not connect to the proxy at ${proxy.host}:${proxy.port}';
    } on Object {
      return 'Could not reach ${target.name} through the proxy';
    } finally {
      client.close(force: true);
    }
  }
}

/// Loads the saved proxy into [ProxyRouting] at startup and in the widget's
/// background job. A proxy that can't be read (secure storage failed, or a
/// damaged entry) is marked unavailable, so services that opted in fail
/// instead of quietly connecting directly.
Future<void> applySavedProxy(ProxyStore store) async {
  try {
    ProxyRouting.set(await store.load());
  } on Object {
    ProxyRouting.markUnavailable();
  }
}

/// Records which instances' external URLs go through the proxy, and calls
/// [onChanged] when that changes, so the caller can rebuild clients: dart:io
/// would otherwise reuse an idle connection made under the old routing.
void syncProxyRoutes(
  Iterable<Instance> instances, {
  required void Function() onChanged,
}) {
  final int before = ProxyRouting.revision;
  ProxyRouting.updateRoutes(instances);
  if (ProxyRouting.revision != before) onChanged();
}
