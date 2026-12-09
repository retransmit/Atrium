import 'dart:typed_data';

import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';

import 'models/rtorrent_detail.dart';
import 'models/rtorrent_settings.dart';
import 'models/rtorrent_times.dart';
import 'models/rtorrent_torrent.dart';
import 'xmlrpc.dart';

/// Client for rTorrent's XML-RPC interface.
///
/// This is the odd one out among Atrium's download clients: rTorrent speaks
/// **XML-RPC**, not JSON, and it has no session, no login and no notion of a
/// "status" field.
///
///  * Everything is a POST of a `methodCall` document to a single endpoint.
///    Failures come back as a `fault` inside an HTTP **200**, so the body has
///    to be read rather than the status code.
///  * Lists come from `d.multicall2("", view, "d.name=", ...)`, which returns
///    **positional arrays** in the order the commands were given - there are no
///    keys, so the models are built from a row plus a field list that must stay
///    in step.
///  * There is no auth of its own. rTorrent is protected only by whatever
///    proxy sits in front, so credentials are optional HTTP Basic attached by
///    the shared [AuthInterceptor].
///
/// The endpoint is whatever URL the user configured: `host:8000` for a direct
/// XML-RPC port, `host/RPC2` when a web server mounts it, or
/// `.../rutorrent/plugins/httprpc/action.php` on a seedbox where only
/// ruTorrent's httprpc plugin reaches it. All are just "POST to the address
/// itself" as far as this client cares.
/// Some calls of a batch failed. rTorrent runs every call of a
/// `system.multicall` and reports each failure in its place, so the others
/// went through.
class RtorrentBatchException implements Exception {
  const RtorrentBatchException({
    required this.failed,
    required this.total,
    required this.firstMessage,
  });

  final int failed;
  final int total;
  final String firstMessage;

  @override
  String toString() => '$failed of $total failed: $firstMessage';
}

class RtorrentApi {
  RtorrentApi(this._dio, {Dio? fetchDio}) : _fetchDio = fetchDio ?? Dio();

  final Dio _dio;

  /// Used only to fetch a `.torrent` from a third-party URL, never to talk to
  /// rTorrent. Deliberately NOT the instance Dio: that one carries the
  /// instance's base URL and its Basic credentials, which must not be sent to
  /// whatever host a pasted link happens to point at.
  final Dio _fetchDio;

  /// Views rTorrent keeps by default; `main` is everything.
  static const String defaultView = 'main';

  Future<List<RtorrentTorrent>> getTorrents({
    String view = defaultView,
  }) async {
    final Object? result = await _call('d.multicall2', <Object?>[
      '',
      view,
      ...RtorrentTorrent.fields,
    ]);
    if (result is! List<Object?>) return <RtorrentTorrent>[];
    return result
        .whereType<List<Object?>>()
        .map(RtorrentTorrent.fromRow)
        .toList();
  }

  /// Session counters and limits, fetched in one round trip.
  ///
  /// `system.multicall` takes an array of `{methodName, params}` structs and
  /// returns an array of one-element arrays, which is why
  /// [RtorrentGlobal.fromRows] unwraps each result.
  Future<RtorrentGlobal> getGlobal() async {
    final Object? result = await _call('system.multicall', <Object?>[
      <Object?>[
        for (final String m in RtorrentGlobal.commands)
          <String, Object?>{'methodName': m, 'params': <Object?>[]},
      ],
    ]);
    if (result is! List<Object?>) return const RtorrentGlobal();
    return RtorrentGlobal.fromRows(result);
  }

  Future<Set<String>>? _methods;

  /// Every command this rTorrent knows, fetched once per connection.
  ///
  /// Used to ask for optional values only where they exist: an unknown command
  /// faults the whole call it is in. `system.methodExist` is not defined on
  /// rTorrent (0.16.22 answers -506), so the full list is the probe.
  ///
  /// The pending fetch is shared, so screens asking at once send one request.
  /// A server that answers with a fault genuinely will not list them, and
  /// counts as knowing nothing optional for good; a transport failure is only
  /// a bad moment, so it is not remembered and the next call asks again.
  Future<Set<String>> methods() => _methods ??= _fetchMethods();

  Future<Set<String>> _fetchMethods() async {
    try {
      final Object? result = await _call('system.listMethods', <Object?>[]);
      return result is List<Object?>
          ? <String>{for (final Object? m in result) '$m'}
          : <String>{};
    } on NetworkServerException catch (e) {
      // _call reports an XML-RPC fault as a server error with status 200.
      if (e.status != 200) _methods = null;
      return <String>{};
    } on NetworkException {
      _methods = null;
      return <String>{};
    }
  }

