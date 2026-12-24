import 'dart:convert';
import 'dart:math';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'models/qbit_detail.dart';
import 'models/qbit_log_entry.dart';
import 'models/qbit_torrent.dart';
import 'models/qbit_transfer_info.dart';
import 'qbittorrent_client.dart';

export 'models/qbit_log_entry.dart';

/// How often list-level data (torrents, global speeds) refreshes while a
/// qBittorrent screen is visible. User-configurable per instance via the
/// "Polling Interval" field on the instance form (default 5s; qBit's own web
/// UI polls at 1.5s). Each tick is a cheap `/sync/maindata` delta for the
/// torrent list plus a small `/transfer/info` call for the global speeds.
Duration qbitListPollInterval(Instance instance) =>
    // The form allows no less than 1s, but an imported profile is not checked
    // and 0 would poll back to back.
    Duration(seconds: max(1, instance.pollingIntervalSeconds));

/// How often detail-level data (properties, files, trackers) refreshes.
const Duration qbitDetailPollInterval = Duration(seconds: 10);

/// A logged-in [QbittorrentClient] for an instance.
///
/// Resolves the LAN/WAN base URL via the shared [ConnectionResolver], then
/// builds a cookie-aware client (qBittorrent can't reuse `instanceDioProvider`
/// because it needs cookie persistence rather than the static-key
/// interceptor).
///
/// Deliberately NOT autoDispose: the client holds the login session, and
/// re-logging-in on every screen visit would hammer qBit's auth (and its
/// failed-login ban counter on flaky networks).
final qbittorrentClientProvider =
    FutureProvider.family<QbittorrentClient, Instance>((
  Ref ref,
  Instance instance,
) async {
  // Rebuild (new connection) when the client certificate changes.
  ref.watch(transportRevisionProvider);
  final ConnectionResolver resolver = ref.watch(connectionResolverProvider);
  final Uri baseUrl = await resolver.resolve(instance);
  final (String username, String password, String? apiKey) =
      switch (instance.auth) {
    InstanceAuthCookie(:final String username, :final String password) => (
        username,
        password,
        null,
      ),
    // qBittorrent 5.2+ stateless key auth (Authorization: Bearer).
    InstanceAuthApiKey(:final String apiKey) => ('', '', apiKey),
    _ => ('', '', null),
  };
  final Map<String, String> customHeaders = mergeHeaders(
    ref.watch(globalHeadersProvider),
    instance.customHeaders,
  );
  final QbittorrentClient client = QbittorrentClient.create(
    baseUrl: baseUrl,
    username: username,
    password: password,
    apiKey: apiKey,
    allowSelfSigned: instance.allowSelfSignedCerts,
    presentClientCertificate: instance.useClientCertificate,
    customHeaders: customHeaders,
  );
  ref.onDispose(client.close);
  return client;
});

enum QbitSortField {
  addedOn,
  name,
  size,
  progress,
  status,
  seeds,
  peers,
  dlSpeed,
  upSpeed,
  eta,
  ratio,
  queue,
  category,
  completedOn,
  sessionDl,
  sessionUp,
}

extension QbitSortFieldExt on QbitSortField {
  String get displayName {
    switch (this) {
      case QbitSortField.addedOn:
        return 'Added On';
      case QbitSortField.name:
        return 'Name';
      case QbitSortField.size:
        return 'Size';
      case QbitSortField.progress:
        return 'Progress';
      case QbitSortField.status:
        return 'Status';
      case QbitSortField.seeds:
        return 'Seeds';
      case QbitSortField.peers:
        return 'Peers';
      case QbitSortField.dlSpeed:
        return 'Down Speed';
      case QbitSortField.upSpeed:
        return 'Up Speed';
      case QbitSortField.eta:
        return 'ETA';
      case QbitSortField.ratio:
        return 'Ratio';
      case QbitSortField.queue:
        return 'Queue Position';
      case QbitSortField.category:
        return 'Category';
      case QbitSortField.completedOn:
        return 'Completed On';
      case QbitSortField.sessionDl:
        return 'Session Download';
      case QbitSortField.sessionUp:
        return 'Session Upload';
    }
  }
}

class QbitSortConfig {
  const QbitSortConfig({required this.field, required this.ascending});
  final QbitSortField field;
  final bool ascending;

