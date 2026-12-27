import 'package:flutter/foundation.dart';

/// Models for Aurral's private `/api` surface — the request queue and the
/// followed (monitored) artists.
///
/// Aurral serves its Subsonic endpoint and this private API from the same
/// host, but the private surface authenticates with an `X-Api-Key` header
/// rather than the Subsonic u/p pair, and it answers with plain JSON and real
/// HTTP status codes instead of the Subsonic envelope. These models parse that
/// JSON defensively: a field the server omits or renames degrades to an empty
/// value rather than throwing, the way the rest of this package parses.

String? _text(Object? value) {
  if (value == null) return null;
  final String s = value.toString().trim();
  return s.isEmpty ? null : s;
}

int _asInt(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

bool _asBool(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is String) return value.toLowerCase() == 'true';
  return fallback;
}

DateTime? _asDate(Object? value) {
  if (value is String) return DateTime.tryParse(value);
  return null;
}

Map<String, dynamic>? _asMap(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : null;

List<T> _parseList<T>(
  Object? value,
  T Function(Map<String, dynamic>) fromJson,
) {
  if (value is! List) return <T>[];
  return value
      .whereType<Map<dynamic, dynamic>>()
      .map((Map<dynamic, dynamic> m) => fromJson(m.cast<String, dynamic>()))
      .toList();
}

/// Why a queue item is in Aurral's queue.
///
/// [kind] is one of `monitoring` (a followed artist), `request`, `playlist`
/// or `missing`. Playlist causes additionally carry [playlistId] and
/// [playlistName].
@immutable
class AurralRequestCause {
  const AurralRequestCause({
    this.kind = '',
    this.playlistId,
    this.playlistName,
  });

  final String kind;
  final String? playlistId;
  final String? playlistName;

  /// A followed-artist download: Aurral is fetching new releases from an
  /// artist the user monitors.
  bool get isFollowedArtist => kind == 'monitoring';

  bool get isPlaylist => kind == 'playlist';

  factory AurralRequestCause.fromJson(Object? json) {
    final Map<String, dynamic>? map = _asMap(json);
    if (map == null) return const AurralRequestCause();
    return AurralRequestCause(
      kind: _text(map['kind']) ?? '',
      playlistId: _text(map['playlistId']),
      playlistName: _text(map['playlistName']),
    );
  }
}

/// One item in Aurral's request/download queue.
///
/// The server pre-renders [title] and [subtitle] for the list row (for
/// example "Searching slskd for a track" over "artist · library"); the
/// structured fields ([artistName], [albumName], [trackName]) are there for
/// anything that wants to show them itself.
@immutable
class AurralRequestItem {
  const AurralRequestItem({
    required this.id,
    this.jobId,
    this.title = '',
    this.subtitle = '',
    this.status = '',
    this.statusLabel = '',
    this.kind = '',
    this.source = '',
    this.artistName = '',
    this.albumName = '',
    this.trackName = '',
    this.requestedAt,
    this.cause = const AurralRequestCause(),
    this.canControl = false,
    this.canReview = false,
    this.inQueue = false,
    this.playlistId,
    this.playlistName,
    this.href,
  });

  final String id;

  /// The raw download-job id for this queue item (distinct from the
  /// prefixed row [id]).
  final String? jobId;
  final String title;
  final String subtitle;
  final String status;
  final String statusLabel;
  final String kind;
  final String source;
  final String artistName;
  final String albumName;
  final String trackName;
  final DateTime? requestedAt;
  final AurralRequestCause cause;
  final bool canControl;
  final bool canReview;
  final bool inQueue;
  final String? playlistId;
  final String? playlistName;

  /// Server-relative href (for example `/album/<mbid>`) — the hook a web
  /// handoff would use.
  final String? href;

  /// Aurral is holding this job for review: its download landed but a
  /// human must listen to it and decide in Aurral's review pane. These are
  /// the tracks that need help.
  bool get isHeld => status == 'blocked';

  factory AurralRequestItem.fromJson(Map<String, dynamic> json) {
    return AurralRequestItem(
      id: _text(json['id']) ?? '',
      jobId: _text(json['jobId']),
      title: _text(json['title']) ?? '',
      subtitle: _text(json['subtitle']) ?? '',
      status: _text(json['status']) ?? '',
      statusLabel: _text(json['statusLabel']) ?? '',
      kind: _text(json['kind']) ?? '',
      source: _text(json['source']) ?? '',
      artistName: _text(json['artistName']) ?? '',
      albumName: _text(json['albumName']) ?? '',
      trackName: _text(json['trackName']) ?? '',
      requestedAt: _asDate(json['requestedAt']),
      cause: AurralRequestCause.fromJson(json['cause']),
      canControl: _asBool(json['canControl']),
      canReview: _asBool(json['canReview']),
      inQueue: _asBool(json['inQueue']),
      playlistId: _text(json['playlistId']),
      playlistName: _text(json['playlistName']),
      href: _text(json['href']),
    );
  }
}

/// One queue filter chip (Searching / Downloading / Queued) with its count.
@immutable
class AurralQueueFilter {
  const AurralQueueFilter({
    required this.id,
    required this.label,
    required this.count,
  });

  final String id;
  final String label;
  final int count;

  factory AurralQueueFilter.fromJson(Map<String, dynamic> json) {
    return AurralQueueFilter(
      id: _text(json['id']) ?? '',
      label: _text(json['label']) ?? '',
      count: _asInt(json['count']),
    );
  }
}

/// One page of Aurral's request queue.
@immutable
class AurralQueuePage {
  const AurralQueuePage({
    this.items = const <AurralRequestItem>[],
    this.total = 0,
    this.view = 'queue',
    this.paused = false,
    this.cancelable = 0,
    this.filters = const <AurralQueueFilter>[],
  });

  final List<AurralRequestItem> items;
  final int total;
  final String view;
  final bool paused;

  /// How many items the server would allow cancelling right now.
  final int cancelable;
  final List<AurralQueueFilter> filters;

  factory AurralQueuePage.fromJson(Map<String, dynamic> json) {
    return AurralQueuePage(
      items: _parseList(json['items'], AurralRequestItem.fromJson),
      total: _asInt(json['total']),
      view: _text(json['view']) ?? 'queue',
      paused: _asBool(json['paused']),
      cancelable: _asInt(json['cancelable']),
      filters: _parseList(json['filters'], AurralQueueFilter.fromJson),
    );
  }
}

/// An artist in the Aurral library, with whether the user follows (monitors)
/// them. A followed artist is one Aurral watches for new releases.
@immutable
class AurralArtist {
  const AurralArtist({
    required this.id,
    required this.artistName,
    this.monitorMode,
    this.monitored = false,
    this.managed = false,
    this.albumCount = 0,
    this.trackCount = 0,
  });

  final String id;
  final String artistName;

  /// The monitoring mode (`all` and friends), or null when not followed.
  final String? monitorMode;
  final bool monitored;
  final bool managed;
  final int albumCount;
  final int trackCount;

  factory AurralArtist.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic>? stats = _asMap(json['statistics']);
    return AurralArtist(
      id: _text(json['id']) ?? '',
      artistName: _text(json['artistName']) ?? _text(json['name']) ?? '',
      monitorMode: _text(json['monitorMode']),
      monitored: _asBool(json['monitored']),
      managed: _asBool(json['managed']),
      albumCount: _asInt(stats?['albumCount']),
      trackCount: _asInt(stats?['trackCount']),
    );
  }
}