  /// When the torrent was added and last started, asking only for what the
  /// server supports; nothing supported means no call at all.
  Future<RtorrentTimes> getTimes(String hash) async {
    final Set<String> known = await methods();
    final List<String> asked = <String>[
      RtorrentTimes.addedCommand,
      RtorrentTimes.startedCommand,
    ].where(known.contains).toList();
    if (asked.isEmpty) return const RtorrentTimes();
    final Object? result = await _call('system.multicall', <Object?>[
      <Object?>[
        for (final String m in asked)
          <String, Object?>{
            'methodName': m,
            'params': <Object?>[hash],
          },
      ],
    ]);
    int valueOf(String command) {
      final int i = asked.indexOf(command);
      if (i < 0 || result is! List<Object?> || i >= result.length) return 0;
      final Object? v = result[i];
      return _asInt(v is List<Object?> && v.isNotEmpty ? v.first : v);
    }

    return RtorrentTimes(
      addedAt: valueOf(RtorrentTimes.addedCommand),
      startedAt: valueOf(RtorrentTimes.startedCommand),
    );
  }

  Future<RtorrentDetail> getDetail(String hash) async {
    final Set<String> known = await methods();
    final bool stats = RtorrentTracker.statFields
        .every((String f) => known.contains(f.substring(0, f.length - 1)));
    final List<RtorrentFile> files = await _rows(
      'f.multicall',
      <Object?>[hash, '', ...RtorrentFile.fields],
      RtorrentFile.fromRow,
    );
    final List<RtorrentTracker> trackers = await _rows(
      't.multicall',
      <Object?>[
        hash,
        '',
        ...RtorrentTracker.fields,
        if (stats) ...RtorrentTracker.statFields,
      ],
      RtorrentTracker.fromRow,
    );
    // A stopped torrent has no peers and rTorrent faults rather than returning
    // an empty list on some builds, so this one is allowed to fail quietly.
    List<RtorrentPeer> peers;
    try {
      peers = await _rows(
        'p.multicall',
        <Object?>[hash, '', ...RtorrentPeer.fields],
        RtorrentPeer.fromRow,
      );
    } on NetworkException {
      peers = <RtorrentPeer>[];
    }
    return RtorrentDetail(files: files, trackers: trackers, peers: peers);
  }

  Future<List<T>> _rows<T>(
    String method,
    List<Object?> params,
    T Function(List<Object?> row) build,
  ) async {
    final Object? result = await _call(method, params);
    if (result is! List<Object?>) return <T>[];
    return result.whereType<List<Object?>>().map(build).toList();
  }

  // ---------------------------------------------------------------- actions

  Future<void> start(String hash) => _call('d.start', <Object?>[hash]);

  Future<void> stop(String hash) => _call('d.stop', <Object?>[hash]);

  /// Closes the torrent, releasing its files without removing it.
  Future<void> close(String hash) => _call('d.close', <Object?>[hash]);

  /// Removes the torrent from rTorrent. It does **not** delete data: rTorrent
  /// has no built-in "erase with data", so the caller must not promise one.
  Future<void> erase(String hash) => _call('d.erase', <Object?>[hash]);

  Future<void> recheck(String hash) => _call('d.check_hash', <Object?>[hash]);

  Future<void> reannounce(String hash) =>
      _call('d.tracker_announce', <Object?>[hash]);

  /// 0 off, 1 low, 2 normal, 3 high.
  Future<void> setPriority(String hash, int priority) =>
      _call('d.priority.set', <Object?>[hash, priority]);

  /// Sets one file's priority: 0 skip, 1 normal, 2 high.
  ///
  /// Files are addressed as `HASH:fINDEX`, and rTorrent does not act on the
  /// change until `d.update_priorities` runs, so both calls belong together.
  Future<void> setFilePriority(String hash, int index, int priority) async {
    await _call('f.priority.set', <Object?>['$hash:f$index', priority]);
    await _call('d.update_priorities', <Object?>[hash]);
  }

  /// Sets several files' priority in one round trip, then applies it.
  Future<void> setFilePriorities(
    String hash,
    List<int> indexes,
    int priority,
  ) async {
    if (indexes.isEmpty) return;
    await _call('system.multicall', <Object?>[
      <Object?>[
        for (final int i in indexes)
          <String, Object?>{
            'methodName': 'f.priority.set',
            'params': <Object?>['$hash:f$i', priority],
          },
      ],
    ]);
    await _call('d.update_priorities', <Object?>[hash]);
  }

