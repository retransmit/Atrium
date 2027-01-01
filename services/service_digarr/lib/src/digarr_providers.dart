import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;

import 'digarr_api.dart';
import 'models/digarr_models.dart';

final digarrApiProvider =
    FutureProvider.autoDispose.family<DigarrApi, Instance>(
  (Ref ref, Instance instance) async {
    final Dio dio = await ref.watch(instanceDioProvider(instance).future);
    return DigarrApi(dio);
  },
  retry: (int _, Object _) => null,
);

/// How many recommendations wait for a decision, for the dashboard card.
final digarrPendingCountProvider =
    FutureProvider.autoDispose.family<int, Instance>(
  (Ref ref, Instance instance) =>
      ref.polled(const Duration(minutes: 1), () async {
    final DigarrApi api = await ref.watch(digarrApiProvider(instance).future);
    return api.getPendingCount();
  }),
  retry: (int _, Object _) => null,
);

/// Whether a scan is running: asked every few seconds while one is, and
/// twice a minute otherwise, in case one is started elsewhere.
final digarrScanStatusProvider =
    FutureProvider.autoDispose.family<DigarrScanStatus, Instance>(
  (Ref ref, Instance instance) async {
    try {
      final DigarrApi api =
          await ref.watch(digarrApiProvider(instance).future);
      final DigarrScanStatus status = await api.getScanStatus();
      ref.pollEvery(Duration(seconds: status.active ? 3 : 30));
      return status;
    } on Object {
      ref.pollEvery(const Duration(minutes: 1));
      rethrow;
    }
  },
  retry: (int _, Object _) => null,
);

/// The pending recommendations loaded so far.
class DigarrPending {
  const DigarrPending({
    this.items = const <DigarrRecommendation>[],
    this.hasMore = false,
    this.busy = const <int>{},
    this.failures = const <int, String>{},
    this.refusals = const <int, String>{},
  });

  final List<DigarrRecommendation> items;
  final bool hasMore;

  /// How many were read from the server. Failed ones are kept beside them.
  int get loaded => items.length - failures.length;

  /// Whether [hasMore] can be met, or has to wait until some are decided.
  bool get canLoadMore => hasMore && loaded < DigarrApi.maxPageSize;

  /// Whether nothing is listed although the server has more.
  bool get needsPage => items.isEmpty && hasMore;

  /// The recommendations whose approval or rejection is still on its way.
  final Set<int> busy;

  /// Why an approval failed, by recommendation. Digarr no longer counts
  /// these as pending, but they stay listed here so the reason can be read
  /// and the approval tried again.
  final Map<int, String> failures;

  /// Why Digarr turned a decision down, by recommendation, such as a
  /// read-only token. These are still pending and count as [loaded].
  final Map<int, String> refusals;

  DigarrPending copyWith({
    List<DigarrRecommendation>? items,
    bool? hasMore,
    Set<int>? busy,
    Map<int, String>? failures,
    Map<int, String>? refusals,
  }) =>
      DigarrPending(
        items: items ?? this.items,
        hasMore: hasMore ?? this.hasMore,
        busy: busy ?? this.busy,
        failures: failures ?? this.failures,
        refusals: refusals ?? this.refusals,
      );

  /// This list with [page] read in its place. Cards with a decision on its
  /// way stay, and so do failures and refusals unless [keepReason] says no.
  DigarrPending replacedBy(
    DigarrRecommendationPage page, {
    bool Function(int id, String reason)? keepReason,
  }) {
    final Set<int> read = <int>{
      for (final DigarrRecommendation item in page.items) item.id,
    };
    bool keep(MapEntry<int, String> e) =>
        busy.contains(e.key) || (keepReason?.call(e.key, e.value) ?? true);
    final Map<int, String> kept = <int, String>{
      for (final MapEntry<int, String> f in failures.entries)
        // One that is listed again was put back to pending.
        if (!read.contains(f.key) && keep(f)) f.key: f.value,
    };
    final List<DigarrRecommendation> listed = <DigarrRecommendation>[
      for (final DigarrRecommendation item in items)
        if (!read.contains(item.id) &&
            (busy.contains(item.id) || kept.containsKey(item.id)))
          item,
      ...page.items,
    ];
    final Set<int> ids = <int>{
      for (final DigarrRecommendation item in listed) item.id,
    };
    return DigarrPending(
      items: listed,
      hasMore: page.hasMore,
      busy: busy,
      failures: kept,
      refusals: <int, String>{
        for (final MapEntry<int, String> r in refusals.entries)
          if (ids.contains(r.key) && keep(r)) r.key: r.value,
      },
    );
  }
}

class DigarrPendingNotifier extends AsyncNotifier<DigarrPending> {
  DigarrPendingNotifier(this.instance);

  final Instance instance;

  /// Goes up whenever a decision finishes or the list is replaced. A list
  /// read across such a change may hold what was just decided, so it is read
  /// again.
  int _revision = 0;

  /// Held while a decision is on its way or a failure waits to be read.
  /// Leaving the screen must not lose either: an approval can take a minute,
  /// and once it failed Digarr does not list the item as pending any more.
  KeepAliveLink? _hold;

