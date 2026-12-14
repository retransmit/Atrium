import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'home_widget_host.dart';
import 'upcoming_load.dart';
import 'upcoming_widget_refresher.dart';
import 'widget_source_store.dart';

final Provider<UpcomingWidgetHost> homeWidgetHostProvider =
    Provider<UpcomingWidgetHost>((Ref ref) => HomeWidgetHost());

final Provider<Future<Directory>> homeWidgetDirProvider =
    Provider<Future<Directory>>((Ref ref) => homeWidgetDirectory());

final Provider<ProfileSecrets> homeWidgetSecretsProvider =
    Provider<ProfileSecrets>((Ref ref) => ProfileSecrets(AtriumSecureStorage()));

/// Fetches the next 7 days with [container]'s providers and saves them for
/// the Upcoming widget.
Future<void> refreshUpcomingWidget(
  ProviderContainer container, {
  required Directory dir,
  required UpcomingWidgetHost host,
  String? profileId,
}) =>
    UpcomingWidgetRefresher(
      imageDir: Directory('${dir.path}/upcoming'),
      host: host,
      fetchImage: upcomingImageFetch(container),
    ).refresh(() => loadUpcoming(container), profileId: profileId);

/// Keeps the home-screen widgets in step with the active profile: saves the
/// services for the background job and refreshes the Upcoming widget when
/// the app starts and whenever the profile or its services change.
final Provider<void> homeWidgetSyncProvider = Provider<void>((Ref ref) {
  String? last;
  Future<void> running = Future<void>.value();

  Future<void> sync(Profile? profile) async {
    // The whole profile, secrets included: fixing only a wrong API key must
    // refresh too. Held in memory only, like the profile itself.
    final String key = profile == null ? '' : jsonEncode(profile.toJson());
    if (key == last) {
      return;
    }
    last = key;
    try {
      final Directory dir = await ref.read(homeWidgetDirProvider);
      await WidgetSourceStore(dir, ref.read(homeWidgetSecretsProvider))
          .write(profile);
      await refreshUpcomingWidget(
        ref.container,
        dir: dir,
        host: ref.read(homeWidgetHostProvider),
        profileId: profile?.id,
      );
    } catch (_) {
      // The widget keeps its last list; the app carries on. The same profile
      // tries again next time instead of being skipped as already synced.
      last = null;
    }
  }

  ref.listen<Profile?>(
    activeProfileProvider,
    (_, Profile? next) {
      // Profiles are still loading: the real one arrives in a moment, and
      // writing "no services" now would blank the widget on every launch.
      if (ref.read(profileListProvider).isLoading) {
        return;
      }
      running = running.then((_) => sync(next));
    },
    fireImmediately: true,
  );
});