  /// Writes the label where ruTorrent keeps it, so both UIs agree. An empty
  /// label clears it.
  Future<void> setLabel(String hash, String label) =>
      _call('d.custom1.set', <Object?>[hash, rtorrentEncodeLabel(label)]);

  /// The folder the torrent's content sits in, as a person thinks of it.
  ///
  /// For a multi-file torrent `d.directory` is the torrent's own folder
  /// (`parent/name`), and `d.directory.set` takes the parent and appends the
  /// name again, so the parent is what has to be shown and sent back.
  Future<String> location(String hash) async {
    final bool multi = _asInt(await _call('d.is_multi_file', <Object?>[hash])) != 0;
    final String dir = '${await _call('d.directory', <Object?>[hash]) ?? ''}';
    if (!multi) return dir;
    final String trimmed =
        dir.length > 1 && dir.endsWith('/') ? dir.substring(0, dir.length - 1) : dir;
    final int cut = trimmed.lastIndexOf('/');
    if (cut < 0) return trimmed;
    return cut == 0 ? '/' : trimmed.substring(0, cut);
  }

  /// Points the torrent at another folder. rTorrent cannot move files, so
  /// this only changes where it looks: the files must already be there.
  ///
  /// The directory can only change while the torrent is closed, so it is
  /// stopped and closed first and started again only if it was running. No
  /// recheck is run; the user can ask for one.
  Future<void> setLocation(String hash, String folder) async {
    final bool wasStarted = _asInt(await _call('d.state', <Object?>[hash])) == 1;
    await _call('d.stop', <Object?>[hash]);
    await _call('d.close', <Object?>[hash]);
    try {
      await _call('d.directory.set', <Object?>[hash, folder]);
    } catch (_) {
      // The folder was refused; put a running torrent back as it was rather
      // than leave it stopped by a change that did not happen.
      if (wasStarted) await _call('d.start', <Object?>[hash]);
      rethrow;
    }
    if (wasStarted) await _call('d.start', <Object?>[hash]);
  }