  QbitSortConfig copyWith({QbitSortField? field, bool? ascending}) {
    return QbitSortConfig(
      field: field ?? this.field,
      ascending: ascending ?? this.ascending,
    );
  }
}

final qbitSortProvider =
    NotifierProvider.family<QbitSort, QbitSortConfig, Instance>(QbitSort.new);

/// The order a qBittorrent list is shown in, remembered across launches.
///
/// Kept per instance, because someone running two servers is likely to want
/// them ordered differently. It lives in the shared settings box; where Hive
/// was never booted (widget tests, for one) this simply behaves in memory and
/// forgets, which is the old behaviour rather than a crash.
class QbitSort extends Notifier<QbitSortConfig> {
  QbitSort(this.instance);

  final Instance instance;

  /// What a list is ordered by until someone says otherwise: newest first.
  static const QbitSortConfig fallback =
      QbitSortConfig(field: QbitSortField.addedOn, ascending: false);

  static String _keyFor(String instanceId) => 'qbit.sort.$instanceId';

  Box<String>? get _box => Hive.isBoxOpen(AtriumBoxes.settings)
      ? Hive.box<String>(AtriumBoxes.settings)
      : null;

  @override
  QbitSortConfig build() {
    final String? raw = _box?.get(_keyFor(instance.id));
    if (raw == null || raw.isEmpty) {
      return fallback;
    }
    // Stored as `<fieldName>:<asc|desc>`, which survives the enum gaining
    // values in a later version where an index would not.
    final List<String> parts = raw.split(':');
    if (parts.length != 2) {
      return fallback;
    }
    final QbitSortField? field = QbitSortField.values.asNameMap()[parts.first];
    // A field dropped from the enum between versions must not wedge the list
    // on a name nothing answers to.
    if (field == null) {
      return fallback;
    }
    return QbitSortConfig(field: field, ascending: parts[1] == 'asc');
  }

  Future<void> setField(QbitSortField field) =>
      _write(state.copyWith(field: field));

  Future<void> toggleDirection() =>
      _write(state.copyWith(ascending: !state.ascending));

  Future<void> _write(QbitSortConfig config) async {
    state = config;
    await _box?.put(
      _keyFor(instance.id),
      '${config.field.name}:${config.ascending ? 'asc' : 'desc'}',
    );
  }
}

/// The status buckets the filter drawer offers. 'all' is the drawer's own
/// All tile. A stored status outside this set names a bucket the drawer no
/// longer has and falls back to All on read.
const Set<String> qbitStatusBuckets = <String>{
  'all',
  'active',
  'downloading',
  'seeding',
  'stopped',
  'completed',
  'errored',
};

/// The filters a qBittorrent list is narrowed by.
///
/// Null means the drawer's All tile for that dimension; 'uncategorized',
/// 'untagged' and 'none' are real buckets, not absence.
class QbitFiltersConfig {
  const QbitFiltersConfig({this.status, this.category, this.tag, this.tracker});

  final String? status;
  final String? category;
  final String? tag;
  final String? tracker;

  /// Whether any filter narrows the list. 'all' does not.
  bool get isActive =>
      (status != null && status != 'all') ||
      category != null ||
      tag != null ||
      tracker != null;

  QbitFiltersConfig withStatus(String? status) => QbitFiltersConfig(
        status: status,
        category: category,
        tag: tag,
        tracker: tracker,
      );

  QbitFiltersConfig withCategory(String? category) => QbitFiltersConfig(
        status: status,
        category: category,
        tag: tag,
        tracker: tracker,
      );

  QbitFiltersConfig withTag(String? tag) => QbitFiltersConfig(
        status: status,
        category: category,
        tag: tag,
        tracker: tracker,
      );

  QbitFiltersConfig withTracker(String? tracker) => QbitFiltersConfig(
        status: status,
        category: category,
        tag: tag,
        tracker: tracker,
      );

  /// JSON, so names carrying ':' or ',' survive whole - the sort's colon
  /// delimiter would cut a category like `home:videos` in half.
  String encode() => jsonEncode(<String, String?>{
        'status': status,
        'category': category,
        'tag': tag,
        'tracker': tracker,
      });

