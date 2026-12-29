import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_transmission/service_transmission.dart';

import 'support/transmission_test_instance.dart';

/// The chosen sort has to outlive the process, per instance.
void main() {
  const Instance instance = transmissionTestInstance;

  /// A fresh container is what a relaunch looks like: the notifier is built
  /// again from nothing but the box.
  ProviderContainer launch() {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  group('with Hive open', () {
    late Directory tempDir;
    late Box<String> box;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('transmission_sort_test');
      Hive.init(tempDir.path);
      box = await Hive.openBox<String>(AtriumBoxes.settings);
    });

    tearDown(() async {
      await Hive.close();
      await tempDir.delete(recursive: true);
    });

    /// Closes the box and reads it back from disk, as a relaunch would.
    Future<void> reopenBox() async {
      await Hive.close();
      await Hive.openBox<String>(AtriumBoxes.settings);
    }

    test('starts in queue order when nothing has been stored', () {
      expect(
        launch().read(transmissionSortProvider(instance.id)),
        TransmissionSort.fallback,
      );
    });

    test('the field and the direction survive a restart', () async {
      final TransmissionSort sort =
          launch().read(transmissionSortProvider(instance.id).notifier);
      await sort.setField(TransmissionSortField.added);
      await sort.toggleDirection();
      await reopenBox();

      expect(
        launch().read(transmissionSortProvider(instance.id)),
        const TransmissionSortConfig(
          field: TransmissionSortField.added,
          descending: true,
        ),
      );
    });

    test('two instances are remembered separately', () async {
      final Instance other = instance.copyWith(id: 'second-transmission');
      await launch()
          .read(transmissionSortProvider(instance.id).notifier)
          .setField(TransmissionSortField.ratio);

      expect(
        launch().read(transmissionSortProvider(other.id)),
        TransmissionSort.fallback,
      );
    });

    for (final String stored in <String>[
      'removedField:desc',
      'nonsense',
      'name:invalid',
      'name:',
    ]) {
      test('stored "$stored" falls back', () async {
        await box.put('transmission.sort.${instance.id}', stored);

        expect(
          launch().read(transmissionSortProvider(instance.id)),
          TransmissionSort.fallback,
        );
      });
    }
  });

  test('without Hive booted it still sorts, it just forgets', () async {
    final ProviderContainer c = launch();
    await c
        .read(transmissionSortProvider(instance.id).notifier)
        .setField(TransmissionSortField.size);

    expect(
      c.read(transmissionSortProvider(instance.id)).field,
      TransmissionSortField.size,
    );
  });
}