/// An artist's monitoring state in Aurral, read from
/// `GET /api/library/artists/:mbid/monitoring`. [added] says whether Aurral
/// holds the artist in its library at all; [monitored] whether the user
/// follows them for new releases. Monitoring an artist Aurral does not have
/// yet adds them, so an [added] false paired with a monitor request is
/// expected, not an error.
@immutable
class AurralArtistMonitoring {
  const AurralArtistMonitoring({
    this.added = false,
    this.monitored = false,
    this.useDefault = true,
  });

  /// Aurral has this artist in its library.
  final bool added;

  /// The user follows this artist; Aurral watches for their new releases.
  final bool monitored;

  /// The artist follows Aurral's default monitoring rules.
  final bool useDefault;

  factory AurralArtistMonitoring.fromJson(Map<String, dynamic> json) {
    return AurralArtistMonitoring(
      added: _asBool(json['added']),
      monitored: _asBool(json['monitored']),
      useDefault: _asBool(json['useDefault'], true),
    );
  }
}

/// One track result from Aurral's unified search. A track that is not yet in
/// the library ([inLibrary] false) can be requested as a new download — the
/// "add as a request" option in search.
@immutable
class AurralSearchTrack {
  const AurralSearchTrack({
    required this.id,
    this.title = '',
    this.artistName = '',
    this.albumTitle,
    this.albumMbid,
    this.trackMbid,
    this.artistMbid,
    this.releaseYear,
    this.durationMs,
    this.libraryTrackId,
    this.coverUrl,
    this.inLibrary = false,
  });

  final String id;
  final String title;
  final String artistName;
  final String? albumTitle;
  final String? albumMbid;
  final String? trackMbid;
  final String? artistMbid;
  final String? releaseYear;
  final int? durationMs;
  final String? libraryTrackId;
  final String? coverUrl;
  final bool inLibrary;

