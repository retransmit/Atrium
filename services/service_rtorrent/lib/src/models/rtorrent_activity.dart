import 'package:flutter/foundation.dart';

import 'rtorrent_torrent.dart';

/// What happened to a torrent. rTorrent keeps no log, so these come from the
/// times it stores on each torrent.
enum RtorrentActivityKind { finished, added }

@immutable
class RtorrentActivityEvent {
  const RtorrentActivityEvent({
    required this.kind,
    required this.hash,
    required this.name,
    required this.at,
  });

  final RtorrentActivityKind kind;
  final String hash;
  final String name;

  /// Epoch seconds.
  final int at;
}

/// The Activity tab's content: torrents in error, then a timeline.
@immutable
class RtorrentActivity {
  const RtorrentActivity({
    this.errors = const <RtorrentTorrent>[],
    this.events = const <RtorrentActivityEvent>[],
    this.hasTimes = false,
  });

  final List<RtorrentTorrent> errors;
  final List<RtorrentActivityEvent> events;

  /// False when this rTorrent reports neither time, so an empty timeline
  /// means "not known", not "nothing happened".
  final bool hasTimes;
}

/// Builds the activity from the torrent list and each torrent's finish and
/// add times (0 for unknown): errors by name, then events newest first, at
/// most [max] of them.
RtorrentActivity buildRtorrentActivity(
  List<RtorrentTorrent> all,
  Map<String, ({int finished, int added})> times, {
  required bool hasTimes,
  int max = 50,
}) {
  final List<RtorrentTorrent> errors = <RtorrentTorrent>[
    for (final RtorrentTorrent t in all)
      if (t.hasError) t,
  ]..sort(
      (RtorrentTorrent a, RtorrentTorrent b) =>
          a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
  final List<RtorrentActivityEvent> events = <RtorrentActivityEvent>[];
  for (final RtorrentTorrent t in all) {
    final ({int finished, int added})? time = times[t.hash];
    if (time == null) continue;
    if (time.finished > 0) {
      events.add(
        RtorrentActivityEvent(
          kind: RtorrentActivityKind.finished,
          hash: t.hash,
          name: t.name,
          at: time.finished,
        ),
      );
    }
    if (time.added > 0) {
      events.add(
        RtorrentActivityEvent(
          kind: RtorrentActivityKind.added,
          hash: t.hash,
          name: t.name,
          at: time.added,
        ),
      );
    }
  }
  events.sort((RtorrentActivityEvent a, RtorrentActivityEvent b) => b.at.compareTo(a.at));
  return RtorrentActivity(
    errors: errors,
    events: events.length > max ? events.sublist(0, max) : events,
    hasTimes: hasTimes,
  );
}
