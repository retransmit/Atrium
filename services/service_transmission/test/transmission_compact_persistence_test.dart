import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_transmission/service_transmission.dart';

import 'support/transmission_test_instance.dart';

/// Compact rows have to outlive the process, per instance.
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

    setUp(() async {
      tempDir =
          await Directory.systemTemp.createTemp('transmission_compact_test');
      Hive.init(tempDir.path);
      await Hive.openBox<String>(AtriumBoxes.settings);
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

    test('turning it on, then off again, survives a restart', () async {
      expect(launch().read(transmissionCompactProvider(instance.id)), isFalse);

      await launch()
          .read(transmissionCompactProvider(instance.id).notifier)
          .toggle();
      await reopenBox();
      expect(launch().read(transmissionCompactProvider(instance.id)), isTrue);

      await launch()
          .read(transmissionCompactProvider(instance.id).notifier)
          .toggle();
      await reopenBox();
      expect(launch().read(transmissionCompactProvider(instance.id)), isFalse);
    });

    test('two instances are remembered separately', () async {
      final Instance other = instance.copyWith(id: 'second-transmission');
      await launch()
          .read(transmissionCompactProvider(instance.id).notifier)
          .toggle();

      expect(launch().read(transmissionCompactProvider(other.id)), isFalse);
    });
  });

  test('without Hive booted it still toggles, it just forgets', () async {
    final ProviderContainer c = launch();
    await c.read(transmissionCompactProvider(instance.id).notifier).toggle();

    expect(c.read(transmissionCompactProvider(instance.id)), isTrue);
  });
}
