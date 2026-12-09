import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:meta/meta.dart';

import 'models/rtorrent_activity.dart';
import 'models/rtorrent_detail.dart';
import 'models/rtorrent_settings.dart';
import 'models/rtorrent_times.dart';
import 'models/rtorrent_torrent.dart';
import 'rtorrent_api.dart';

/// How often the torrent list and global counters refresh while an rTorrent
/// screen is visible.
const Duration rtorrentListPollInterval = Duration(seconds: 3);

/// Per-torrent files, trackers and peers move far more slowly.
const Duration rtorrentSlowPollInterval = Duration(seconds: 10);

/// A [RtorrentApi] for an instance, over the shared `instanceDioProvider`.
///
/// rTorrent has no session to keep, so this holds no state - any HTTP Basic
/// credentials are attached by the shared [AuthInterceptor], and omitted
/// entirely when none are configured.
final rtorrentApiProvider = FutureProvider.family<RtorrentApi, Instance>((
  Ref ref,
  Instance instance,
) async {
  final Dio dio = await ref.watch(instanceDioProvider(instance).future);
  return RtorrentApi(dio);
});

/// Which torrents the list is narrowed to.
@immutable
class RtorrentFilter {
  const RtorrentFilter({this.status, this.label = '', this.query = ''});

  /// Null means every status.
  final RtorrentStatus? status;

  /// Empty means every label; [rtorrentNoLabel] means torrents without one.
  final String label;

  /// Text the torrent name must contain, ignoring case. Blank means any name.
  final String query;

  bool get isActive =>
      status != null || label.isNotEmpty || query.trim().isNotEmpty;

  RtorrentFilter copyWith({
    RtorrentStatus? status,
    bool clearStatus = false,
    String? label,
    String? query,
  }) =>
      RtorrentFilter(
        status: clearStatus ? null : (status ?? this.status),
        label: label ?? this.label,
        query: query ?? this.query,
      );

  @override
  bool operator ==(Object other) =>
      other is RtorrentFilter &&
      other.status == status &&
      other.label == label &&
      other.query == query;

  @override
  int get hashCode => Object.hash(status, label, query);
}

/// The label filter value that keeps only torrents without a label. A
/// character no real label can start with, so it never collides with one.
const String rtorrentNoLabel = '\u0000no-label';

final rtorrentFilterProvider =
    StateProvider.family<RtorrentFilter, Instance>((Ref ref, Instance _) {
  return const RtorrentFilter();
});

/// What the torrent list is ordered by.
enum RtorrentSortField {
  name,
  size,
  progress,
  status,
  downSpeed,
  upSpeed,
  ratio,
  priority,
}

extension RtorrentSortFieldX on RtorrentSortField {
  String get displayName => switch (this) {
        RtorrentSortField.name => 'Name',
        RtorrentSortField.size => 'Size',
        RtorrentSortField.progress => 'Progress',
        RtorrentSortField.status => 'Status',
        RtorrentSortField.downSpeed => 'Down speed',
        RtorrentSortField.upSpeed => 'Up speed',
        RtorrentSortField.ratio => 'Ratio',
        RtorrentSortField.priority => 'Priority',
      };
}

final rtorrentSortFieldProvider =
    StateProvider.family<RtorrentSortField, Instance>((
  Ref ref,
  Instance _,
) {
  return RtorrentSortField.name;
});

final rtorrentSortDescendingProvider =
    StateProvider.family<bool, Instance>((Ref ref, Instance _) => false);

/// Every torrent on the instance, unfiltered. This is the polling provider and
/// the one other features should watch.
///
/// Kept separate from [rtorrentTorrentsProvider] so the dashboard widget and the
/// Activity feed see the whole list instead of inheriting whatever filter the
/// user last chose on the rTorrent screen.
final rtorrentRawTorrentsProvider =
    FutureProvider.autoDispose.family<List<RtorrentTorrent>, Instance>(
  (
    Ref ref,
    Instance instance,
  ) =>
      ref.polled(rtorrentListPollInterval, () async {
    final RtorrentApi api =
        await ref.watch(rtorrentApiProvider(instance).future);
    return api.getTorrents();
  }),
);

/// The list as the rTorrent screen shows it: filtered and sorted. Derives from
/// [rtorrentRawTorrentsProvider] and adds no traffic of its own.
final rtorrentTorrentsProvider =
    FutureProvider.autoDispose.family<List<RtorrentTorrent>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final List<RtorrentTorrent> all =
      await ref.watch(rtorrentRawTorrentsProvider(instance).future);
  final RtorrentFilter filter = effectiveRtorrentFilter(
    ref.watch(rtorrentFilterProvider(instance)),
    all,
  );
  final RtorrentSortField sort = ref.watch(rtorrentSortFieldProvider(instance));
  final bool descending = ref.watch(rtorrentSortDescendingProvider(instance));
  return sortRtorrentTorrents(
    filterRtorrentTorrents(all, filter),
    sort,
    descending: descending,
  );
});

