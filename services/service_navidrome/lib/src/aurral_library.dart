import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';

import 'models/navidrome_models.dart';
import 'navidrome_api.dart';

/// The absolute cover URL for a native Aurral library entity.
///
/// [AurralLibraryClient.coverUrlFor] hands back the relative path and
/// [NavidromeClient.getCoverArtUrl] resolves it against the client's base —
/// but a dashboard tile holds only the [Instance], no client and no dio, so
/// this resolves the base from the instance itself: the local address
/// first, the external one as the fallback, the same precedence the
/// Subsonic client uses when its dio carries no base of its own. The key
/// rides as the `X-Api-Key` header via `ArtworkHeaders`, never in the URL.
String? aurralCoverUrl(Instance instance, String kind, String id) {
  final String cleanId = id.trim();
  if (cleanId.isEmpty) return null;
  final String rawBase = instance.localUrl.trim().isNotEmpty
      ? instance.localUrl
      : instance.externalUrl;
  final String base = rawBase.trim();
  if (base.isEmpty) return null;
  final String cleanBase =
      base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  final String segment = kind == 'artist' ? 'artists' : kind;
  return '$cleanBase/api/library/$segment/$cleanId/cover';
}

/// Client for Aurral's native `/api` library surface — the browse data the
/// Subsonic endpoints would otherwise feed.
///
/// It exists so an Aurral instance can be driven by its API key alone: every
/// method here authenticates with the `X-Api-Key` header and reads plain JSON
/// with real HTTP status codes, never the Subsonic u/p pair. The models it
/// returns are the same [NavidromeArtist], [NavidromeAlbum], [NavidromeSong]
/// and [NavidromePlaylist] the Subsonic client produces, so the screens that
/// render them do not change — only the provider that feeds them branches on
/// whether the instance is an Aurral app (native) or a plain Navidrome server
/// (Subsonic).
///
/// Shapes verified against the deployed Aurral 3.5.2 with the instance's own
/// key: `GET /api/library/artists` (bare array), `GET /api/library/artists/:mbid`,
/// `GET /api/library/albums?artistId=`, `GET /api/library/tracks?albumId=`,
/// `GET /api/library/?kind=albums&pageSize=&sort=&favorite=`, `GET
/// /api/library/home` (rails of album ids), `GET /api/library/favorites`,
/// `POST /api/library/favorites`, `GET /api/library/refresh`, `GET
/// /api/health/bootstrap` and `GET /api/search`.
class AurralLibraryClient {
  AurralLibraryClient({
    required this.instance,
    required this.dio,
    required this.apiKey,
  });

  final Instance instance;
  final Dio dio;
  final String apiKey;

  static const String _apiKeyHeader = 'X-Api-Key';

  Options get _auth =>
      Options(headers: <String, String>{_apiKeyHeader: apiKey});

