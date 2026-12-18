import 'dart:io';
import 'dart:ui';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:workmanager/workmanager.dart';

import '../client_certificate.dart';
import '../proxy.dart';
import 'home_widget_host.dart';
import 'home_widget_sync.dart';
import 'widget_source_store.dart';

/// The background job's name with WorkManager.
const String upcomingWidgetTask = 'upcoming-widget';

/// WorkManager's entry point: refreshes the home-screen widgets.
@pragma('vm:entry-point')
void homeWidgetCallbackDispatcher() {
  Workmanager().executeTask((String task, Map<String, dynamic>? input) async {
    await refreshHomeWidgetsInBackground();
    return true;
  });
}

/// Called when the widget's refresh button is tapped.
@pragma('vm:entry-point')
Future<void> homeWidgetInteractivity(Uri? uri) async {
  if (uri?.host == 'refresh') {
    await refreshHomeWidgetsInBackground();
  }
}

/// Refreshes the Upcoming widget outside the app.
///
/// Runs in its own isolate, possibly while the app is open, so it never
/// opens the app's Hive boxes: the services come from the copy the app saved
/// for it, and their secrets from secure storage.
Future<void> refreshHomeWidgetsInBackground() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  HttpOverrides.global = AtriumHttpOverrides();

  final Directory dir = await homeWidgetDirectory();
  final Profile? profile =
      await WidgetSourceStore(dir, ProfileSecrets(AtriumSecureStorage())).read();
  // No readable copy: keep what the widget shows. The app rewrites the copy,
  // and the widget's state, whenever the profile changes.
  if (profile == null) return;
  final List<Instance> instances = profile.instances;
  await prepareBackgroundTls(
    instances,
    ClientCertificateStore(AtriumSecureStorage()),
    proxyStore: ProxyStore(AtriumSecureStorage()),
  );

  final ConnectionResolver resolver =
      ConnectionResolver(connectivity: Connectivity());
  await resolver.start();
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      activeInstancesProvider.overrideWithValue(instances),
      globalHeadersProvider.overrideWith(
        (Ref ref) => profile.globalHeaders,
      ),
      connectionResolverProvider.overrideWithValue(resolver),
    ],
  );
  try {
    await refreshUpcomingWidget(
      container,
      dir: dir,
      host: HomeWidgetHost(),
      profileId: profile.id,
    );
  } finally {
    container.dispose();
    await resolver.dispose();
  }
}

/// Sets up TLS and the proxy for the background job the way the app does
/// at start: self-signed trust, the client certificate and the hosts of the
/// instances that opted in, and the proxy and the addresses routed through
/// it. A storage failure means no certificate rather than a failed
/// refresh, and a proxy that can't be read fails its services closed.
Future<void> prepareBackgroundTls(
  List<Instance> instances,
  ClientCertificateStore store, {
  required ProxyStore proxyStore,
}) async {
  SelfSignedCertTrust.update(instances);
  ClientCertificateTrust.set(await loadClientCertificate(store));
  ClientCertificateTrust.updateHosts(instances);
  await applySavedProxy(proxyStore);
  ProxyRouting.updateRoutes(instances);
}