/// Global counters and limits.
final rtorrentGlobalProvider =
    FutureProvider.autoDispose.family<RtorrentGlobal, Instance>(
  (
    Ref ref,
    Instance instance,
  ) =>
      ref.polled(rtorrentListPollInterval, () async {
    final RtorrentApi api =
        await ref.watch(rtorrentApiProvider(instance).future);
    return api.getGlobal();
  }),
);

/// Files, trackers and peers for one torrent, keyed by instance + hash.
@immutable
class RtorrentDetailArgs {
  const RtorrentDetailArgs(this.instance, this.hash);

  final Instance instance;
  final String hash;

  @override
  bool operator ==(Object other) =>
      other is RtorrentDetailArgs &&
      other.instance == instance &&
      other.hash == hash;

  @override
  int get hashCode => Object.hash(instance, hash);
}

final rtorrentDetailProvider =
    FutureProvider.autoDispose.family<RtorrentDetail, RtorrentDetailArgs>(
  (
    Ref ref,
    RtorrentDetailArgs args,
  ) =>
      ref.polled(rtorrentSlowPollInterval, () async {
    final RtorrentApi api =
        await ref.watch(rtorrentApiProvider(args.instance).future);
    return api.getDetail(args.hash);
  }),
);

/// When a torrent was added and last started. Its own provider so that a
/// failure here only blanks those two values, never the whole detail screen.
final rtorrentTimesProvider =
    FutureProvider.autoDispose.family<RtorrentTimes, RtorrentDetailArgs>(
  (
    Ref ref,
    RtorrentDetailArgs args,
  ) =>
      ref.polled(rtorrentSlowPollInterval, () async {
    final RtorrentApi api =
        await ref.watch(rtorrentApiProvider(args.instance).future);
    return api.getTimes(args.hash);
  }),
);

/// One torrent out of the polled list, so a detail screen keeps updating
/// without a second round trip.
final rtorrentTorrentProvider =
    FutureProvider.autoDispose.family<RtorrentTorrent?, RtorrentDetailArgs>((
  Ref ref,
  RtorrentDetailArgs args,
) async {
  final List<RtorrentTorrent> all =
      await ref.watch(rtorrentRawTorrentsProvider(args.instance).future);
  for (final RtorrentTorrent t in all) {
    if (t.hash == args.hash) return t;
  }
  return null;
});

/// Narrows a torrent list by status and label.
List<RtorrentTorrent> filterRtorrentTorrents(
  List<RtorrentTorrent> torrents,
  RtorrentFilter filter,
) {
  final String query = filter.query.trim().toLowerCase();
  return torrents
      .where(
        (RtorrentTorrent t) =>
            (filter.status == null || t.status == filter.status) &&
            (filter.label.isEmpty ||
                (filter.label == rtorrentNoLabel
                    ? t.label.isEmpty
                    : t.label == filter.label)) &&
            (query.isEmpty || t.name.toLowerCase().contains(query)),
      )
      .toList();
}

/// The torrents picked for a bulk action, by hash. Kept like the filter, so
/// it survives opening a torrent and coming back.
final rtorrentSelectionProvider =
    StateProvider.family<Set<String>, Instance>((Ref ref, Instance _) => const <String>{});

/// [selected] without the hashes no longer in [all]. Returns [selected]
/// itself when nothing went away, so a caller can skip writing it back.
Set<String> pruneRtorrentSelection(
  Set<String> selected,
  List<RtorrentTorrent> all,
) {
  final Set<String> present = <String>{for (final RtorrentTorrent t in all) t.hash};
  if (selected.every(present.contains)) return selected;
  return <String>{for (final String h in selected) if (present.contains(h)) h};
}

/// [selected] with [hash] added, or removed if it was there.
Set<String> toggleRtorrentSelection(Set<String> selected, String hash) =>
    selected.contains(hash)
        ? <String>{for (final String h in selected) if (h != hash) h}
        : <String>{...selected, hash};

/// The folder rTorrent downloads to when none is given, shown as the add
/// sheet's hint.
final rtorrentDefaultDirectoryProvider =
    FutureProvider.autoDispose.family<String, Instance>((Ref ref, Instance instance) async {
  final RtorrentApi api = await ref.watch(rtorrentApiProvider(instance).future);
  return api.defaultDirectory();
});

/// Folders the current torrents live in, to offer when adding one: a
/// multi-file torrent's own folder is dropped so its parent is offered, the
/// most used first, at most [max].
List<String> rtorrentFolderSuggestions(
  List<RtorrentTorrent> all, {
  int max = 6,
}) {
  final Map<String, int> uses = <String, int>{};
  for (final RtorrentTorrent t in all) {
    String dir = t.directory;
    while (dir.length > 1 && dir.endsWith('/')) {
      dir = dir.substring(0, dir.length - 1);
    }
    final String own = '/${t.name}';
    if (t.name.isNotEmpty && dir.endsWith(own) && dir.length > own.length) {
      dir = dir.substring(0, dir.length - own.length);
    }
    if (dir.isEmpty) continue;
    uses[dir] = (uses[dir] ?? 0) + 1;
  }
  final List<String> out = uses.keys.toList()
    ..sort((String a, String b) {
      final int byUse = uses[b]!.compareTo(uses[a]!);
      return byUse != 0 ? byUse : a.compareTo(b);
    });
  return out.take(max).toList();
}

