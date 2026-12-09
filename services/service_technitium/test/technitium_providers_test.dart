import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_technitium/service_technitium.dart';

import 'support/technitium_test_instance.dart';

class _FakeApi extends TechnitiumApi {
  _FakeApi() : super(Dio());

  bool setBlockingCalled = false;
  final List<bool> setBlockingHistory = <bool>[];
  num? tempDisableMinutes;
  bool flushCacheCalled = false;
  bool forceUpdateCalled = false;
  String? addedDomain;
  String? deletedDomain;
  Completer<void>? statusGate;

  /// Set by [_FakeApi.setBlocking]; drives what `getSettings` reports.
  bool lastEnableBlocking = true;

  /// The server's stored deadline. Enabling blocking disposes the *timer* but
  /// never clears this value, so it survives a cancel and keeps being reported
  /// while blocking is off - which is exactly the trap in `_disableIndefinitely`.
  DateTime? storedPauseUntil;

  /// Whether the timer is still armed. Cleared by `setBlocking(enabled: true)`.
  bool pauseTimerArmed = false;

  /// One-shot: arms a pause right after the next `setBlocking(true)`, which is
  /// the interleaving a concurrent client would produce.
  bool injectPauseAfterNextEnable = false;

  @override
  Future<TechnitiumStatus> getStatus() async {
    final Completer<void>? gate = statusGate;
    if (gate != null) await gate.future;
    return TechnitiumStatus(
      version: '13.0.0',
      isBlockingEnabled: true,
      readAt: DateTime.now(),
    );
  }

  @override
  Future<TechnitiumSettings> getSettings() async {
    // Mirrors the server: the deadline is reported while blocking is off and
    // it is still in the future - regardless of whether the timer still runs.
    final DateTime? until = storedPauseUntil;
    final bool reportable =
        !lastEnableBlocking && until != null && until.isAfter(DateTime.now());
    return TechnitiumSettings(
      temporaryDisableBlockingTill: reportable ? until : null,
    );
  }

  @override
  Future<TechnitiumStats> getStats({String type = 'LastDay'}) async {
    return const TechnitiumStats(totalQueries: 100, blockedQueries: 10);
  }

  @override
  Future<List<TechnitiumBlockedZone>> listBlockedZones() async {
    return const <TechnitiumBlockedZone>[
      TechnitiumBlockedZone(domain: 'bad.com'),
    ];
  }

  @override
  Future<void> setBlocking({required bool enabled}) async {
    setBlockingCalled = true;
    setBlockingHistory.add(enabled);
    lastEnableBlocking = enabled;
    if (enabled) {
      // The server disposes its timer on enable, but leaves the stored
      // deadline untouched, so `getSettings` keeps reporting it.
      pauseTimerArmed = false;
      if (injectPauseAfterNextEnable) {
        injectPauseAfterNextEnable = false;
        unawaited(temporaryDisableBlocking(minutes: 5));
      }
    }
  }

  @override
  Future<void> temporaryDisableBlocking({required num minutes}) async {
    tempDisableMinutes = minutes;
    pauseTimerArmed = true;
    // The server's temporaryDisableBlocking sets EnableBlocking=false too.
    lastEnableBlocking = false;
    // A new pause always computes a deadline strictly later than the old one.
    final DateTime now = DateTime.now();
    final DateTime? previous = storedPauseUntil;
    final DateTime next = now.add(Duration(minutes: minutes.toInt()));
    storedPauseUntil = previous != null && previous.isAfter(next)
        ? previous.add(const Duration(microseconds: 1))
        : next;
  }

  @override
  Future<void> flushDnsCache() async {
    flushCacheCalled = true;
  }

  @override
  Future<void> forceUpdateBlockLists() async {
    forceUpdateCalled = true;
  }

  @override
  Future<void> addBlockedZone(String domain) async {
    addedDomain = domain;
  }

  @override
  Future<void> deleteBlockedZone(String domain) async {
    deletedDomain = domain;
  }
}

/// Counts how often the zone list is read, so a mutation's effect on it can be
/// observed.
class _ZoneRecordingApi extends TechnitiumApi {
  _ZoneRecordingApi() : super(Dio());

  int zoneReads = 0;

  @override
  Future<TechnitiumZonePage> listZones({
    int pageNumber = 1,
    int zonesPerPage = 50,
  }) async {
    zoneReads++;
    return const TechnitiumZonePage(zones: <TechnitiumZone>[]);
  }

  @override
  Future<void> createZone({
    required String zone,
    required String type,
    String? primaryNameServerAddresses,
    String? forwarder,
    String? protocol,
    bool? dnssecValidation,
  }) async {}
}