  /// Null when [raw] is not JSON of the expected shape, so a corrupted or
  /// hand-edited entry falls back rather than wedging the list.
  static QbitFiltersConfig? tryDecode(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final Object? status = decoded['status'];
      final Object? category = decoded['category'];
      final Object? tag = decoded['tag'];
      final Object? tracker = decoded['tracker'];
      return QbitFiltersConfig(
        // A status the drawer no longer offers names no bucket. The other
        // three are server names, checked against the server when the pane
        // opens (see [qbitReconcileFilters]) rather than here.
        status: status is String && qbitStatusBuckets.contains(status)
            ? status
            : null,
        category: category is String && category.isNotEmpty ? category : null,
        tag: tag is String && tag.isNotEmpty ? tag : null,
        tracker: tracker is String && tracker.isNotEmpty ? tracker : null,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is QbitFiltersConfig &&
      other.status == status &&
      other.category == category &&
      other.tag == tag &&
      other.tracker == tracker;

  @override
  int get hashCode => Object.hash(status, category, tag, tracker);
}

final qbitFiltersProvider =
    NotifierProvider.family<QbitFilters, QbitFiltersConfig, Instance>(
  QbitFilters.new,
);

/// The filters a qBittorrent list is narrowed by, remembered across
/// launches.
///
/// Issue #312, the filters half of what #143 did for sort: kept per
/// instance, because someone running two servers is likely to watch a
/// different slice of each, and held in the shared settings box, so the
/// filter picked days ago is what the list shows when the pane is opened
/// again. Where Hive was never booted (widget tests, for one) this simply
/// behaves in memory and forgets, which is the old behaviour rather than
/// a crash.
class QbitFilters extends Notifier<QbitFiltersConfig> {
  QbitFilters(this.instance);

  final Instance instance;

  /// What a list is narrowed by until someone says otherwise: nothing.
  static const QbitFiltersConfig fallback = QbitFiltersConfig();

  static String _keyFor(String instanceId) => 'qbit.filters.$instanceId';

  Box<String>? get _box => Hive.isBoxOpen(AtriumBoxes.settings)
      ? Hive.box<String>(AtriumBoxes.settings)
      : null;

  @override
  QbitFiltersConfig build() {
    final String? raw = _box?.get(_keyFor(instance.id));
    if (raw == null || raw.isEmpty) {
      return fallback;
    }
    // Stored by name, which survives the drawer's buckets gaining values in
    // a later version where an index would not.
    return QbitFiltersConfig.tryDecode(raw) ?? fallback;
  }

  Future<void> setStatus(String? status) => _write(state.withStatus(status));

  Future<void> setCategory(String? category) =>
      _write(state.withCategory(category));

  Future<void> setTag(String? tag) => _write(state.withTag(tag));

  Future<void> setTracker(String? tracker) =>
      _write(state.withTracker(tracker));

  Future<void> clearAll() => _write(fallback);

  /// Drops remembered category and tag values the server no longer knows
  /// about, so one deleted since the last visit falls back to All instead
  /// of showing an empty list nobody can explain. Trackers are kept - see
  /// [qbitReconcileFilters].
  Future<void> reconcile({
    Set<String>? knownCategories,
    Set<String>? knownTags,
  }) async {
    final QbitFiltersConfig next = qbitReconcileFilters(
      state,
      knownCategories: knownCategories,
      knownTags: knownTags,
    );
    // Two schedules landing in one frame collapse: the second finds the
    // state already reconciled and writes nothing.
    if (next == state) {
      return;
    }
    await _write(next);
  }

  Future<void> _write(QbitFiltersConfig config) async {
    state = config;
    await _box?.put(_keyFor(instance.id), config.encode());
  }
}

/// [config] with the category and tag values the server no longer reports
/// dropped back to All.
///
/// [knownCategories] and [knownTags] carry what the server reports now -
/// both come from endpoints listing every configured name, empty ones
/// included, so an absence is proof. Null where that answer has not
/// arrived yet: a failed or still-loading fetch is not proof the entity is
/// gone, so the remembered value is kept. The client-side buckets -
/// 'uncategorized' and 'untagged' - never came from the server and always
/// survive.
///
/// Trackers are deliberately absent. `QbitTorrent.tracker` names the first
/// working tracker, not every configured one, so a tracker that goes quiet
/// for a moment vanishes from the torrent list while still being
/// configured; nothing here lists configured trackers globally. A
/// working-host snapshot is therefore not proof of deletion, and a
/// remembered tracker is kept - the pane's badge, empty state and Clear
/// filters button are what tell the user about it.
QbitFiltersConfig qbitReconcileFilters(
  QbitFiltersConfig config, {
  Set<String>? knownCategories,
  Set<String>? knownTags,
}) {
  String? keep(String? value, Set<String>? known, String bucket) {
    if (value == null || value == bucket) {
      return value;
    }
    if (known != null && !known.contains(value)) {
      return null;
    }
    return value;
  }

  return QbitFiltersConfig(
    status: config.status,
    category: keep(config.category, knownCategories, 'uncategorized'),
    tag: keep(config.tag, knownTags, 'untagged'),
    tracker: config.tracker,
  );
}

/// Whether a torrent belongs to the given status filter bucket.
///
/// The buckets align with the friendly-state mapping used by the torrent
/// list: every derivative state (stalled, queued, checking, forced,
/// allocating) lands in its Downloading/Seeding bucket, and Stopped covers
/// both the 4.x paused* and 5.x stopped* state names, so no torrent
/// vanishes when a filter is active. Shared by the list provider and the
/// filter drawer counts.
bool qbitStatusMatches(String status, QbitTorrent t) {
  switch (status) {
    case 'active':
      return t.state == 'downloading' ||
          t.state == 'uploading' ||
          t.state == 'forcedDL' ||
          t.state == 'forcedUP' ||
          t.state == 'metaDL';
    case 'downloading':
      return t.state == 'downloading' ||
          t.state == 'stalledDL' ||
          t.state == 'queuedDL' ||
          t.state == 'checkingDL' ||
          t.state == 'forcedDL' ||
          t.state == 'metaDL' ||
          t.state == 'allocating';
    case 'seeding':
      return t.state == 'uploading' ||
          t.state == 'stalledUP' ||
          t.state == 'queuedUP' ||
          t.state == 'checkingUP' ||
          t.state == 'forcedUP';
    case 'stopped':
      return t.state == 'pausedDL' ||
          t.state == 'pausedUP' ||
          t.state == 'stoppedDL' ||
          t.state == 'stoppedUP';
    case 'completed':
      return t.progress == 1.0;
    case 'errored':
      return t.state == 'error' || t.state == 'missingFiles';
    default:
      return true; // 'all'
  }
}

/// Splits qBittorrent's comma-separated `tags` string into trimmed,
/// non-empty tag names. qBit joins tags with ", ", so trimming matters.
List<String> qbitParseTags(String tags) => tags
    .split(',')
    .map((String s) => s.trim())
    .where((String s) => s.isNotEmpty)
    .toList();

/// Whether a torrent belongs to the given tag filter bucket.
///
/// 'untagged' matches torrents carrying no tags; any other value matches
/// torrents that carry that exact tag. Shared by the list provider and the
/// filter drawer counts.
bool qbitTagMatches(String tag, QbitTorrent t) {
  final List<String> tags = qbitParseTags(t.tags);
  if (tag == 'untagged') {
    return tags.isEmpty;
  }
  return tags.contains(tag);
}

/// Host of a tracker announce URL, or '' when there is nothing usable.
///
/// Only the host is ever surfaced. Private tracker announce URLs carry a
/// passkey in the path or query, so rendering the raw URL would put a
/// credential on screen and into any screenshot of the filter drawer.
String qbitTrackerHost(String announceUrl) {
  if (announceUrl.isEmpty) return '';
  final Uri? uri = Uri.tryParse(announceUrl.trim());
  return uri?.host.toLowerCase() ?? '';
}

/// Whether a torrent belongs to the given tracker filter bucket.
///
/// 'none' covers torrents qBittorrent reports no working tracker for; any
/// other value matches that tracker host exactly.
bool qbitTrackerMatches(String tracker, QbitTorrent t) {
  final String host = qbitTrackerHost(t.tracker);
  if (tracker == 'none') {
    return host.isEmpty;
  }
  return host == tracker;
}

/// Whether a torrent is private, read from its properties, or null where the
/// server has not said.
///
/// qBittorrent 5.0 onwards answers in `private`, which is null until a
/// magnet's metadata is in. 4.5.1 to 4.6 answer only in `is_private`, which
/// reads false for a torrent with no metadata, private or not, so that one
/// counts once the torrent has pieces to count. Anything older says nothing.
bool? qbitIsPrivate(QbitTorrentProperties properties) =>
    properties.private ??
    (properties.piecesNum > 0 ? properties.isPrivate : null);

/// The public addresses qBittorrent last saw itself at. Each is null where
/// the server never sent the field, which qBittorrent before 5.0 does not, and
/// empty while it has not learnt an address yet.
typedef QbitExternalAddresses = ({String? v4, String? v6});

/// Mutable per-instance `/sync/maindata` state: the response id, the parsed
/// model per torrent, and the server state.
class QbitSyncStore {
  int rid = 0;
  final Map<String, QbitTorrent> _models = <String, QbitTorrent>{};

  /// Kept whole because it arrives as a delta like the torrents: after the
  /// first reply, only the fields that changed are sent.
  final Map<String, dynamic> _serverState = <String, dynamic>{};
  Future<void> _tail = Future<void>.value();

  /// Whether any reply has carried a server state yet.
  bool get hasServerState => _serverState.isNotEmpty;

  /// From `last_external_address_v4` and `_v6` in the server state.
  QbitExternalAddresses get externalAddresses => (
        v4: _serverState['last_external_address_v4'] as String?,
        v6: _serverState['last_external_address_v6'] as String?,
      );

  /// Fetches the delta since [rid] and merges it. Calls run one after
  /// another: a refresh fired while a fetch is in flight (pull-to-refresh, the
  /// invalidate after an action) would otherwise go out with the same [rid],
  /// and a reply landing out of order would overwrite newer fields with older
  /// ones and wind [rid] back.
  Future<List<QbitTorrent>> sync(QbittorrentClient client) {
    final Future<List<QbitTorrent>> run =
        _tail.then((_) async => apply(await client.getMainData(rid)));
    _tail = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  /// Merges one maindata response and returns the resulting torrent list.
  /// Only torrents present in the delta are re-parsed. A patch is merged over
  /// the stored model's own JSON rather than over the server's raw row, so
  /// the store holds only the fields the model keeps - not the ~60 keys
  /// (paths, info hashes) qBittorrent sends per torrent, for every torrent,
  /// for as long as the app runs.
  ///
  /// A response that fails to merge part way resets [rid] to 0 before
  /// rethrowing. Left alone, [rid] would still name the last reply that
  /// merged, so the server would send the same changes again: on top of a
  /// half-merged list, and most likely failing on the same entry every time.
  /// Asking with 0 gets the full list instead, which starts the store over.
  List<QbitTorrent> apply(Map<String, dynamic> data) {
    try {
      if (data['full_update'] == true) {
        _models.clear();
        _serverState.clear();
      }
      final Object? serverState = data['server_state'];
      if (serverState is Map<String, dynamic>) {
        _serverState.addAll(serverState);
      }
      final Map<String, dynamic> patches =
          (data['torrents'] as Map<String, dynamic>?) ?? <String, dynamic>{};
      for (final MapEntry<String, dynamic> e in patches.entries) {
        _models[e.key] = QbitTorrent.fromJson(<String, dynamic>{
          ...?_models[e.key]?.toJson(),
          'hash': e.key,
          ...e.value as Map<String, dynamic>,
        });
      }
      final List<dynamic> removed =
          (data['torrents_removed'] as List<dynamic>?) ?? <dynamic>[];
      for (final dynamic hash in removed) {
        _models.remove(hash as String);
      }
      rid = (data['rid'] as num?)?.toInt() ?? rid;
    } catch (_) {
      rid = 0;
      rethrow;
    }
    return _models.values.toList();
  }
}

/// Deliberately NOT autoDispose, so re-entering the screen resumes delta
/// sync - its first fetch is a small delta rather than the full list again.
final qbitSyncStoreProvider =
    Provider.family<QbitSyncStore, Instance>((ref, instance) {
  return QbitSyncStore();
});

/// All torrents for an instance. Polls every [qbitListPollInterval] while
/// watched (autoDispose); each poll fetches only the delta since the last one
/// via `/sync/maindata`, so large instances don't re-download the full list
/// every tick.
final qbitRawTorrentsProvider =
    FutureProvider.autoDispose.family<List<QbitTorrent>, Instance>((
  Ref ref,
  Instance instance,
) {
  final QbitSyncStore store = ref.watch(qbitSyncStoreProvider(instance));
  return ref.polled(qbitListPollInterval(instance), () async {
    final QbittorrentClient client =
        await ref.watch(qbittorrentClientProvider(instance).future);
    return store.sync(client);
  });
});

/// What qBittorrent reports as its own public addresses. It rides on the
/// torrent list's polling, since both come from the same `/sync/maindata`
/// reply.
///
/// Once a reply has carried a server state, the store's copy is the answer
/// even while the latest poll is loading or has failed: the address a server
/// last reported is still the best one there is, and one failed poll should
/// not blank the rows until the next good one.
final qbitExternalAddressesProvider = Provider.autoDispose
    .family<AsyncValue<QbitExternalAddresses>, Instance>((ref, instance) {
  final QbitSyncStore store = ref.watch(qbitSyncStoreProvider(instance));
  final AsyncValue<List<QbitTorrent>> torrents =
      ref.watch(qbitRawTorrentsProvider(instance));
  if (store.hasServerState) {
    return AsyncData<QbitExternalAddresses>(store.externalAddresses);
  }
  return torrents.whenData((List<QbitTorrent> _) => store.externalAddresses);
});

final qbitSearchProvider =
    StateProvider.autoDispose.family<String, Instance>((ref, instance) => '');

/// All torrents for an instance, sorted by the active [qbitSortProvider]
/// and filtered by [qbitSearchProvider].
final qbitTorrentsProvider = Provider.autoDispose
    .family<AsyncValue<List<QbitTorrent>>, Instance>((ref, instance) {
  final AsyncValue<List<QbitTorrent>> rawAsync =
      ref.watch(qbitRawTorrentsProvider(instance));
  final QbitSortConfig sortConfig = ref.watch(qbitSortProvider(instance));
  final String searchQuery =
      ref.watch(qbitSearchProvider(instance)).toLowerCase();

  final QbitFiltersConfig filters = ref.watch(qbitFiltersProvider(instance));
  final String? statusFilter = filters.status;
  final String? categoryFilter = filters.category;
  final String? tagFilter = filters.tag;
  final String? trackerFilter = filters.tracker;

  return rawAsync.whenData((List<QbitTorrent> raw) {
    final List<QbitTorrent> torrents = List<QbitTorrent>.of(raw);

    if (searchQuery.isNotEmpty) {
      torrents.retainWhere(
        (QbitTorrent t) => t.name.toLowerCase().contains(searchQuery),
      );
    }

    if (statusFilter != null && statusFilter != 'all') {
      torrents.retainWhere(
        (QbitTorrent t) => qbitStatusMatches(statusFilter, t),
      );
    }

    if (categoryFilter != null) {
      if (categoryFilter == 'uncategorized') {
        torrents.retainWhere((QbitTorrent t) => t.category.isEmpty);
      } else {
        torrents.retainWhere((QbitTorrent t) => t.category == categoryFilter);
      }
    }

    if (tagFilter != null) {
      torrents.retainWhere((QbitTorrent t) => qbitTagMatches(tagFilter, t));
    }

    if (trackerFilter != null) {
      torrents.retainWhere(
        (QbitTorrent t) => qbitTrackerMatches(trackerFilter, t),
      );
    }

    return sortQbitTorrents(torrents, sortConfig);
  });
});

/// Unqueued torrents report priority <= 0 (qBittorrent uses 1-based queue
/// priorities when queueing is enabled; <= 0 means not queued or queueing
/// disabled). We push them to the end of a queue sort so that active queue
/// positions (1, 2, 3...) appear first.
int qbitQueueRank(QbitTorrent t) => t.priority <= 0 ? 1 << 30 : t.priority;

/// Sorts a qBittorrent torrent list according to [sortConfig].
/// Extracted from provider for direct unit testing.
List<QbitTorrent> sortQbitTorrents(
  List<QbitTorrent> torrents,
  QbitSortConfig sortConfig,
) {
  final List<QbitTorrent> out = List<QbitTorrent>.of(torrents);
  out.sort((QbitTorrent a, QbitTorrent b) {
    int cmp = 0;
    switch (sortConfig.field) {
      case QbitSortField.addedOn:
        cmp = a.addedOn.compareTo(b.addedOn);
      case QbitSortField.name:
        cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      case QbitSortField.size:
        cmp = a.size.compareTo(b.size);
      case QbitSortField.progress:
        cmp = a.progress.compareTo(b.progress);
      case QbitSortField.status:
        cmp = a.state.compareTo(b.state);
      case QbitSortField.seeds:
        cmp = a.numSeeds.compareTo(b.numSeeds);
      case QbitSortField.peers:
        cmp = a.numLeechs.compareTo(b.numLeechs);
      case QbitSortField.dlSpeed:
        cmp = a.dlspeed.compareTo(b.dlspeed);
      case QbitSortField.upSpeed:
        cmp = a.upspeed.compareTo(b.upspeed);
      case QbitSortField.eta:
        cmp = a.eta.compareTo(b.eta);
      case QbitSortField.ratio:
        cmp = a.ratio.compareTo(b.ratio);
      case QbitSortField.queue:
        cmp = qbitQueueRank(a).compareTo(qbitQueueRank(b));
      case QbitSortField.category:
        cmp = a.category.compareTo(b.category);
      case QbitSortField.completedOn:
        cmp = a.completionOn.compareTo(b.completionOn);
      case QbitSortField.sessionDl:
        cmp = a.downloadedSession.compareTo(b.downloadedSession);
      case QbitSortField.sessionUp:
        cmp = a.uploadedSession.compareTo(b.uploadedSession);
    }
    if (cmp == 0) {
      cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }
    return sortConfig.ascending ? cmp : -cmp;
  });
  return out;
}

/// Global transfer stats for an instance. Polls with the list.
final qbitTransferProvider =
    FutureProvider.autoDispose.family<QbitTransferInfo, Instance>((
  Ref ref,
  Instance instance,
) {
  return ref.polled(qbitListPollInterval(instance), () async {
    final QbittorrentClient client =
        await ref.watch(qbittorrentClientProvider(instance).future);
    return client.getTransferInfo();
  });
});

/// Categories on an instance mapped to the save path each defines, empty
/// where a category leaves it to the server default. Fetched on demand (no
/// polling - categories rarely change).
final qbitCategoryPathsProvider =
    FutureProvider.autoDispose.family<Map<String, String>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final QbittorrentClient client =
      await ref.watch(qbittorrentClientProvider(instance).future);
  return client.getCategories();
});

/// Category names defined on an instance (sorted).
///
/// Derived from [qbitCategoryPathsProvider] rather than fetching again, so the
/// callers that only want names cost no extra request.
final qbitCategoriesProvider =
    FutureProvider.autoDispose.family<List<String>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final Map<String, String> paths =
      await ref.watch(qbitCategoryPathsProvider(instance).future);
  return paths.keys.toList()..sort();
});