  static int _asInt(Object? v) =>
      v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);

  // ------------------------------------------------------------------- add

  /// Adds a magnet link or an http(s) `.torrent` URL.
  ///
  /// rTorrent has no "download directory" parameter. Anything after the URI is
  /// run as a command against the new download, so a destination is set by
  /// passing `d.directory.set=` - the same trick ruTorrent uses.
  ///
  /// A magnet is handed straight over, since there is nothing to pre-fetch. An
  /// http(s) `.torrent` is downloaded **here** and sent as bytes instead:
  /// rTorrent's own URL loading answers 0 and then silently does nothing on a
  /// common setup (verified against 0.16.17 behind ruTorrent, over both http
  /// and https), which would leave the user staring at a list that never
  /// changes. Fetching it ourselves also gives a real error to show when the
  /// link is wrong.
  Future<void> addUrl(
    String urlOrMagnet, {
    bool start = true,
    String? directory,
    String? label,
  }) async {
    final String value = urlOrMagnet.trim();
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      await _call(start ? 'load.start_verbose' : 'load.verbose', <Object?>[
        '',
        value,
        ..._loadCommands(directory, label),
      ]);
      return;
    }

    final Uint8List bytes;
    try {
      final Response<List<int>> resp = await _fetchDio.get<List<int>>(
        value,
        options: Options(responseType: ResponseType.bytes),
      );
      bytes = Uint8List.fromList(resp.data ?? const <int>[]);
    } on DioException catch (e) {
      throw NetworkBadResponseException(
        'Could not download that .torrent (${e.message ?? e.type.name}).',
        status: e.response?.statusCode ?? 0,
      );
    }
    if (bytes.isEmpty) {
      throw const NetworkBadResponseException(
        'That URL returned nothing to add.',
        status: 0,
      );
    }
    await addFile(bytes, start: start, directory: directory, label: label);
  }

  /// Adds a torrent from raw `.torrent` bytes, sent as XML-RPC base64.
  Future<void> addFile(
    Uint8List bytes, {
    bool start = true,
    String? directory,
    String? label,
  }) =>
      _call(start ? 'load.raw_start_verbose' : 'load.raw_verbose', <Object?>[
        '',
        bytes,
        ..._loadCommands(directory, label),
      ]);

  /// Commands run on the new torrent as it is loaded: its folder, and its
  /// label (encoded the way ruTorrent stores it, so it never needs quoting).
  List<String> _loadCommands(String? directory, String? label) {
    final String dir = directory?.trim() ?? '';
    final String lbl = label?.trim() ?? '';
    return <String>[
      // rTorrent reads backslash as an escape even inside quotes, so both
      // it and the quote are escaped; the label needs none, being encoded.
      if (dir.isNotEmpty)
        'd.directory.set="${dir.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"',
      if (lbl.isNotEmpty) 'd.custom1.set="${rtorrentEncodeLabel(lbl)}"',
    ];
  }

  /// The folder rTorrent downloads to when no folder is given.
  Future<String> defaultDirectory() async =>
      '${await _call('directory.default', const <Object?>[])}';

  // -------------------------------------------------------------- trackers

  /// Adds [url] as a tracker in tier [group]. rTorrent has no way to remove
  /// one again, only to switch it off.
  Future<void> addTracker(String hash, String url, int group) =>
      _call('d.tracker.insert', <Object?>[hash, '$group', url.trim()]);

  /// Switches the tracker at [index] of the torrent's list on or off.
  Future<void> setTrackerEnabled(
    String hash,
    int index, {
    required bool enabled,
  }) =>
      _call('t.is_enabled.set', <Object?>['$hash:t$index', if (enabled) 1 else 0]);

  // ------------------------------------------------------------------ misc

  /// rTorrent's version string; the cheapest call there is.
  Future<String> clientVersion() async =>
      '${await _call('system.client_version', const <Object?>[])}';

  // ---------------------------------------------------------------- limits

  /// Global caps in **bytes per second**; 0 clears the limit.
  // -------------------------------------------------------------- activity

  /// When each torrent finished and was added, by hash, in epoch seconds (0
  /// when unknown). Both commands are optional, so only listed ones are
  /// asked for; with neither, nothing is sent.
  Future<({bool hasTimes, Map<String, ({int finished, int added})> times})>
      getActivityTimes() async {
    final Set<String> known = await methods();
    const String finished = 'd.timestamp.finished';
    final List<String> columns = <String>[
      if (known.contains(finished)) finished,
      if (known.contains(RtorrentTimes.addedCommand)) RtorrentTimes.addedCommand,
    ];
    if (columns.isEmpty) {
      await _reachable();
      return (hasTimes: false, times: const <String, ({int finished, int added})>{});
    }
    final Object? result = await _call('d.multicall2', <Object?>[
      '',
      'main',
      'd.hash=',
      for (final String c in columns) '$c=',
    ]);
    final Map<String, ({int finished, int added})> times =
        <String, ({int finished, int added})>{};
    if (result is List<Object?>) {
      for (final Object? row in result) {
        if (row is! List<Object?> || row.isEmpty) continue;
        int col(String c) {
          final int i = columns.indexOf(c);
          return i < 0 || i + 1 >= row.length ? 0 : _asInt(row[i + 1]);
        }

        times['${row.first}'] = (
          finished: col(finished),
          added: col(RtorrentTimes.addedCommand),
        );
      }
    }
    return (hasTimes: true, times: times);
  }

  // -------------------------------------------------------------- settings

  /// The runtime settings Atrium shows, in one round trip. Only getters this
  /// rTorrent lists are asked for, since an unknown one faults the whole call.
  Future<RtorrentSettings> getSettings() async {
    final Set<String> known = await methods();
    final List<String> asked = <String>[
      for (final String c in RtorrentSettings.getters.values)
        if (known.contains(c)) c,
      if (known.contains(RtorrentSettings.dhtStatistics))
        RtorrentSettings.dhtStatistics,
    ];
    if (asked.isEmpty) {
      await _reachable();
      return const RtorrentSettings();
    }
    final Object? result = await _call('system.multicall', <Object?>[
      <Object?>[
        for (final String m in asked)
          <String, Object?>{'methodName': m, 'params': <Object?>[]},
      ],
    ]);
    final Map<String, Object?> values = <String, Object?>{};
    String? dht;
    if (result is List<Object?>) {
      for (int i = 0; i < asked.length && i < result.length; i++) {
        final Object? entry = result[i];
        // A fault in one getter leaves that setting unreported.
        if (entry is! List<Object?> || entry.isEmpty) continue;
        final Object? v = entry.first;
        if (asked[i] == RtorrentSettings.dhtStatistics) {
          if (v is Map) dht = v['dht']?.toString();
        } else {
          values[asked[i]] = v;
        }
      }
    }
    return RtorrentSettings.fromCommands(values, dhtMode: dht);
  }

  /// An empty command list means either an rTorrent without those commands
  /// or one that could not be reached (the probe hides network errors so a
  /// blip is retried). One cheap call tells them apart, so an unreachable
  /// server is an error on screen, not empty settings.
  Future<void> _reachable() => clientVersion();

  /// Sets a global setting through its `.set` command; rTorrent's global
  /// setters take an empty target first.
  Future<void> setSetting(String command, Object value) =>
      _call('$command.set', <Object?>['', value]);

  /// DHT has no getter of its own; `auto`, `on`, `off` or `disable`.
  Future<void> setDhtMode(String mode) =>
      _call('dht.mode.set', <Object?>['', mode]);

  Future<void> setDownLimit(int bytesPerSec) =>
      _call('throttle.global_down.max_rate.set', <Object?>['', bytesPerSec]);

  Future<void> setUpLimit(int bytesPerSec) =>
      _call('throttle.global_up.max_rate.set', <Object?>['', bytesPerSec]);

  // ----------------------------------------------------------------- batch

  /// Starts every torrent in [hashes] in one round trip.
  Future<void> startAll(List<String> hashes) => _each('d.start', hashes);

  /// Stops every torrent in [hashes] in one round trip.
  Future<void> stopAll(List<String> hashes) => _each('d.stop', hashes);

  /// Rechecks every torrent in [hashes] in one round trip.
  Future<void> recheckAll(List<String> hashes) =>
      _each('d.check_hash', hashes);

  /// Removes every torrent in [hashes] from rTorrent; their files stay.
  Future<void> eraseAll(List<String> hashes) => _each('d.erase', hashes);

  /// Gives every torrent in [hashes] the same label; empty clears it.
  Future<void> setLabelAll(List<String> hashes, String label) =>
      _each('d.custom1.set', hashes, <Object?>[rtorrentEncodeLabel(label)]);

  /// Runs [method] once per hash as one `system.multicall`. rTorrent answers
  /// with one entry per call, a fault struct where a call failed, so this
  /// reads every entry and throws if any failed.
  Future<void> _each(
    String method,
    List<String> hashes, [
    List<Object?> extra = const <Object?>[],
  ]) async {
    if (hashes.isEmpty) return;
    final Object? result = await _call('system.multicall', <Object?>[
      <Object?>[
        for (final String hash in hashes)
          <String, Object?>{
            'methodName': method,
            'params': <Object?>[hash, ...extra],
          },
      ],
    ]);
    int failed = 0;
    String first = '';
    if (result is List) {
      for (final Object? entry in result) {
        if (entry is Map && entry.containsKey('faultCode')) {
          if (failed == 0) first = '${entry['faultString'] ?? 'unknown fault'}';
          failed++;
        }
      }
    }
    if (failed > 0) {
      throw RtorrentBatchException(
        failed: failed,
        total: hashes.length,
        firstMessage: first,
      );
    }
  }

  // ------------------------------------------------------------- internals

  Future<Object?> _call(String method, List<Object?> params) async {
    try {
      final Response<String> resp = await _dio.post<String>(
        // The endpoint is the address itself, never `.../action.php/`.
        selfPath(_dio.options.baseUrl),
        data: XmlRpc.buildCall(method, params),
        options: Options(
          contentType: 'text/xml',
          responseType: ResponseType.plain,
          // Faults ride inside a 200; anything else is a transport or proxy
          // problem and is mapped below.
          validateStatus: (int? s) => s != null,
        ),
      );

      final int status = resp.statusCode ?? 0;
      if (status == 401 || status == 403) {
        throw NetworkAuthException(
          'rTorrent rejected the credentials (HTTP $status). Its XML-RPC has '
          'no login of its own, so this comes from the proxy in front of it: '
          'check the username and password, or leave both empty if it is not '
          'protected.',
        );
      }
      if (status != 200) {
        throw NetworkServerException(
          'rTorrent returned HTTP $status.',
          status: status,
        );
      }

      return XmlRpc.parseResponse(resp.data ?? '');
    } on XmlRpcFault catch (e) {
      throw NetworkServerException('rTorrent: ${e.message}', status: 200);
    } on FormatException catch (e) {
      throw NetworkBadResponseException(
        'rTorrent did not return XML-RPC (${e.message}), so the address '
        'points somewhere else, such as the ruTorrent web page. Behind '
        'ruTorrent, as on most seedboxes, add /plugins/httprpc/action.php to '
        'the ruTorrent address. Otherwise rTorrent is usually at /RPC2 or on '
        'port 8000.',
        status: 200,
      );
    } on DioException catch (e) {
      throw NetworkException.fromDio(e);
    }
  }
}
