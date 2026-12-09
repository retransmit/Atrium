import 'package:flutter/foundation.dart';

/// When a torrent was added and last started, in epoch seconds.
///
/// Both come from commands only newer rTorrent builds have, so 0 means
/// "unknown" and is shown as a dash.
@immutable
class RtorrentTimes {
  const RtorrentTimes({this.addedAt = 0, this.startedAt = 0});

  final int addedAt;
  final int startedAt;

  /// The commands that hold the two times.
  static const String addedCommand = 'd.load_date';
  static const String startedCommand = 'd.timestamp.started';

  @override
  bool operator ==(Object other) =>
      other is RtorrentTimes &&
      other.addedAt == addedAt &&
      other.startedAt == startedAt;

  @override
  int get hashCode => Object.hash(addedAt, startedAt);

  @override
  String toString() => 'RtorrentTimes(addedAt: $addedAt, startedAt: $startedAt)';
}