/// Tag names defined on an instance. Fetched on demand for the tag picker.
final qbitTagsProvider =
    FutureProvider.autoDispose.family<List<String>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final QbittorrentClient client =
      await ref.watch(qbittorrentClientProvider(instance).future);
  return client.getTags();
});

/// Detailed properties for one torrent, keyed by (instance, hash).
final qbitPropertiesProvider = FutureProvider.autoDispose
    .family<QbitTorrentProperties, (Instance, String)>((
  Ref ref,
  (Instance, String) key,
) {
  return ref.polled(qbitDetailPollInterval, () async {
    final (Instance instance, String hash) = key;
    final QbittorrentClient client =
        await ref.watch(qbittorrentClientProvider(instance).future);
    return client.getProperties(hash);
  });
});

/// File list for one torrent, keyed by (instance, hash).
final qbitFilesProvider =
    FutureProvider.autoDispose.family<List<QbitFile>, (Instance, String)>((
  Ref ref,
  (Instance, String) key,
) {
  return ref.polled(qbitDetailPollInterval, () async {
    final (Instance instance, String hash) = key;
    final QbittorrentClient client =
        await ref.watch(qbittorrentClientProvider(instance).future);
    return client.getFiles(hash);
  });
});

/// Tracker list for one torrent, keyed by (instance, hash).
final qbitTrackersProvider =
    FutureProvider.autoDispose.family<List<QbitTracker>, (Instance, String)>((
  Ref ref,
  (Instance, String) key,
) {
  return ref.polled(qbitDetailPollInterval, () async {
    final (Instance instance, String hash) = key;
    final QbittorrentClient client =
        await ref.watch(qbittorrentClientProvider(instance).future);
    return client.getTrackers(hash);
  });
});