  /// Whether this track can be requested: not already in the library, with
  /// enough identity (artist + title) for Aurral to search for it.
  bool get isRequestable =>
      !inLibrary && artistName.isNotEmpty && title.isNotEmpty;

  factory AurralSearchTrack.fromJson(Map<String, dynamic> json) {
    final Object? duration = json['durationMs'];
    return AurralSearchTrack(
      id: _text(json['id']) ?? _text(json['key']) ?? '',
      title: _text(json['title']) ?? '',
      artistName: _text(json['artistName']) ?? '',
      albumTitle: _text(json['albumTitle']),
      albumMbid: _text(json['albumMbid']),
      trackMbid: _text(json['trackMbid']),
      artistMbid: _text(json['artistMbid']),
      releaseYear: _text(json['releaseYear']),
      durationMs: duration is num ? duration.toInt() : null,
      libraryTrackId: _text(json['libraryTrackId']),
      coverUrl: _text(json['coverUrl']),
      inLibrary: _asBool(json['inLibrary']),
    );
  }
}

/// One album result from Aurral's unified search. An album that is not yet
/// in the library ([inLibrary] false) and carries the identifiers Aurral
/// needs can be requested as a whole — the "add as a request" option in
/// search, alongside tracks.
@immutable
class AurralSearchAlbum {
  const AurralSearchAlbum({
    required this.id,
    this.title = '',
    this.artistName = '',
    this.artistMbid,
    this.releaseDate,
    this.coverUrl,
    this.inLibrary = false,
  });

  /// The album (release-group) MusicBrainz id — the search result's `id`.
  final String id;

  /// The album title.
  final String title;
  final String artistName;
  final String? artistMbid;
  final String? releaseDate;
  final String? coverUrl;
  final bool inLibrary;

  /// Whether this album can be requested: not already in the library, with
  /// the album and artist ids Aurral's request endpoint requires.
  bool get isRequestable =>
      !inLibrary &&
      id.isNotEmpty &&
      artistMbid != null &&
      artistMbid!.isNotEmpty &&
      artistName.isNotEmpty &&
      title.isNotEmpty;

  factory AurralSearchAlbum.fromJson(Map<String, dynamic> json) {
    return AurralSearchAlbum(
      id: _text(json['id']) ?? '',
      title: _text(json['title']) ?? '',
      artistName: _text(json['artistName']) ?? '',
      artistMbid: _text(json['artistMbid']),
      releaseDate: _text(json['releaseDate']),
      coverUrl: _text(json['coverUrl']),
      inLibrary: _asBool(json['inLibrary']),
    );
  }
}

/// Aurral's unified search response. The [albums] and [tracks] buckets are
/// what the request option acts on; each carries whether it is already in
/// the library.
@immutable
class AurralSearchResponse {
  const AurralSearchResponse({
    this.query = '',
    this.albums = const <AurralSearchAlbum>[],
    this.tracks = const <AurralSearchTrack>[],
  });

  final String query;
  final List<AurralSearchAlbum> albums;
  final List<AurralSearchTrack> tracks;

  factory AurralSearchResponse.fromJson(Map<String, dynamic> json) {
    return AurralSearchResponse(
      query: _text(json['query']) ?? '',
      albums: _parseList(json['albums'], AurralSearchAlbum.fromJson),
      tracks: _parseList(json['tracks'], AurralSearchTrack.fromJson),
    );
  }
}

/// The outcome of requesting a track that is not in the library.
@immutable
class AurralTrackRequestResult {
  const AurralTrackRequestResult({
    this.queued = false,
    this.alreadyOwned = false,
    this.reused = false,
  });

  /// Aurral queued a new download for the track.
  final bool queued;

  /// The track was already in the library; nothing was queued.
  final bool alreadyOwned;

  /// A download for the track was already pending; nothing new was queued.
  final bool reused;

  factory AurralTrackRequestResult.fromJson(Map<String, dynamic> json) {
    return AurralTrackRequestResult(
      queued: _asBool(json['queued']),
      alreadyOwned: _asBool(json['alreadyOwned']),
      reused: _asBool(json['reused']),
    );
  }
}

/// The outcome of requesting a whole album that is not in the library.
/// Aurral queues a download job per track it sets out to fetch.
@immutable
class AurralAlbumRequestResult {
  const AurralAlbumRequestResult({this.queued = false, this.jobCount = 0});

  /// Aurral queued download jobs for the album.
  final bool queued;

  /// How many track jobs Aurral queued (0 when nothing was new to fetch).
  final int jobCount;

  factory AurralAlbumRequestResult.fromJson(Map<String, dynamic> json) {
    final Object? jobIds = json['jobIds'];
    return AurralAlbumRequestResult(
      queued: _asBool(json['queued']),
      jobCount: jobIds is List ? jobIds.length : 0,
    );
  }
}
