import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:service_sonarr/service_sonarr.dart';

import '../screens/calendar_groups.dart';
import '../screens/calendar_screen.dart';

/// What the Upcoming home-screen widget has to show.
/// What the widget shows: rows, an empty week, no services set up, or no
/// server answered (and there was nothing from this profile to keep).
enum UpcomingSnapshotState { ok, empty, noServices, unreachable }

/// One row of the Upcoming home-screen widget: a series' episodes on one day,
/// or one movie or album.
///
/// Holds only what the widget draws and where a tap goes. The artwork URLs
/// are kept for the refresher to download, and never written out: the widget
/// reads the saved files instead.
class UpcomingRow {
  UpcomingRow({
    required this.key,
    required this.day,
    required this.title,
    required this.subtitle,
    required this.more,
    required this.airTime,
    required this.downloaded,
    required this.link,
    required this.tag,
    this.posterUrl,
    this.posterFile,
  });

  factory UpcomingRow.fromJson(Map<String, Object?> json) => UpcomingRow(
        key: json['key']! as String,
        day: json['day']! as String,
        title: json['title']! as String,
        subtitle: json['subtitle']! as String,
        more: json['more']! as int,
        airTime: json['airTime'] as String?,
        downloaded: json['downloaded']! as bool,
        link: json['link']! as String,
        tag: json['tag'] as String? ?? '',
        posterFile: json['posterFile'] as String?,
      );

  /// Stable across refreshes, so a row keeps its saved artwork.
  final String key;

  /// The local calendar day, `yyyy-MM-dd`. The widget works out "Today" when
  /// it draws, so a list saved before midnight is still labelled right after.
  final String day;
  final String title;
  final String subtitle;

  /// How many more episodes the row stands for.
  final int more;

  /// The air time for episodes; movies and albums have none.
  final String? airTime;
  final bool downloaded;

  /// The `atrium://` link a tap opens.
  final String link;

  /// The short label beside the day: "S2E4", "S2E4-E6", "Movie", "EP".
  final String tag;
  final String? posterUrl;
  String? posterFile;

  Map<String, Object?> toJson() => <String, Object?>{
        'key': key,
        'day': day,
        'title': title,
        'subtitle': subtitle,
        'more': more,
        'airTime': airTime,
        'downloaded': downloaded,
        'link': link,
        'tag': tag,
        'posterFile': posterFile,
      };
}

/// Everything the Upcoming home-screen widget draws, as saved for it.
class UpcomingSnapshot {
  UpcomingSnapshot({
    required this.state,
    required this.updatedAt,
    required this.rows,
    this.lastAttemptFailed = false,
    this.profileId,
  });

  final UpcomingSnapshotState state;

  /// The profile the rows came from, so a failed refresh after a profile
  /// switch never keeps another profile's rows.
  final String? profileId;

  /// When the rows were last fetched successfully.
  final DateTime updatedAt;

  /// The latest refresh reached no server, so the rows may be out of date.
  final bool lastAttemptFailed;
  final List<UpcomingRow> rows;

  UpcomingSnapshot copyWith({bool? lastAttemptFailed, String? profileId}) =>
      UpcomingSnapshot(
        state: state,
        updatedAt: updatedAt,
        rows: rows,
        lastAttemptFailed: lastAttemptFailed ?? this.lastAttemptFailed,
        profileId: profileId ?? this.profileId,
      );

  String toJsonString() => jsonEncode(<String, Object?>{
        'state': state.name,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
        'lastAttemptFailed': lastAttemptFailed,
        'profileId': profileId,
        'rows': rows.map((UpcomingRow r) => r.toJson()).toList(),
      });