/// Holds the set of currently selected torrent hashes for multi-select actions.
final qbitSelectionProvider =
    StateProvider.autoDispose.family<Set<String>, Instance>((
  Ref ref,
  Instance instance,
) {
  return <String>{};
});

/// Peers list for one torrent, keyed by (instance, hash).
final qbitPeersProvider =
    FutureProvider.autoDispose.family<List<QbitPeer>, (Instance, String)>((
  Ref ref,
  (Instance, String) key,
) {
  return ref.polled(qbitDetailPollInterval, () async {
    final (Instance instance, String hash) = key;
    final QbittorrentClient client =
        await ref.watch(qbittorrentClientProvider(instance).future);
    return client.getPeers(hash);
  });
});

/// Active bottom tab index for qBittorrent home (0: Home, 1: Settings).
final qbitActiveTabBarIndexProvider =
    StateProvider.family<int, Instance>((Ref ref, Instance instance) => 0);

/// Bottom nav bar visibility for qBittorrent home.
final qbitBottomNavVisibleProvider =
    StateProvider.family<bool, Instance>((Ref ref, Instance instance) => true);

/// Scroll-to-top trigger for qBittorrent tabs.
final qbitHomeScrollToTopProvider = StateProvider.family<int, (Instance, int)>(
  (Ref ref, (Instance, int) key) => 0,
);