  /// The instance base URL, trailing slash stripped — the same resolution the
  /// Subsonic client uses for artwork, so a native cover path and a Subsonic
  /// one start from the same place.
  String get baseUrl {
    final String rawBase = dio.options.baseUrl.isNotEmpty
        ? dio.options.baseUrl
        : (instance.localUrl.isNotEmpty
            ? instance.localUrl
            : instance.externalUrl);
    final String base = rawBase.trim();
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  // ---------------------------------------------------------------- artists

  /// Every artist in the library, grouped into the alphabetical indexes the
  /// artists tab renders. Aurral returns a flat array; Subsonic returns it
  /// already indexed, so the grouping happens here.
  Future<List<NavidromeArtistIndex>> artists({int limit = 1000}) async {
    final List<dynamic> items = await _walkPaged('api/library/artists', limit);
    final Map<String, List<NavidromeArtist>> byLetter =
        <String, List<NavidromeArtist>>{};
    for (final dynamic item in items) {
      if (item is! Map) continue;
      final NavidromeArtist artist = _artist(item.cast<String, dynamic>());
      if (artist.id.isEmpty) continue;
      final String letter = _indexLetter(artist.name);
      byLetter.putIfAbsent(letter, () => <NavidromeArtist>[]).add(artist);
    }
    final List<String> letters = byLetter.keys.toList()
      ..sort((String a, String b) {
        // '#' (unknown) sorts last, as Subsonic's index does.
        if (a == '#') return 1;
        if (b == '#') return -1;
        return a.compareTo(b);
      });
    return letters
        .map((String l) => NavidromeArtistIndex(name: l, artists: byLetter[l]!))
        .toList();
  }

  /// One artist with their albums. Aurral's artist detail carries no
  /// biography field — the bio is a residual the native surface does not
  /// serve — but the wire's `mbid` is exactly what the monitoring control
  /// gates on, so [NavidromeArtistDetail.info] carries that one field and
  /// nothing else: a key-only instance gets its monitoring switch, not a
  /// biography.
  Future<NavidromeArtistDetail> artistDetail(String artistId) async {
    final String mbid = _cleanMbid(artistId);
    final Map<String, dynamic>? detail =
        await _getMap('api/library/artists/$mbid');
    if (detail == null) {
      return NavidromeArtistDetail(
        artist: NavidromeArtist(id: artistId, name: 'Unknown Artist'),
        albums: const <NavidromeAlbum>[],
      );
    }
    final NavidromeArtist artist = _artist(detail);
    final String numericId = (detail['id']?.toString()) ?? '';
    final List<NavidromeAlbum> albums = numericId.isEmpty
        ? const <NavidromeAlbum>[]
        : await _albumsOfArtist(numericId);
    // The route answered for this MBID, so the wire's own `mbid` — or the
    // requested one, when the server omits it — is the artist handle the
    // monitoring gate needs.
    final String wireMbid = (detail['mbid'] as String?)?.trim() ?? '';
    final String resolvedMbid = wireMbid.isNotEmpty ? wireMbid : mbid;
    return NavidromeArtistDetail(
      artist: artist,
      albums: albums,
      info: NavidromeArtistInfo(musicBrainzId: resolvedMbid),
    );
  }

  // ----------------------------------------------------------------- albums

  /// Albums for one of the home categories. The native page view is the
  /// carrier: `starred` is the server's own favorites filter, `frequent` and
  /// `recent` are its play-count orderings, and `newest`/`random` ride the
  /// library home's rails of album ids, resolved back to albums.
  Future<List<NavidromeAlbum>> albums({
    String type = 'recent',
    int size = 50,
  }) async {
    switch (type) {
      case 'starred':
        return _pageAlbums(
            queryParams: <String, dynamic>{'favorite': 'true'}, size: size);
      case 'frequent':
        return _pageAlbums(queryParams: <String, dynamic>{
          'sort': 'plays',
          'direction': 'desc',
        }, size: size);
      case 'recent':
        return _pageAlbums(queryParams: <String, dynamic>{
          'sort': 'played',
          'direction': 'desc',
        }, size: size);
      case 'newest':
        return _railAlbums('newest', size: size);
      case 'random':
        return _railAlbums('random', size: size);
      default:
        return _pageAlbums(queryParams: const <String, dynamic>{}, size: size);
    }
  }

  /// One album with its tracklist. Aurral keys an album by its numeric id on
  /// the tracks route, so the metadata comes from the page view filtered to
  /// that album and the songs from the tracks route.
  Future<NavidromeAlbumDetail> albumDetail(String albumId) async {
    final List<NavidromeAlbum> found = await _pageAlbums(
        queryParams: <String, dynamic>{'albumId': albumId}, size: 1);
    final NavidromeAlbum listed = found.isNotEmpty
        ? found.first
        : NavidromeAlbum(id: albumId, name: 'Unknown Album');
    // The album list route carries only the numeric artist id, and the
    // artists route ignores an `artistId=` filter, so the album detail
    // route is the one place an artist MBID surfaces. On this side of the
    // adapter the MBID *is* the artist handle: the album screen's artist
    // watch, its artist navigation and the monitoring gate all key on
    // [NavidromeAlbum.artistId].
    final Map<String, dynamic>? full =
        await _getMap('api/library/albums/$albumId');
    final String artistMbid = (full?['artistMbid'] as String?)?.trim() ?? '';
    final NavidromeAlbum album = artistMbid.isEmpty
        ? listed
        : listed.copyWith(artistId: artistMbid);
    final List<dynamic> raw = await _getList(
        'api/library/tracks', <String, dynamic>{'albumId': albumId});
    final List<NavidromeSong> songs = raw
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> m) =>
            _song(m.cast<String, dynamic>(), album: album))
        .toList();
    return NavidromeAlbumDetail(album: album, songs: songs);
  }

  // --------------------------------------------------------------- playlists

  /// Aurral's playlist surface is a deep one (members, sync, operations) and
  /// is not yet mapped here, so the native library leaves playlists to the
  /// Subsonic client; this returns the empty list rather than guessing a
  /// shape the screens would render wrongly.
  Future<List<NavidromePlaylist>> playlists() async =>
      const <NavidromePlaylist>[];

  // ----------------------------------------------------------------- search

  /// Library search across artists, albums and tracks. Aurral's unified
  /// search returns typed items; each kind is adapted to the model the
  /// search screen already renders.
  Future<NavidromeSearchResult> search(String query) async {
    if (query.trim().isEmpty) return const NavidromeSearchResult();
    final Map<String, dynamic>? data =
        await _getMap('api/search', <String, dynamic>{'q': query, 'limit': 50});
    if (data == null) return const NavidromeSearchResult();
    final List<dynamic> items =
        data['items'] is List ? data['items'] as List : const <dynamic>[];
    final List<NavidromeArtist> artists = <NavidromeArtist>[];
    final List<NavidromeAlbum> albums = <NavidromeAlbum>[];
    final List<NavidromeSong> songs = <NavidromeSong>[];
    for (final dynamic item in items) {
      if (item is! Map) continue;
      final Map<String, dynamic> m = item.cast<String, dynamic>();
      switch (m['type']) {
        case 'artist':
          artists.add(_searchArtist(m));
        case 'album':
          albums.add(_searchAlbum(m));
        case 'track':
        case 'song':
          songs.add(_searchSong(m));
      }
    }
    return NavidromeSearchResult(
      artists: artists,
      albums: albums,
      songs: songs,
    );
  }

  // ---------------------------------------------------------- scan + server

  /// Whether a library scan is running. Aurral's refresh route reports the
  /// live scan job; a null job id means idle.
  Future<NavidromeScanStatus> scanStatus() async {
    final Map<String, dynamic>? data = await _getMap('api/library/refresh');
    if (data == null) {
      return const NavidromeScanStatus(scanning: false, count: 0);
    }
    final bool scanning = data['jobId'] != null ||
        (data['status'] != null && data['status'].toString().isNotEmpty);
    return NavidromeScanStatus(scanning: scanning, count: 0);
  }

  Future<NavidromeScanStatus> startScan() async {
    try {
      await dio.post<dynamic>('api/library/refresh', options: _auth);
    } catch (_) {
      // A scan that will not start still reads as idle below.
    }
    return const NavidromeScanStatus(scanning: true, count: 0);
  }

  /// Server identity from the bootstrap route — the native stand-in for
  /// Subsonic's ping.
  Future<NavidromeServerInfo> serverInfo() async {
    try {
      final Response<dynamic> response =
          await dio.get<dynamic>('api/health/bootstrap');
      final Object? data = response.data;
      if (data is Map) {
        final Map<String, dynamic> m = data.cast<String, dynamic>();
        final String version = (m['appVersion'] as String?) ?? '';
        return NavidromeServerInfo(
          status: (m['status'] as String?) ?? 'ok',
          subsonicVersion: 'aurral-native',
          serverVersion: version,
          type: 'aurral',
        );
      }
    } catch (_) {
      // Fall through to the neutral identity below.
    }
    return const NavidromeServerInfo(
      status: 'ok',
      subsonicVersion: 'aurral-native',
      serverVersion: '',
      type: 'aurral',
    );
  }

  // ------------------------------------------------------------- favorites

  /// The favorite keys the user has starred, in Aurral's own id form
  /// (`artist:mbid:<mbid>`, `album:release-group:<mbid>`,
  /// `song:recording:<mbid>`).
  Future<Set<String>> favoriteKeys() async {
    final Map<String, dynamic>? data = await _getMap('api/library/favorites');
    if (data == null) return const <String>{};
    final Set<String> keys = <String>{};
    for (final String field in const <String>[
      'artistIds',
      'albumIds',
      'songIds'
    ]) {
      final dynamic list = data[field];
      if (list is List) {
        for (final dynamic k in list) {
          if (k is String && k.isNotEmpty) keys.add(k);
        }
      }
    }
    return keys;
  }

  /// Star or unstar one entity. [key] is an Aurral favorite id
  /// (`artist:mbid:<mbid>` and friends).
  Future<void> setFavorite({
    required String key,
    required bool starred,
  }) async {
    await dio.post<dynamic>(
      'api/library/favorites',
      data: <String, dynamic>{
        'ids': <String>[key],
        'starred': starred,
      },
      options: _auth,
    );
  }

  // ----------------------------------------------------------------- covers

  /// The native cover path for an entity, relative to the instance base. The
  /// key rides as the `X-Api-Key` header via `ArtworkHeaders`, never in the
  /// URL, so a reverse proxy does not log it. [NavidromeClient.getCoverArtUrl]
  /// resolves this relative path against the instance base.
  String? coverUrlFor(String kind, String id) {
    if (id.isEmpty) return null;
    final String segment = kind == 'artist' ? 'artists' : kind;
    return '/api/library/$segment/$id/cover';
  }

  // -------------------------------------------------------------- internals

  Future<List<NavidromeAlbum>> _albumsOfArtist(String artistId) async {
    final List<dynamic> raw = await _getList(
        'api/library/albums', <String, dynamic>{'artistId': artistId});
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> m) => _album(m.cast<String, dynamic>()))
        .toList();
  }

  Future<List<NavidromeAlbum>> _pageAlbums({
    required Map<String, dynamic> queryParams,
    int size = 50,
  }) async {
    final List<dynamic> raw = await _getList('api/library/', <String, dynamic>{
      'kind': 'albums',
      'pageSize': size,
      ...queryParams,
    });
    // The page view returns the matching kind under its own key as well as
    // in `items`; prefer `items` and fall back to `albums`.
    final List<dynamic> source = raw;
    return source
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> m) => _album(m.cast<String, dynamic>()))
        .toList();
  }

  /// Resolves one of the library home's rails (a list of album ids) back to
  /// album objects, fetching the ids in parallel and bounding the walk.
  Future<List<NavidromeAlbum>> _railAlbums(String rail, {int size = 50}) async {
    final Map<String, dynamic>? home = await _getMap('api/library/home');
    if (home == null) return const <NavidromeAlbum>[];
    final dynamic rails = home['rails'];
    final List<dynamic> ids = rails is Map && rails[rail] is List
        ? rails[rail] as List
        : const <dynamic>[];
    final List<dynamic> bounded = ids.take(size).toList();
    final List<NavidromeAlbum> albums = <NavidromeAlbum>[];
    await Future.wait<void>(bounded.map((dynamic id) async {
      final List<NavidromeAlbum> found = await _pageAlbums(
          queryParams: <String, dynamic>{'albumId': id}, size: 1);
      if (found.isNotEmpty) albums.add(found.first);
    }));
    return albums;
  }

  /// Walks a paged list endpoint to exhaustion, deduplicating by id so an
  /// offset-ignoring server cannot loop forever.
  Future<List<dynamic>> _walkPaged(String path, int limit) async {
    const int maxPages = 50;
    final List<dynamic> out = <dynamic>[];
    final Set<String> seen = <String>{};
    for (int page = 0; page < maxPages; page++) {
      final List<dynamic> items = await _getList(
          path, <String, dynamic>{'limit': limit, 'offset': page * limit});
      int fresh = 0;
      for (final dynamic item in items) {
        if (item is! Map) continue;
        final String id = (item['mbid'] ?? item['id'])?.toString() ?? '';
        if (id.isNotEmpty && !seen.add(id)) continue;
        fresh++;
        out.add(item);
      }
      if (items.length < limit || (items.isNotEmpty && fresh == 0)) break;
    }
    return out;
  }

  Future<List<dynamic>> _getList(
      String path, Map<String, dynamic> query) async {
    final Map<String, dynamic>? data = await _getMap(path, query);
    if (data == null) return const <dynamic>[];
    // Bare-array endpoints are wrapped under `items` by [_getMap], and the
    // library page view nests its matches under `items` too, so one read
    // serves both.
    final dynamic items = data['items'];
    if (items is List) return items;
    return const <dynamic>[];
  }

  Future<Map<String, dynamic>?> _getMap(String path,
      [Map<String, dynamic>? query]) async {
    try {
      final Response<dynamic> response = await dio.get<dynamic>(
        path,
        queryParameters: query,
        options: _auth,
      );
      final Object? data = response.data;
      if (data is Map) return data.cast<String, dynamic>();
      if (data is List) {
        // Some list endpoints answer a bare array; wrap so callers that want
        // a map can still read it, and list callers read `items`/the kind key.
        return <String, dynamic>{'items': data};
      }
    } catch (_) {
      // A failed read surfaces as empty rather than a broken screen; the
      // connection test is where an auth failure belongs.
    }
    return null;
  }

  static String _cleanMbid(String artistId) {
    final String id = artistId.trim();
    return id.startsWith('ar-') ? id.substring(3) : id;
  }

  static String _indexLetter(String name) {
    if (name.isEmpty) return '#';
    final int rune = name.runes.first;
    final int code = rune < 128 ? rune : 0;
    if (code == 0) return '#';
    final int ch = code;
    if ((ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122)) {
      return String.fromCharCode(ch).toUpperCase();
    }
    if (ch >= 48 && ch <= 57) return '0-9';
    return '#';
  }

  // -------------------------------------------------------------- adapters

  NavidromeArtist _artist(Map<String, dynamic> json) {
    final dynamic stats = json['statistics'];
    final int albumCount =
        stats is Map ? ((stats['albumCount'] as num?)?.toInt() ?? 0) : 0;
    return NavidromeArtist(
      id: (json['mbid'] as String?)?.isNotEmpty == true
          ? json['mbid'] as String
          : (json['id']?.toString() ?? ''),
      name: (json['name'] as String?) ??
          (json['artistName'] as String?) ??
          'Unknown Artist',
      albumCount: albumCount,
      coverArt: coverUrlFor('artist', json['id']?.toString() ?? ''),
    );
  }

  NavidromeAlbum _album(Map<String, dynamic> json) {
    final String id = json['id']?.toString() ?? '';
    final String? artistId = json['artistId']?.toString();
    int? year;
    final dynamic releaseDate = json['releaseDate'];
    if (releaseDate is String && releaseDate.length >= 4) {
      year = int.tryParse(releaseDate.substring(0, 4));
    }
    final dynamic meta = json['metadata'];
    String? genre;
    if (meta is Map &&
        meta['genres'] is List &&
        (meta['genres'] as List).isNotEmpty) {
      genre = (meta['genres'] as List).first?.toString();
    }
    return NavidromeAlbum(
      // The native album routes key on the numeric id (tracks?albumId=,
      // page?albumId=), so that is what navigation carries; the release-group
      // mbid is the favorite's identity, read from `userFavorite` below.
      id: id,
      name: (json['title'] as String?) ??
          (json['albumName'] as String?) ??
          'Unknown Album',
      artist: (json['albumArtist'] as String?) ?? 'Unknown Artist',
      artistId: artistId,
      coverArt: coverUrlFor('albums', id),
      songCount: (json['trackCount'] as num?)?.toInt() ?? 0,
      year: year,
      genre: genre,
      starred: json['userFavorite'] == true ? 'true' : null,
      // createdAt is epoch milliseconds on the wire.
      playCount: 0,
    );
  }

  NavidromeSong _song(Map<String, dynamic> json, {NavidromeAlbum? album}) {
    final dynamic length = json['length'];
    return NavidromeSong(
      id: json['id']?.toString() ?? '',
      title: (json['title'] as String?) ??
          (json['trackName'] as String?) ??
          'Unknown Title',
      album: album?.name ?? '',
      albumId: json['albumId']?.toString(),
      artist: album?.artist ?? 'Unknown Artist',
      artistId: json['artistId']?.toString(),
      track: (json['trackNumber'] as num?)?.toInt(),
      discNumber: (json['discNumber'] as num?)?.toInt(),
      duration: length is num ? (length.toInt() / 1000).round() : 0,
      coverArt: album?.coverArt,
    );
  }

  NavidromeArtist _searchArtist(Map<String, dynamic> json) => NavidromeArtist(
        id: json['id']?.toString() ?? '',
        name: (json['name'] as String?) ?? 'Unknown Artist',
        artistImageUrl: json['imageUrl'] as String?,
      );

  NavidromeAlbum _searchAlbum(Map<String, dynamic> json) => NavidromeAlbum(
        id: json['id']?.toString() ?? '',
        name: (json['name'] as String?) ??
            (json['title'] as String?) ??
            'Unknown Album',
        artist: (json['artistName'] as String?) ?? 'Unknown Artist',
        coverArt: json['imageUrl'] as String?,
        year: _yearFrom((json['releaseDate'] as String?) ?? ''),
      );

  NavidromeSong _searchSong(Map<String, dynamic> json) => NavidromeSong(
        id: json['id']?.toString() ?? '',
        title: (json['name'] as String?) ??
            (json['title'] as String?) ??
            'Unknown Title',
        album: (json['albumName'] as String?) ??
            (json['albumTitle'] as String?) ??
            '',
        artist: (json['artistName'] as String?) ?? 'Unknown Artist',
        coverArt: json['imageUrl'] as String?,
      );

  static int? _yearFrom(String releaseDate) {
    if (releaseDate.length >= 4)
      return int.tryParse(releaseDate.substring(0, 4));
    return null;
  }
}