  /// The saved snapshot, or null when [json] is not one.
  static UpcomingSnapshot? fromJsonString(String json) {
    try {
      final Map<String, Object?> map = jsonDecode(json) as Map<String, Object?>;
      return UpcomingSnapshot(
        state: UpcomingSnapshotState.values.byName(map['state']! as String),
        updatedAt:
            DateTime.fromMillisecondsSinceEpoch(map['updatedAt']! as int),
        lastAttemptFailed: map['lastAttemptFailed']! as bool,
        profileId: map['profileId'] as String?,
        rows: (map['rows']! as List<Object?>)
            .map(
                (Object? r) => UpcomingRow.fromJson(r! as Map<String, Object?>))
            .toList(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// The `atrium://` link that opens [e] in Atrium. Albums have no link of
/// their own, so they open the service they came from.
String upcomingRowLink(CalendarEvent e) {
  final Map<String, String> instance = <String, String>{
    'instance': e.instance.name,
  };
  final Uri uri = switch (e) {
    SonarrCalendarEvent() => Uri(
        scheme: 'atrium',
        host: 'sonarr',
        path: '/series',
        queryParameters: <String, String>{
          'id': '${e.episode.seriesId}',
          ...instance,
        },
      ),
    RadarrCalendarEvent() => Uri(
        scheme: 'atrium',
        host: 'radarr',
        path: '/movie',
        queryParameters: <String, String>{'id': '${e.movie.id}', ...instance},
      ),
    LidarrCalendarEvent() =>
      Uri(scheme: 'atrium', host: 'lidarr', queryParameters: instance),
    NavidromeCalendarEvent() =>
      Uri(scheme: 'atrium', host: 'navidrome', queryParameters: instance),
  };
  return uri.toString();
}

/// The next 7 days of [events] as the Upcoming widget shows them: the same
/// window and the same rows as the dashboard's Upcoming card.
UpcomingSnapshot buildUpcomingSnapshot(
  Iterable<CalendarEvent> events, {
  required DateTime now,
  required bool hasServices,
}) {
  final DateTime start = DateTime(now.year, now.month, now.day);
  final DateTime end = start.add(const Duration(days: 8));
  final List<CalendarEvent> upcoming = events.where((CalendarEvent e) {
    final DateTime d = e.date.toLocal();
    return !d.isBefore(start) && d.isBefore(end);
  }).toList()
    ..sort((CalendarEvent a, CalendarEvent b) => a.date.compareTo(b.date));

  final DateFormat dayFormat = DateFormat('yyyy-MM-dd');
  final List<UpcomingRow> rows = <UpcomingRow>[
    for (final CalendarGroup g in groupCalendarEvents(upcoming))
      UpcomingRow(
        key: g.id.toString(),
        day: dayFormat.format(g.date.toLocal()),
        title: g.first.primaryTitle,
        subtitle: g.first.subtitle,
        more: g.more,
        airTime: g.first is SonarrCalendarEvent
            ? DateFormat.jm().format(g.date.toLocal())
            : null,
        downloaded: g.allHaveFiles,
        link: upcomingRowLink(g.first),
        tag: upcomingRowTag(g.events),
        posterUrl: g.first.posterUrl,
      ),
  ];

  return UpcomingSnapshot(
    state: rows.isNotEmpty
        ? UpcomingSnapshotState.ok
        : hasServices
            ? UpcomingSnapshotState.empty
            : UpcomingSnapshotState.noServices,
    updatedAt: now,
    rows: rows,
  );
}

/// The short label for a row's [events]: the episode or range for a series,
/// the kind for a movie or album.
String upcomingRowTag(List<CalendarEvent> events) {
  final CalendarEvent first = events.first;
  if (first is SonarrCalendarEvent) {
    final List<SonarrCalendarEvent> eps = events
        .whereType<SonarrCalendarEvent>()
        .toList()
      ..sort((SonarrCalendarEvent a, SonarrCalendarEvent b) {
        final int s = a.episode.seasonNumber.compareTo(b.episode.seasonNumber);
        return s != 0
            ? s
            : a.episode.episodeNumber.compareTo(b.episode.episodeNumber);
      });
    final SonarrEpisode lo = eps.first.episode;
    final SonarrEpisode hi = eps.last.episode;
    final String start = 'S${lo.seasonNumber}E${lo.episodeNumber}';
    // A range only when the episodes are one season and consecutive, so
    // E4 and E6 never read as if E5 were included.
    final int distinct = eps
        .map((SonarrCalendarEvent e) =>
            (e.episode.seasonNumber, e.episode.episodeNumber))
        .toSet()
        .length;
    if (distinct == 1) return start;
    if (lo.seasonNumber == hi.seasonNumber &&
        hi.episodeNumber - lo.episodeNumber == distinct - 1) {
      return '$start-E${hi.episodeNumber}';
    }
    return '$start +${distinct - 1}';
  }
  if (first is LidarrCalendarEvent) return first.album.albumType ?? 'Album';
  if (first is NavidromeCalendarEvent) {
    return first.release.albumType ?? 'Album';
  }
  return 'Movie';
}