/// qBittorrent application version provider.
final qbitAppVersionProvider =
    FutureProvider.family<String, Instance>((Ref ref, Instance instance) async {
  final QbittorrentClient client =
      await ref.watch(qbittorrentClientProvider(instance).future);
  return client.getAppVersion();
});

/// qBittorrent web API version provider.
final qbitApiVersionProvider =
    FutureProvider.family<String, Instance>((Ref ref, Instance instance) async {
  final QbittorrentClient client =
      await ref.watch(qbittorrentClientProvider(instance).future);
  return client.getApiVersion();
});

/// qBittorrent global preferences provider.
final qbitPreferencesProvider =
    FutureProvider.family<Map<String, dynamic>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final QbittorrentClient client =
      await ref.watch(qbittorrentClientProvider(instance).future);
  return client.getPreferences();
});

/// qBittorrent alternative speed limits enabled provider.
final qbitAltSpeedModeProvider =
    FutureProvider.family<bool, Instance>((Ref ref, Instance instance) async {
  final QbittorrentClient client =
      await ref.watch(qbittorrentClientProvider(instance).future);
  final int mode = await client.getSpeedLimitsMode();
  return mode == 1;
});

/// qBittorrent available network interfaces provider.
final qbitNetworkInterfacesProvider =
    FutureProvider.family<List<Map<String, String>>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final QbittorrentClient client =
      await ref.watch(qbittorrentClientProvider(instance).future);
  return client.getNetworkInterfaces();
});

/// qBittorrent available network interface addresses provider.
final qbitNetworkInterfaceAddressesProvider =
    FutureProvider.family<List<String>, (Instance, String?)>((
  Ref ref,
  (Instance, String?) arg,
) async {
  final (Instance instance, String? iface) = arg;
  final QbittorrentClient client =
      await ref.watch(qbittorrentClientProvider(instance).future);
  return client.getNetworkInterfaceAddresses(iface: iface);
});

/// qBittorrent main log messages provider.
final qbitLogsProvider =
    FutureProvider.family.autoDispose<List<QbitLogEntry>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final QbittorrentClient client =
      await ref.watch(qbittorrentClientProvider(instance).future);
  return client.getLogs();
});