  @override
  Future<DigarrPending> build() async {
    // A rebuild drops the old hold. New proxy settings cause one, and what
    // was held for has to outlast it.
    _hold = null;
    _holdFor(state.value);
    final DigarrApi api = await ref.watch(digarrApiProvider(instance).future);
    while (true) {
      final int before = _revision;
      final DigarrRecommendationPage page = await api.getPending();
      if (!ref.mounted) return const DigarrPending().replacedBy(page);
      if (before != _revision) continue;
      _revision++;
      final DigarrPending next =
          (state.value ?? const DigarrPending()).replacedBy(page);
      _holdFor(next);
      return next;
    }
  }

  /// Reads the list again, as far as it was loaded. Cards with a decision on
  /// its way stay, and failures and refusals too with [keepFailures].
  Future<void> refresh({bool keepFailures = false}) async {
    final DigarrPending? before = state.value;
    if (before == null) {
      ref.invalidateSelf();
      await future;
      return;
    }
    await _reload(
      // A reason that arrived during this refresh has not been seen yet.
      keepReason: (int id, String reason) =>
          keepFailures ||
          !(identical(before.failures[id], reason) ||
              identical(before.refusals[id], reason)),
    );
  }

  /// Lists one page more.
  Future<void> loadMore() => _reload(extra: DigarrApi.pageSize);

  /// Reads the list from its top, [extra] items further than it is loaded.
  ///
  /// The top moves with every decision and every scan, here or elsewhere, so
  /// an offset counted from the loaded items would skip some. One answer
  /// holds [DigarrApi.maxPageSize] at most, and the list stops there.
  Future<void> _reload({
    int extra = 0,
    bool Function(int id, String reason)? keepReason,
  }) async {
    final DigarrApi api = await ref.read(digarrApiProvider(instance).future);
    while (true) {
      if (!ref.mounted) return;
      // The list is being built anew, and would replace what is read here.
      if (state.isLoading) {
        await future;
        return;
      }
      final DigarrPending? now = state.value;
      if (now == null) return;
      final int before = _revision;
      final DigarrRecommendationPage page = await api.getPending(
        limit: (now.loaded + extra)
            .clamp(DigarrApi.pageSize, DigarrApi.maxPageSize),
      );
      if (!ref.mounted) return;
      if (before != _revision) continue;
      _revision++;
      _update((DigarrPending p) => p.replacedBy(page, keepReason: keepReason));
      return;
    }
  }

  /// Approves [item] and returns what Digarr did with it. It leaves the
  /// list unless no target took it.
  Future<DigarrApproval> approve(DigarrRecommendation item) =>
      _decide(item, (DigarrApi api) async {
        final DigarrApproval approval = await api.approve(item.id);
        return (
          approval,
          approval.status == DigarrApprovalStatus.failed
              ? approval.describe(item)
              : null,
        );
      });

  Future<void> reject(DigarrRecommendation item) =>
      _decide(item, (DigarrApi api) async {
        await api.reject(item.id);
        return (null, null);
      });

  /// Runs one decision. The second value [send] returns is why the item has
  /// to stay listed, or null when it is done with.
  Future<T> _decide<T>(
    DigarrRecommendation item,
    Future<(T, String?)> Function(DigarrApi api) send,
  ) async {
    _update(
      (DigarrPending p) => p.copyWith(
        busy: <int>{...p.busy, item.id},
        refusals: <int, String>{...p.refusals}..remove(item.id),
      ),
    );
    try {
      final DigarrApi api = await ref.read(digarrApiProvider(instance).future);
      final (T result, String? failure) = await send(api);
      _settle(item.id, failure);
      return result;
    } on DigarrException catch (e) {
      if (e.status == 404) {
        // Someone else removed it.
        _settle(item.id, null);
      } else if (e.status != null) {
        _update(
          (DigarrPending p) => p.copyWith(
            refusals: <int, String>{...p.refusals, item.id: e.message},
          ),
        );
      }
      rethrow;
    } finally {
      _update(
        (DigarrPending p) =>
            p.copyWith(busy: <int>{...p.busy}..remove(item.id)),
      );
      // Everything loaded is decided: bring the next page.
      if (ref.mounted && (state.value?.needsPage ?? false)) {
        ref.invalidateSelf();
      }
    }
  }

  void _settle(int id, String? failure) {
    _revision++;
    _update(
      (DigarrPending p) => p.copyWith(
        items: failure != null
            ? p.items
            : <DigarrRecommendation>[
                for (final DigarrRecommendation i in p.items)
                  if (i.id != id) i,
              ],
        failures: <int, String>{...p.failures, id: ?failure}
          ..removeWhere((int key, _) => key == id && failure == null),
      ),
    );
    if (ref.mounted) ref.invalidate(digarrPendingCountProvider(instance));
  }

  void _update(DigarrPending Function(DigarrPending current) change) {
    if (!ref.mounted) return;
    final DigarrPending? current = state.value;
    if (current == null) return;
    final DigarrPending next = change(current);
    state = AsyncData<DigarrPending>(next);
    _holdFor(next);
  }

  void _holdFor(DigarrPending? list) {
    if (list != null && (list.busy.isNotEmpty || list.failures.isNotEmpty)) {
      _hold ??= ref.keepAlive();
    } else {
      _hold?.close();
      _hold = null;
    }
  }
}

final digarrPendingProvider = AsyncNotifierProvider.autoDispose
    .family<DigarrPendingNotifier, DigarrPending, Instance>(
  DigarrPendingNotifier.new,
  retry: (int _, Object _) => null,
);
