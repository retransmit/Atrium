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

  /// Set by [_FakeApi.temporaryDisableBlocking] and cleared only by
  /// `setBlocking(enabled: true)`, mirroring the server's timer.
  DateTime? pendingPauseUntil;

  /// One-shot: arms a pause right after the next `setBlocking(true)`, which is
  /// the interleaving a concurrent client would produce.
  bool injectPauseAfterNextEnable = false;

  /// Number of `setBlocking(true)` calls that dispose the timer.
  int pauseTimerDisposals = 0;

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
    // Mirrors the server: the deadline is reported only while blocking is off
    // and it is still in the future.
    final DateTime? until = pendingPauseUntil;
    return TechnitiumSettings(
      temporaryDisableBlockingTill: lastEnableBlocking ? null : until,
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
      // The server disposes its timer only on enable.
      if (pendingPauseUntil != null) pauseTimerDisposals++;
      pendingPauseUntil = null;
      if (injectPauseAfterNextEnable) {
        injectPauseAfterNextEnable = false;
        pendingPauseUntil = DateTime.now().add(const Duration(minutes: 5));
      }
    }
  }

  @override
  Future<void> temporaryDisableBlocking({required num minutes}) async {
    tempDisableMinutes = minutes;
    pendingPauseUntil = DateTime.now().add(Duration(minutes: minutes.toInt()));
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
      expect(fakeApi.setBlockingHistory, <bool>[true, false]);
      expect(fakeApi.pendingPauseUntil, isNull);

      // A pause armed by another client between the enable and the disable
      // would leave a live timer that re-enables blocking later.
      fakeApi.pendingPauseUntil = null;
      fakeApi.setBlockingHistory.clear();
      fakeApi.injectPauseAfterNextEnable = true;
      await actions.setProtection(enabled: false);
      // Retried: enable/disable had to run twice to clear the injected pause.
      expect(fakeApi.setBlockingHistory, <bool>[true, false, true, false]);
      expect(fakeApi.pendingPauseUntil, isNull);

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
