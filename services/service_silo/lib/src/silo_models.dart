/// One request on Silo's list.
///
/// [state] is the one state to show a user (pending, approved, processing,
/// partially_available, available, declined, cancelled or failed);
/// [status] is the download job's own progress (pending, approved, queued,
/// downloading, completed); [outcome] says whether the request still
/// stands (active, declined, cancelled or failed).
class SiloRequestItem {
  const SiloRequestItem({
    required this.id,
    required this.title,
    this.year,
    this.tmdbId,
    required this.mediaType,
    required this.state,
    required this.status,
    required this.outcome,
    required this.source,
    required this.provider,
    required this.isAnime,
    required this.seasons,
    this.posterPath,
    this.posterUrl,
    this.overview,
    this.downloadPercent,
    this.downloadPhase,
    this.requestedByUserId,
    this.lastError,
    this.approvedAt,
    required this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String title;
  final int? year;
  final int? tmdbId;
  final String mediaType;
  final String state;
  final String status;
  final String outcome;
  final String source;
  final String provider;
  final bool isAnime;
  final List<int> seasons;
  final String? posterPath;
  final String? posterUrl;

  /// The request's synopsis, when the server carries one.
  final String? overview;

  /// How far the request's downloads are over all its servers, while any
  /// reports them: the percentage, and the phase needing the most
  /// attention. Absent when no server reports a download yet.
  final int? downloadPercent;
  final String? downloadPhase;
  final String? requestedByUserId;
  final String? lastError;
  final DateTime? approvedAt;
  final DateTime createdAt;
  final DateTime? updatedAt;

  /// When the request was filed - the dashboard line sorts on it.
  DateTime get requestedAt => createdAt;

  /// Whether the request still waits on someone's approval.
  bool get needsApproval => state == 'pending';

  factory SiloRequestItem.fromJson(Map<String, dynamic> json) {
    return SiloRequestItem(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      year: json['year'] as int?,
      tmdbId: json['tmdb_id'] as int?,
      mediaType: json['media_type'] as String? ?? '',
      state: json['state'] as String? ?? '',
      status: json['status'] as String? ?? '',
      outcome: json['outcome'] as String? ?? '',
      source: json['source'] as String? ?? '',
      provider: json['provider'] as String? ?? '',
      isAnime: json['is_anime'] as bool? ?? false,
      seasons: (json['seasons'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<int>()
          .toList(),
      posterPath: json['poster_path'] as String?,
      posterUrl: json['poster_url'] as String?,
      overview: json['overview'] as String?,
      downloadPercent: _download(json)?['percent'] as int?,
      downloadPhase: _download(json)?['phase'] as String?,
      requestedByUserId: json['requested_by_user_id'] as String?,
      lastError: json['last_error'] as String?,
      approvedAt: _parseDate(json['approved_at']),
      createdAt: _parseDate(json['created_at']) ?? DateTime(1970),
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  static DateTime? _parseDate(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  static Map<String, dynamic>? _download(Map<String, dynamic> json) =>
      json['download'] is Map<String, dynamic>
          ? json['download'] as Map<String, dynamic>
          : null;
}

const String _tmdbImages = 'https://image.tmdb.org/t/p/';

/// A poster URL for the TMDB image path Silo stores on the request. TMDB
/// paths arrive relative (`/abc.jpg`) and resolve through TMDB's public
/// image CDN - no key, no proxy; a source that stores a full URL has it
/// used as it is. The server's own poster proxy (`poster_url`) is an
/// admin-read field that needs the row's credentials, so it is not the
/// carrier here.
String? siloPosterUrl(String? path, {String size = 'w342'}) {
  final String? p = path?.trim();
  if (p == null || p.isEmpty) {
    return null;
  }
  if (p.startsWith('http://') || p.startsWith('https://')) {
    return p;
  }
  return '$_tmdbImages$size${p.startsWith('/') ? p : '/$p'}';
}

/// One page of Silo's request list. The wire envelope carries the items
/// plus a cursor page of its own.
class SiloRequestPage {
  const SiloRequestPage({
    this.items = const <SiloRequestItem>[],
    this.hasMore = false,
    this.nextCursor,
  });

  final List<SiloRequestItem> items;
  final bool hasMore;
  final String? nextCursor;

  /// The wire envelope: `items` plus a `page` of cursor information.
  factory SiloRequestPage.fromJson(Map<String, dynamic> json) {
    final Object? pageInfo = json['page'];
    final Object? rawItems = json['items'];
    return SiloRequestPage(
      items: rawItems is List
          ? rawItems
              .whereType<Map<String, dynamic>>()
              .map(SiloRequestItem.fromJson)
              .toList()
          : const <SiloRequestItem>[],
      hasMore: pageInfo is Map<String, dynamic> && pageInfo['has_more'] == true,
      nextCursor: pageInfo is Map<String, dynamic>
          ? pageInfo['next_cursor'] as String?
          : null,
    );
  }
}

/// One catalog title from Silo's request search: what the server knows
/// about a TMDB title, whether the library holds it, and the server's
/// verdict on whether the viewer may request it now. The verdict is the
/// server's alone - it already accounts for library presence and active
/// requests - so the app filters on it rather than re-deriving it.
class SiloRequestMediaResult {
  const SiloRequestMediaResult({
    required this.tmdbId,
    required this.title,
    required this.mediaType,
    this.year,
    this.posterPath,
    this.overview,
    this.availability = '',
    this.requestable = false,
    this.requestReason,
    this.inWatchlist = false,
  });

  final int tmdbId;
  final String title;
  final String mediaType;
  final int? year;
  final String? posterPath;
  final String? overview;

  /// "missing" or "available": whether the server's catalog holds it.
  final String availability;

  /// Whether the viewer may request this title now.
  final bool requestable;

  /// Why the title is not requestable, when it is not - "already_available",
  /// "already_requested", and the like.
  final String? requestReason;

  final bool inWatchlist;

  factory SiloRequestMediaResult.fromJson(Map<String, dynamic> json) {
    final Object? request = json['request'];
    final Map<String, dynamic>? state =
        request is Map ? request.cast<String, dynamic>() : null;
    return SiloRequestMediaResult(
      tmdbId: json['tmdb_id'] as int? ?? 0,
      title: json['title'] as String? ?? '',
      mediaType: json['media_type'] as String? ?? '',
      year: json['year'] as int?,
      posterPath: json['poster_path'] as String?,
      overview: json['overview'] as String?,
      availability: json['availability'] as String? ?? '',
      requestable: state?['requestable'] == true,
      requestReason: state?['reason'] as String?,
      inWatchlist: json['in_watchlist'] as bool? ?? false,
    );
  }
}

/// One page of the request search. The envelope is
/// {page, total_pages, total_results, results} - note the results key,
/// which differs from the request list's items.
class SiloRequestSearchPage {
  const SiloRequestSearchPage({
    this.page = 1,
    this.totalPages = 0,
    this.totalResults = 0,
    this.results = const <SiloRequestMediaResult>[],
  });

  final int page;
  final int totalPages;
  final int totalResults;
  final List<SiloRequestMediaResult> results;

  factory SiloRequestSearchPage.fromJson(Map<String, dynamic> json) {
    final Object? raw = json['results'];
    return SiloRequestSearchPage(
      page: json['page'] as int? ?? 1,
      totalPages: json['total_pages'] as int? ?? 0,
      totalResults: json['total_results'] as int? ?? 0,
      results: raw is List
          ? raw
              .whereType<Map<String, dynamic>>()
              .map(SiloRequestMediaResult.fromJson)
              .toList()
          : const <SiloRequestMediaResult>[],
    );
  }
}

/// One entry on Silo's calendar: an episode about to air, or a movie about
/// to be released. The calendar is the server's own answer to "what lands
/// next", windowed by the days asked for.
class SiloCalendarItem {
  const SiloCalendarItem({
    required this.contentId,
    required this.type,
    required this.title,
    this.episodeTitle,
    this.seriesId,
    this.seasonNumber,
    this.episodeNumber,
    this.airDate,
    this.localAirDate,
    this.airAt,
    this.posterUrl,
    this.watched = false,
    this.badges = const <String>[],
  });

  final String contentId;

  /// 'episode' or 'movie'.
  final String type;

  /// The series name for an episode, the title for a movie.
  final String title;

  final String? episodeTitle;
  final String? seriesId;
  final int? seasonNumber;
  final int? episodeNumber;

  /// The air/release day as the server wrote it (YYYY-MM-DD), and the same
  /// day read back in the viewer's zone when the two differ.
  final String? airDate;
  final String? localAirDate;

  /// The air moment with its zone, when the server carries one.
  final DateTime? airAt;

  /// The item's pre-signed native artwork route (/api/v2/artwork/... with
  /// an expiry and a signature); prepend the instance's native address to
  /// load it.
  final String? posterUrl;

  /// Whether the viewer has watched it - a viewing state, not a file's.
  final bool watched;

  /// Server markers such as 'digital'.
  final List<String> badges;

  factory SiloCalendarItem.fromJson(Map<String, dynamic> json) {
    return SiloCalendarItem(
      contentId: json['content_id'] as String? ?? '',
      type: json['type'] as String? ?? '',
      title: json['title'] as String? ?? '',
      episodeTitle: json['episode_title'] as String?,
      seriesId: json['series_id'] as String?,
      seasonNumber: json['season_number'] as int?,
      episodeNumber: json['episode_number'] as int?,
      airDate: json['air_date'] as String?,
      localAirDate: json['local_air_date'] as String?,
      airAt: DateTime.tryParse(json['air_at'] as String? ?? ''),
      posterUrl: json['poster_url'] as String?,
      watched: json['watched'] as bool? ?? false,
      badges: (json['badges'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<String>()
          .toList(),
    );
  }
}