/// rTorrent's runtime settings for the Settings tab. Not polled: they only
/// change when someone changes them.
final rtorrentSettingsProvider =
    FutureProvider.autoDispose.family<RtorrentSettings, Instance>((Ref ref, Instance instance) async {
  final RtorrentApi api = await ref.watch(rtorrentApiProvider(instance).future);
  return api.getSettings();
});

/// Each torrent's finish and add times, polled slowly on their own so the
/// list's faster refresh does not ask for them again.
final rtorrentActivityTimesProvider = FutureProvider.autoDispose
    .family<({bool hasTimes, Map<String, ({int finished, int added})> times}), Instance>(
  (Ref ref, Instance instance) => ref.polled(rtorrentSlowPollInterval, () async {
    final RtorrentApi api = await ref.watch(rtorrentApiProvider(instance).future);
    return api.getActivityTimes();
  }),
);

/// The Activity tab: errors from the list, and a timeline from each
/// torrent's finish and add times.
final rtorrentActivityProvider =
    FutureProvider.autoDispose.family<RtorrentActivity, Instance>((Ref ref, Instance instance) async {
  // Both are watched before either is awaited: a watch after an await can
  // land on a provider that was disposed meanwhile.
  final Future<List<RtorrentTorrent>> list =
      ref.watch(rtorrentRawTorrentsProvider(instance).future);
  final Future<({bool hasTimes, Map<String, ({int finished, int added})> times})> times =
      ref.watch(rtorrentActivityTimesProvider(instance).future);
  final ({bool hasTimes, Map<String, ({int finished, int added})> times}) t = await times;
  return buildRtorrentActivity(await list, t.times, hasTimes: t.hasTimes);
});

/// How many torrents are in each status. Every status is a key, so a menu
/// built from it lists them all and the counts add up to the whole list.
Map<RtorrentStatus, int> rtorrentStatusCounts(List<RtorrentTorrent> torrents) {
  final Map<RtorrentStatus, int> out = <RtorrentStatus, int>{
    for (final RtorrentStatus s in RtorrentStatus.values) s: 0,
  };
  for (final RtorrentTorrent t in torrents) {
    out[t.status] = out[t.status]! + 1;
  }
  return out;
}

/// [filter] as it can actually apply to [all]: a label that no torrent carries
/// any more (its last torrent was removed or relabelled) falls back to every
/// label, so the list cannot sit empty behind a chip that no longer exists.
RtorrentFilter effectiveRtorrentFilter(
  RtorrentFilter filter,
  List<RtorrentTorrent> all,
) {
  if (filter.label.isEmpty) return filter;
  if (filter.label == rtorrentNoLabel) {
    // The "No label" chip only exists while there are both labelled and
    // unlabelled torrents; once it is gone, so is the filter it set.
    final bool chipShown = all.any((RtorrentTorrent t) => t.label.isEmpty) &&
        all.any((RtorrentTorrent t) => t.label.isNotEmpty);
    return chipShown ? filter : filter.copyWith(label: '');
  }
  final bool present = all.any((RtorrentTorrent t) => t.label == filter.label);
  return present ? filter : filter.copyWith(label: '');
}

/// Sorts a torrent list. Pulled out of the provider so it is directly testable.
List<RtorrentTorrent> sortRtorrentTorrents(
  List<RtorrentTorrent> torrents,
  RtorrentSortField field, {
  required bool descending,
}) {
  final List<RtorrentTorrent> out = List<RtorrentTorrent>.of(torrents);
  int compare(RtorrentTorrent a, RtorrentTorrent b) => switch (field) {
        RtorrentSortField.name =>
          a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        RtorrentSortField.size => a.sizeBytes.compareTo(b.sizeBytes),
        RtorrentSortField.progress => a.progress.compareTo(b.progress),
        RtorrentSortField.status => a.status.index.compareTo(b.status.index),
        RtorrentSortField.downSpeed => a.downRate.compareTo(b.downRate),
        RtorrentSortField.upSpeed => a.upRate.compareTo(b.upRate),
        RtorrentSortField.ratio => a.ratioPerMille.compareTo(b.ratioPerMille),
        RtorrentSortField.priority => a.priority.compareTo(b.priority),
      };
  out.sort(
    descending
        ? (RtorrentTorrent a, RtorrentTorrent b) => compare(b, a)
        : compare,
  );
  return out;
}

/// The labels present on the instance, for the filter sheet.
///
/// rTorrent has no label registry - ruTorrent just writes a string into
/// `d.custom1` - so the set is whatever the torrents themselves carry.
List<String> rtorrentLabels(List<RtorrentTorrent> torrents) {
  final Set<String> out = <String>{};
  for (final RtorrentTorrent t in torrents) {
    if (t.label.isNotEmpty) out.add(t.label);
  }
  final List<String> sorted = out.toList()
    ..sort((String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return sorted;
}