void main() {
  group('Technitium Providers and Actions', () {
    test('Actions trigger mutations and invalidate state', () async {
      final _FakeApi fakeApi = _FakeApi();
      final ProviderContainer container = ProviderContainer(
        overrides: [
          technitiumApiProvider(technitiumTestInstance)
              .overrideWith((_) async => fakeApi),
        ],
      );
      addTearDown(container.dispose);

      final TechnitiumActions actions =
          container.read(technitiumActionsProvider(technitiumTestInstance));

      // Test pause
      await actions.setProtection(
        enabled: false,
        pause: const Duration(minutes: 10),
      );
      expect(fakeApi.tempDisableMinutes, 10.0);

      // Test disable (clears pending pause via enable=true before disable)
      await actions.setProtection(enabled: false);
      // One enable/disable pair is enough: the retained deadline must not be
      // mistaken for a live timer, or every disable would retry needlessly.
      expect(fakeApi.setBlockingHistory, <bool>[true, false]);
      expect(fakeApi.pauseTimerArmed, isFalse);
      // The deadline survives on the server (it is never cleared), which is
      // exactly why it cannot be used as a liveness signal.
      expect(fakeApi.storedPauseUntil, isNotNull);

      // A pause armed by another client between the enable and the disable
      // would leave a live timer that re-enables blocking later.
      fakeApi.setBlockingHistory.clear();
      fakeApi.injectPauseAfterNextEnable = true;
      await actions.setProtection(enabled: false);
      // Retried: enable/disable had to run twice to clear the injected pause.
      expect(fakeApi.setBlockingHistory, <bool>[true, false, true, false]);
      expect(fakeApi.pauseTimerArmed, isFalse);

      // Test resume (enable=true disposes pause timer directly)
      fakeApi.setBlockingCalled = false;
      fakeApi.setBlockingHistory.clear();
      await actions.setProtection(enabled: true);
      expect(fakeApi.setBlockingHistory, <bool>[true]);
      expect(fakeApi.setBlockingCalled, isTrue);
      // Test flush cache
      await actions.flushDnsCache();
      expect(fakeApi.flushCacheCalled, isTrue);

      // Test force update block lists
      await actions.forceUpdateBlockLists();
      expect(fakeApi.forceUpdateCalled, isTrue);

      // Test add and delete zone
      await actions.addBlockedZone('ad.tracker.com');
      expect(fakeApi.addedDomain, 'ad.tracker.com');

      await actions.deleteBlockedZone('ad.tracker.com');
      expect(fakeApi.deletedDomain, 'ad.tracker.com');
    });

    test('Creating a zone reads a watched list again and leaves an unwatched '
        'one alone', () async {
      final _ZoneRecordingApi fakeApi = _ZoneRecordingApi();
      final ProviderContainer container = ProviderContainer(
        overrides: [
          technitiumApiProvider(technitiumTestInstance)
              .overrideWith((_) async => fakeApi),
        ],
      );
      addTearDown(container.dispose);

      final TechnitiumActions actions =
          container.read(technitiumActionsProvider(technitiumTestInstance));

      // Nobody is showing the list, so there is nothing to read again.
      await actions.createZone(zone: 'unwatched.example.com', type: 'Primary');
      expect(fakeApi.zoneReads, 0);

      // With the tab open, the new zone has to appear.
      final ProviderSubscription<TechnitiumZonesState> watched =
          container.listen(
        technitiumZonesProvider(technitiumTestInstance),
        (_, __) {},
      );
      addTearDown(watched.close);
      await Future<void>.delayed(Duration.zero);
      expect(fakeApi.zoneReads, 1);

      await actions.createZone(zone: 'watched.example.com', type: 'Primary');
      await Future<void>.delayed(Duration.zero);
      expect(fakeApi.zoneReads, 2);
    });

    test('refreshOverview waits for provider reloads', () async {
      final _FakeApi fakeApi = _FakeApi()..statusGate = Completer<void>();
      final ProviderContainer container = ProviderContainer(
        overrides: [
          technitiumApiProvider(technitiumTestInstance)
              .overrideWith((_) async => fakeApi),
        ],
      );
      addTearDown(container.dispose);

      final TechnitiumActions actions =
          container.read(technitiumActionsProvider(technitiumTestInstance));

      bool completed = false;
      final Future<void> refresh =
          actions.refreshOverview().whenComplete(() => completed = true);

      await Future<void>.delayed(Duration.zero);
      expect(completed, isFalse);

      fakeApi.statusGate!.complete();
      await refresh;
      expect(completed, isTrue);
    });

    test('Period and query log filters update cleanly', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        container.read(technitiumStatsPeriodProvider(technitiumTestInstance)),
        'LastDay',
      );

      container
          .read(technitiumStatsPeriodProvider(technitiumTestInstance).notifier)
          .state = 'LastWeek';
      expect(
        container.read(technitiumStatsPeriodProvider(technitiumTestInstance)),
        'LastWeek',
      );

      expect(
        container
            .read(technitiumQueryLogFilterProvider(technitiumTestInstance)),
        'All',
      );
      container
          .read(
            technitiumQueryLogFilterProvider(technitiumTestInstance).notifier,
          )
          .state = 'Blocked';
      expect(
        container
            .read(technitiumQueryLogFilterProvider(technitiumTestInstance)),
        'Blocked',
      );
    });
  });
}
