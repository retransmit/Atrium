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
    final HttpClient client = AtriumHttpOverrides().createHttpClient(null)
      ..connectionTimeout = timeout;
    try {
      final HttpClientRequest request =
          await client.getUrl(url).timeout(timeout);
      final HttpClientResponse response = await request.close().timeout(timeout);
      await response.drain<void>();
      if (response.statusCode == HttpStatus.proxyAuthenticationRequired) {
        return 'The proxy refused the username or password';
      }
      return 'Reached ${target.name} through the proxy';
    } on Socks5Exception catch (e) {
      return e.message;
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

/// Loads the saved proxy at startup. Any storage failure means no proxy
/// rather than a failed launch.
Future<ProxySettings?> loadProxySettings(ProxyStore store) async {
  try {
    return await store.load();
  } on Object {
    return null;
  }
}
