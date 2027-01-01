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

  DigarrPending copyWith({
    List<DigarrRecommendation>? items,
    bool? hasMore,
    Set<int>? busy,
    Map<int, String>? failures,
  }) =>
      DigarrPending(
        items: items ?? this.items,
        hasMore: hasMore ?? this.hasMore,
        busy: busy ?? this.busy,
        failures: failures ?? this.failures,
      );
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
    _hold = null;
    final DigarrApi api = await ref.watch(digarrApiProvider(instance).future);
    final DigarrRecommendationPage page = await api.getPending();
    _revision++;
    return DigarrPending(
      items: page.items,
      hasMore: page.hasMore,
    );
  }

  /// Reads the list again, as far as it was loaded. Cards with a decision on
  /// its way stay, and failed ones too with [keepFailures].
  Future<void> refresh({bool keepFailures = false}) async {
    final DigarrPending? before = state.value;
    if (before == null) {
      ref.invalidateSelf();
      await future;
      return;
    }
    await _reload(
      // A failure that arrived during this refresh has not been seen yet.
      keepFailure: (int id, String reason) =>
          keepFailures || !identical(before.failures[id], reason),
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
    bool Function(int id, String reason)? keepFailure,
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
      final Set<int> read = <int>{
        for (final DigarrRecommendation item in page.items) item.id,
      };
      _update((DigarrPending p) {
        final Map<int, String> failures = <int, String>{
          for (final MapEntry<int, String> f in p.failures.entries)
            // One that is listed again was put back to pending.
            if (!read.contains(f.key) &&
                (p.busy.contains(f.key) ||
                    (keepFailure?.call(f.key, f.value) ?? true)))
              f.key: f.value,
        };
        return p.copyWith(
          items: <DigarrRecommendation>[
            for (final DigarrRecommendation item in p.items)
              if (!read.contains(item.id) &&
                  (p.busy.contains(item.id) || failures.containsKey(item.id)))
                item,
            ...page.items,
          ],
          hasMore: page.hasMore,
          failures: failures,
        );
      });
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
    _update((DigarrPending p) => p.copyWith(busy: <int>{...p.busy, item.id}));
    try {
      final DigarrApi api = await ref.read(digarrApiProvider(instance).future);
      final (T result, String? failure) = await send(api);
      _settle(item.id, failure);
      return result;
    } on DigarrException catch (e) {
      // Someone else removed it. Any other refusal leaves it pending.
      if (e.status == 404) _settle(item.id, null);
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
    if (next.busy.isNotEmpty || next.failures.isNotEmpty) {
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
