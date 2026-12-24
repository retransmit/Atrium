import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_storage/core_storage.dart';
import 'package:core_subtitles/core_subtitles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:home_widget/home_widget.dart';
import 'package:service_bazarr/service_bazarr.dart';
import 'package:workmanager/workmanager.dart';

import 'arr_targets.dart';
import 'client_certificate.dart';
import 'connection_cache_store.dart';
import 'home_widget/home_widget_background.dart';
import 'preferences.dart';
import 'proxy.dart';

/// Initializes storage and networking, then returns the Riverpod overrides the
/// root [ProviderScope] needs. Call once from `main()` before `runApp`.
Future<List<Override>> bootstrap() async {
  HttpOverrides.global = AtriumHttpOverrides();
  await initAtriumHive();
  final List<Box<String>> boxes = await Future.wait(<Future<Box<String>>>[
    Hive.openBox<String>(AtriumBoxes.settings),
    Hive.openBox<String>(AtriumBoxes.profiles),
    Hive.openBox<String>(AtriumBoxes.connectionCache),
  ]);
  final Box<String> settingsBox = boxes[0];
  final Box<String> profilesBox = boxes[1];
  final Box<String> connectionCacheBox = boxes[2];

  final AtriumSecureStorage secrets = AtriumSecureStorage();
  ClientCertificateTrust.set(
    await loadClientCertificate(ClientCertificateStore(secrets)),
  );
  await applySavedProxy(ProxyStore(secrets));
  final ProfileRepository repo = ProfileRepository(
    profilesBox: profilesBox,
    settingsBox: settingsBox,
    secrets: secrets,
  );

  final ConnectionResolver resolver = ConnectionResolver(
    connectivity: Connectivity(),
    cacheStore: HiveConnectionCacheStore(connectionCacheBox),
  );
  await resolver.start();
  unawaited(_startHomeWidgets());

  return <Override>[
    settingsBoxProvider.overrideWithValue(settingsBox),
    profileRepositoryProvider.overrideWithValue(repo),
    connectionResolverProvider.overrideWithValue(resolver),
    // Radarr and Sonarr pages show subtitles from a linked Bazarr through
    // this bridge; the packages themselves can't import service_bazarr.
    subtitlesBridgeProvider.overrideWithValue(const BazarrSubtitlesBridge()),
    // Bazarr's Library and History open Radarr and Sonarr pages through this.
    bazarrArrTargetsProvider.overrideWithValue(const AppArrTargets()),
  ];
}

/// Schedules the home-screen widgets' background refresh and wires their
/// refresh button. A failure here never holds up the app.
Future<void> _startHomeWidgets() async {
  if (!Platform.isAndroid) {
    return;
  }
  try {
    await Workmanager().initialize(homeWidgetCallbackDispatcher);
    await Workmanager().registerPeriodicTask(
      upcomingWidgetTask,
      upcomingWidgetTask,
      frequency: const Duration(minutes: 30),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
    await HomeWidget.registerInteractivityCallback(homeWidgetInteractivity);
  } catch (_) {
    // Without it the widget still refreshes whenever the app opens.
  }
}
