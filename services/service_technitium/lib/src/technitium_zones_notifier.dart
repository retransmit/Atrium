import 'package:core_models/core_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/technitium_zone.dart';
import 'technitium_api.dart';
import 'technitium_providers.dart';

/// Reads one page of the zone list. A seam so tests can stand in for the
/// server.
typedef TechnitiumZonesLoader = Future<TechnitiumZonePage> Function({
  required int page,
});

final technitiumZonesLoaderProvider =
    Provider.autoDispose.family<TechnitiumZonesLoader, Instance>(
  (Ref ref, Instance instance) => ({required int page}) async {
    final TechnitiumApi api =
        await ref.read(technitiumApiProvider(instance).future);
    return api.listZones(pageNumber: page);
  },
);

/// What the Zones tab has to show: the zones read so far, in server order,
/// and whether more can still be read.
class TechnitiumZonesState {
  const TechnitiumZonesState({
    this.zones = const <TechnitiumZone>[],
    this.totalZones = 0,
    this.nextPage = 1,
    this.loading = false,
    this.loadingMore = false,
    this.reachedEnd = false,
    this.error,
  });

  final List<TechnitiumZone> zones;

  /// How many zones the server holds in total, across all pages.
  final int totalZones;

  /// The page the next read asks for.
  final int nextPage;

  /// Whether the list is being read from the first page.
  final bool loading;

  /// Whether further zones are being read.
  final bool loadingMore;

  /// Whether the last page has been read.
  final bool reachedEnd;

  /// Why the last read failed, or null. With [zones] empty the list could not
  /// be read at all; otherwise only the further zones could not.
  final Object? error;

  /// Whether more zones should be read as the end of the list comes into
  /// view. Not after a failure: that waits for Retry.
  bool get wantsMore =>
      !loading && !loadingMore && !reachedEnd && error == null;
}

/// The zones of an instance, read a page at a time as the list is scrolled.
final technitiumZonesProvider = NotifierProvider.autoDispose
    .family<TechnitiumZones, TechnitiumZonesState, Instance>(
  TechnitiumZones.new,
);

class TechnitiumZones extends Notifier<TechnitiumZonesState> {
  TechnitiumZones(this.instance);

  final Instance instance;

  /// Counts reads; the answer to any but the latest is dropped, since a zone
  /// was added or deleted under it.
  int _read = 0;

  @override
  TechnitiumZonesState build() {
    ref.onDispose(() => _read++);
    Future<void>.microtask(() => _readPage(top: true));
    return const TechnitiumZonesState(loading: true);
  }

  /// Reads the first page again; what is shown stays until it arrives.
  Future<void> reload() {
    if (!ref.mounted) return Future<void>.value();
    state = TechnitiumZonesState(
      zones: state.zones,
      totalZones: state.totalZones,
      loading: true,
    );
    return _readPage(top: true);
  }

  /// Reads the next page. Also the Retry after a failure: [wantsMore] stays
  /// false while an error stands, so this does not gate on it, and
  /// [state.nextPage] is left where it stopped.
  Future<void> loadMore() {
    if (!ref.mounted ||
        state.loading ||
        state.loadingMore ||
        state.reachedEnd) {
      return Future<void>.value();
    }
    state = TechnitiumZonesState(
      zones: state.zones,
      totalZones: state.totalZones,
      nextPage: state.nextPage,
      loadingMore: true,
    );
    return _readPage(top: false);
  }

  Future<void> _readPage({required bool top}) async {
    if (!ref.mounted) return;
    final int read = ++_read;
    final int page = top ? 1 : state.nextPage;
    final TechnitiumZonesLoader load =
        ref.read(technitiumZonesLoaderProvider(instance));
    try {
      final TechnitiumZonePage answer = await load(page: page);
      if (!ref.mounted || read != _read) return;
      final List<TechnitiumZone> before =
          top ? const <TechnitiumZone>[] : state.zones;
      // Zones are named uniquely, so a zone already shown is the same zone
      // moved by a page boundary shifting under it.
      final Set<String> seen = <String>{
        for (final TechnitiumZone z in before) z.name,
      };
      final List<TechnitiumZone> added = <TechnitiumZone>[
        for (final TechnitiumZone z in answer.zones)
          if (!seen.contains(z.name)) z,
      ];
      state = TechnitiumZonesState(
        zones: <TechnitiumZone>[...before, ...added],
        totalZones: answer.totalZones,
        nextPage: page + 1,
        reachedEnd: answer.zones.isEmpty || page >= answer.totalPages,
      );
    } on Object catch (error) {
      if (!ref.mounted || read != _read) return;
      state = TechnitiumZonesState(
        zones: top ? const <TechnitiumZone>[] : state.zones,
        totalZones: state.totalZones,
        nextPage: top ? 1 : state.nextPage,
        error: error,
      );
    }
  }
}
