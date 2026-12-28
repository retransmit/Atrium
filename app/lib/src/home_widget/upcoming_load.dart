import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_profile/core_profile.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:service_lidarr/service_lidarr.dart';
import 'package:service_radarr/service_radarr.dart';
import 'package:service_silo/service_silo.dart';
import 'package:service_sonarr/service_sonarr.dart';

import '../dashboard/widgets/upcoming_widget.dart' show upcomingWindowMonths;
import '../screens/calendar_screen.dart';
import 'upcoming_widget_refresher.dart';

/// The value of [provider] once it settles, kept alive while it loads.
///
/// The calendar providers dispose themselves when nothing listens, so a bare
/// read could drop one before it answers.
Future<T> _settle<T>(
  ProviderContainer container,
  ProviderListenable<Future<T>> provider,
) async {
  final ProviderSubscription<Future<T>> sub =
      container.listen<Future<T>>(provider, (_, __) {});
  try {
    return await sub.read();
  } finally {
    sub.close();
  }
}

/// The next 7 days from the active profile's Sonarr, Radarr, Lidarr and Silo,
/// with how many of them could not be reached.
///
/// Unlike the dashboard's calendar, a server that fails is counted rather
/// than skipped, so the widget can tell a quiet week from an outage.
Future<UpcomingLoadResult> loadUpcoming(
  ProviderContainer container, {
  DateTime? now,
}) async {
  final List<Instance> instances = container
      .read(activeInstancesProvider)
      .where((Instance i) =>
          i.kind == ServiceKind.sonarr ||
          i.kind == ServiceKind.radarr ||
          i.kind == ServiceKind.lidarr ||
          i.kind == ServiceKind.silo)
      .toList();
  // An unconfigured Silo entry is not a source that can be attempted: its
  // calendar answers an empty list without a fetch, so it can never fail.
  // Counting it would let a profile carrying one never register a full
  // outage (the refresher compares failures against the total). It still
  // counts toward hasServices; it is simply not an attempted source.
  final List<Instance> attemptable = instances
      .where((Instance i) =>
          i.kind != ServiceKind.silo || siloRequestsConfigured(i))
      .toList();
  final List<DateTime> months = upcomingWindowMonths(now ?? DateTime.now());

  final List<CalendarEvent> events = <CalendarEvent>[];
  int failed = 0;
  await Future.wait(attemptable.map((Instance instance) async {
    try {
      final List<CalendarEvent> found = <CalendarEvent>[];
      for (final DateTime month in months) {
        switch (instance.kind) {
          case ServiceKind.radarr:
            final RadarrApi api =
                await _settle(container, radarrApiProvider(instance).future);
            final List<RadarrMovie> movies = await _settle(container,
                radarrCalendarProvider((instance, month, false)).future);
            found.addAll(movies.map(
                (RadarrMovie m) => radarrCalendarEvent(api, instance, month, m)));
          case ServiceKind.sonarr:
            final SonarrApi api =
                await _settle(container, sonarrApiProvider(instance).future);
            final List<SonarrEpisode> episodes = await _settle(container,
                sonarrCalendarProvider((instance, month, false)).future);
            found.addAll(episodes
                .map((SonarrEpisode e) => sonarrCalendarEvent(api, instance, e)));
          case ServiceKind.lidarr:
            final List<AlbumResource> albums = await _settle(
                container, lidarrCalendarProvider((instance, month)).future);
            found.addAll(albums
                .map((AlbumResource a) => lidarrCalendarEvent(instance, a)));
          case ServiceKind.silo:
            final List<SiloCalendarItem> items = await _settle(container,
                siloCalendarProvider((instance, month, false)).future);
            found.addAll(items
                .map((SiloCalendarItem it) => siloCalendarEvent(instance, it)));
          default:
            break;
        }
      }
      events.addAll(found);
    } catch (_) {
      failed++;
    }
  }));

  return UpcomingLoadResult(
    events: events,
    hasServices: instances.isNotEmpty,
    failedInstances: failed,
    totalInstances: attemptable.length,
  );
}

/// Downloads artwork for the widget. Art on the instance itself goes through
/// its own client, with its auth and headers; art from anywhere else (TMDB,
/// TVDB, the covers Lidarr has not cached yet) goes out bare, so the key and
/// custom headers never leave the user's servers.
ImageFetch upcomingImageFetch(ProviderContainer container) {
  final Dio bare = upcomingBareDio();
  return (CalendarEvent event, String url) async {
    final Dio own =
        await _settle(container, instanceDioProvider(event.instance).future);
    return fetchUpcomingArtwork(url, own: own, bare: bare);
  };
}

/// A client with no headers or auth, for art from other hosts. Its timeouts
/// keep a server that never answers from holding up the whole refresh.
Dio upcomingBareDio() => Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
    ));

/// [url]'s bytes, through [own] when it is on [own]'s server (same scheme,
/// host and port) and through [bare] otherwise. Redirects are followed here
/// rather than by the client, so every hop is checked again: a redirect off
/// the server goes out bare. Null after too many hops.
Future<Uint8List?> fetchUpcomingArtwork(
  String url, {
  required Dio own,
  required Dio bare,
}) async {
  final Uri base = Uri.parse(own.options.baseUrl);
  Uri target = Uri.parse(url);
  for (int hop = 0; hop < 5; hop++) {
    final bool sameServer = target.scheme == base.scheme &&
        target.host.toLowerCase() == base.host.toLowerCase() &&
        target.port == base.port;
    final Response<List<int>> res =
        await (sameServer ? own : bare).getUri<List<int>>(
      target,
      options: Options(
        responseType: ResponseType.bytes,
        followRedirects: false,
        validateStatus: (int? s) => s != null && s < 400,
      ),
    );
    final int status = res.statusCode ?? 0;
    if (status >= 300 && status < 400) {
      final String? location = res.headers.value('location');
      if (location == null) return null;
      target = target.resolve(location);
      continue;
    }
    final List<int>? data = res.data;
    return data == null ? null : Uint8List.fromList(data);
  }
  return null;
}
