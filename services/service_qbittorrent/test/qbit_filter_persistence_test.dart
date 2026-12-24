import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_qbittorrent/service_qbittorrent.dart';

/// The filters a list is narrowed by have to outlive the process.
///
/// Issue #312: the four filter selections were held in plain in-memory
/// StateProviders, so leaving the qBittorrent pane - or closing the app -
/// reset every filter to All. These cover the round trip through the
/// settings box, the ways stored text can go stale between versions, and
/// the reconciliation that drops a remembered category, tag or tracker the
/// server no longer has.
void main() {
  group('with Hive open', () {
    late Directory tempDir;
    late Box<String> box;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('qbit_filter_test');
      Hive.init(tempDir.path);
      box = await Hive.openBox<String>(AtriumBoxes.settings);
    });

    tearDown(() async {
      await box.clear();
      await Hive.close();
      await tempDir.delete(recursive: true);
    });

    test('starts unfiltered when nothing has been stored', () {
      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);

      final QbitFiltersConfig config = c.read(qbitFiltersProvider(_instance));

      expect(config.isActive, isFalse);
      expect(config.status, isNull);
      expect(config.category, isNull);
      expect(config.tag, isNull);
      expect(config.tracker, isNull);
    });

    test('every pick survives a restart', () async {
      final ProviderContainer first = ProviderContainer();
      final QbitFilters notifier =
          first.read(qbitFiltersProvider(_instance).notifier);
      await notifier.setStatus('seeding');
      await notifier.setCategory('movies');
      await notifier.setTag('hd');
      await notifier.setTracker('tracker.example.org');
      first.dispose();

      // A fresh container is what a relaunch looks like: the notifier is
      // built again from nothing but the box.
      final ProviderContainer second = ProviderContainer();
      addTearDown(second.dispose);

      final QbitFiltersConfig config =
          second.read(qbitFiltersProvider(_instance));
      expect(config.status, 'seeding');
      expect(config.category, 'movies');
      expect(config.tag, 'hd');
      expect(config.tracker, 'tracker.example.org');
      expect(config.isActive, isTrue);
    });

    test('two instances are remembered separately', () async {
      const Instance other = Instance(
        id: 'second-qbit',
        name: 'Second',
        kind: ServiceKind.qbittorrent,
        localUrl: 'http://localhost',
        externalUrl: '',
        urlMode: UrlMode.auto,
        auth: InstanceAuth.apiKey(apiKey: 'k'),
      );

      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(qbitFiltersProvider(_instance).notifier).setStatus('active');

      // Someone running two servers is likely to watch a different slice
      // of each, so one must not drag the other with it.
      expect(c.read(qbitFiltersProvider(other)).isActive, isFalse);
      expect(c.read(qbitFiltersProvider(_instance)).status, 'active');
    });

    test('malformed stored text falls back', () async {
      await box.put('qbit.filters.${_instance.id}', 'nonsense');

      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);

      final QbitFiltersConfig config = c.read(qbitFiltersProvider(_instance));
      expect(config.isActive, isFalse);
      expect(config.status, isNull);
    });

    test('a status the drawer no longer offers falls back to All', () async {
      // A later version could drop a status bucket. Stored text naming it
      // must not leave the list stuck on a filter nothing answers to.
      await box.put(
        'qbit.filters.${_instance.id}',
        '{"status":"bucketThatWasRemoved","category":"movies"}',
      );

      final ProviderContainer c = ProviderContainer();
      addTearDown(c.dispose);

      final QbitFiltersConfig config = c.read(qbitFiltersProvider(_instance));
      expect(config.status, isNull);
      // The other dimensions are server names, not buckets, and survive.
      expect(config.category, 'movies');
    });

    test('names carrying separators survive whole', () async {
      // The sort's colon delimiter would cut this category in half; the
      // JSON encoding keeps it one name.
      final ProviderContainer first = ProviderContainer();
      await first
          .read(qbitFiltersProvider(_instance).notifier)
          .setCategory('home:videos, hd');
      first.dispose();

      final ProviderContainer second = ProviderContainer();
      addTearDown(second.dispose);
      expect(
        second.read(qbitFiltersProvider(_instance)).category,
        'home:videos, hd',
      );
    });

    test('clearing wipes the stored pick', () async {
      final ProviderContainer first = ProviderContainer();
      await first
          .read(qbitFiltersProvider(_instance).notifier)
          .setStatus('active');
      await first.read(qbitFiltersProvider(_instance).notifier).clearAll();
      first.dispose();

      final ProviderContainer second = ProviderContainer();
      addTearDown(second.dispose);
      expect(second.read(qbitFiltersProvider(_instance)).isActive, isFalse);
    });

    test('a reconcile that drops a value reaches the box too', () async {
      final ProviderContainer first = ProviderContainer();
      await first
          .read(qbitFiltersProvider(_instance).notifier)
          .setCategory('deleted-cat');
      first.dispose();

      final ProviderContainer second = ProviderContainer();
      addTearDown(second.dispose);
      await second.read(qbitFiltersProvider(_instance).notifier).reconcile(
        knownCategories: <String>{'movies'},
      );
      second.dispose();

      // The drop is a user-visible state change, so it is stored like any
      // other: the next launch must not resurrect the dead category.
      final ProviderContainer third = ProviderContainer();
      addTearDown(third.dispose);
      expect(third.read(qbitFiltersProvider(_instance)).category, isNull);
    });
  });

  group('reconcile against what the server reports', () {
    test('a deleted category falls back to All', () {
      final QbitFiltersConfig next = qbitReconcileFilters(
        const QbitFiltersConfig(category: 'gone'),
        knownCategories: <String>{'movies'},
      );
      expect(next.category, isNull);
    });

    test('a category the server still has survives', () {
      final QbitFiltersConfig next = qbitReconcileFilters(
        const QbitFiltersConfig(category: 'movies'),
        knownCategories: <String>{'movies', 'tv'},
      );
      expect(next.category, 'movies');
    });

    test('the uncategorized bucket always survives', () {
      final QbitFiltersConfig next = qbitReconcileFilters(
        const QbitFiltersConfig(category: 'uncategorized'),
        knownCategories: <String>{'movies'},
      );
      expect(next.category, 'uncategorized');
    });

    test('a deleted tag falls back and untagged survives', () {
      expect(
        qbitReconcileFilters(
          const QbitFiltersConfig(tag: 'gone'),
          knownTags: <String>{'hd'},
        ).tag,
        isNull,
      );
      expect(
        qbitReconcileFilters(
          const QbitFiltersConfig(tag: 'untagged'),
          knownTags: <String>{'hd'},
        ).tag,
        'untagged',
      );
    });

    test('a remembered tracker survives reconcile', () {
      // QbitTorrent.tracker names the first working tracker, not every
      // configured one: a tracker that goes quiet for a moment must not
      // have the user's selection silently cleared, so reconcile keeps it.
      expect(
        qbitReconcileFilters(
          const QbitFiltersConfig(tracker: 'quiet.example.org'),
          knownCategories: <String>{},
          knownTags: <String>{},
        ).tracker,
        'quiet.example.org',
      );
      expect(
        qbitReconcileFilters(
          const QbitFiltersConfig(tracker: 'none'),
        ).tracker,
        'none',
      );
    });

    test('an answer that has not arrived keeps the remembered value', () {
      // A failed or still-loading fetch is not proof the entity is gone.
      final QbitFiltersConfig next = qbitReconcileFilters(
        const QbitFiltersConfig(category: 'movies', tag: 'hd'),
      );
      expect(next.category, 'movies');
      expect(next.tag, 'hd');
    });

    test('status is never dropped by reconcile', () {
      // Status buckets are the app's own; the server knows nothing about
      // them, so reconcile leaves the dimension alone.
      final QbitFiltersConfig next = qbitReconcileFilters(
        const QbitFiltersConfig(status: 'seeding'),
        knownCategories: <String>{},
        knownTags: <String>{},
      );
      expect(next.status, 'seeding');
    });
  });

  test('without Hive booted it still filters, it just forgets', () async {
    // Widget tests never open the box. Filtering has to keep working there
    // rather than throwing on a box that was never registered.
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);

    await c.read(qbitFiltersProvider(_instance).notifier).setStatus('seeding');

    expect(c.read(qbitFiltersProvider(_instance)).status, 'seeding');
  });

  test('isActive counts only real narrowing', () {
    expect(const QbitFiltersConfig().isActive, isFalse);
    expect(const QbitFiltersConfig(status: 'all').isActive, isFalse);
    expect(const QbitFiltersConfig(status: 'seeding').isActive, isTrue);
    expect(const QbitFiltersConfig(category: 'movies').isActive, isTrue);
    expect(const QbitFiltersConfig(tag: 'hd').isActive, isTrue);
    expect(const QbitFiltersConfig(tracker: 'none').isActive, isTrue);
  });
}

const Instance _instance = Instance(
  id: 'test-qbit',
  name: 'Test qBittorrent',
  kind: ServiceKind.qbittorrent,
  localUrl: 'http://localhost',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.apiKey(apiKey: 'k'),
);
