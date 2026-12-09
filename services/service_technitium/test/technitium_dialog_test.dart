import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_technitium/service_technitium.dart';

import 'support/technitium_test_instance.dart';

/// Records what a dialog asked the actions layer to do.
class _RecordingActions extends TechnitiumActions {
  _RecordingActions(super.ref, super.instance);

  final List<String> calls = <String>[];

  @override
  Future<void> createZone({
    required String zone,
    required String type,
    String? primaryNameServerAddresses,
    String? forwarder,
    String? protocol,
    bool? dnssecValidation,
  }) async {
    calls.add('createZone($zone,$type,$forwarder)');
  }

  @override
  Future<void> addBlockedZone(String domain) async {
    calls.add('addBlockedZone($domain)');
  }

  @override
  Future<void> addAllowedZone(String domain) async {
    calls.add('addAllowedZone($domain)');
  }

  @override
  Future<void> addRecord({
    required String domain,
    required String zone,
    required String type,
    int ttl = 3600,
    required Map<String, dynamic> fields,
  }) async {
    calls.add('addRecord($domain,$type,$ttl)');
  }
}

/// Builds a host that eagerly resolves [TechnitiumActions] so the recorder is
/// always initialized, even for tests that only exercise the Cancel path.
Widget _host({
  required Widget child,
  required _RecordingActions Function(Ref ref) actions,
}) {
  return ProviderScope(
    overrides: [
      technitiumActionsProvider(technitiumTestInstance).overrideWith(actions),
      technitiumZonesLoaderProvider(technitiumTestInstance).overrideWithValue(
        ({required int page}) async =>
            const TechnitiumZonePage(zones: <TechnitiumZone>[]),
      ),
      technitiumBlockedZonesProvider(technitiumTestInstance)
          .overrideWith((_) async => const <TechnitiumBlockedZone>[]),
      technitiumAllowedZonesProvider(technitiumTestInstance)
          .overrideWith((_) async => const <TechnitiumBlockedZone>[]),
    ],
    child: MaterialApp(
      theme: AtriumTheme.light(ColorScheme.fromSeed(seedColor: Colors.teal)),
      home: Scaffold(
        body: Consumer(
          builder: (BuildContext context, WidgetRef ref, Widget? _) {
            // Force the override to run before any interaction.
            ref.watch(technitiumActionsProvider(technitiumTestInstance));
            return child;
          },
        ),
      ),
    ),
  );
}

void main() {
  // Disposing a dialog's TextEditingController as soon as `showDialog` returns
  // crashes in debug builds, because the dialog's TextField is still attached
  // while the route animates out:
  //   '_dependents.isEmpty': is not true
  //   A TextEditingController was used after being disposed.
  // Every dialog below must therefore survive a Cancel tap.
  group('dialogs dispose their controllers safely', () {
    testWidgets('Zones tab: Cancel on New zone', (WidgetTester tester) async {
      late _RecordingActions actions;
      await tester.pumpWidget(
        _host(
          actions: (Ref ref) =>
              actions = _RecordingActions(ref, technitiumTestInstance),
          child: const TechnitiumZonesTab(instance: technitiumTestInstance),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('New zone'));
      await tester.pumpAndSettle();
      expect(find.text('Create DNS Zone'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Create DNS Zone'), findsNothing);
      expect(actions.calls, isEmpty);
    });

    testWidgets('Zones tab: Create submits the entered zone',
        (WidgetTester tester) async {
      late _RecordingActions actions;
      await tester.pumpWidget(
        _host(
          actions: (Ref ref) =>
              actions = _RecordingActions(ref, technitiumTestInstance),
          child: const TechnitiumZonesTab(instance: technitiumTestInstance),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('New zone'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'home.arpa',
      );
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      expect(actions.calls, contains('createZone(home.arpa,Primary,null)'));
    });

    testWidgets('Blocked zones: Cancel on Add zone and Import domains',
        (WidgetTester tester) async {
      late _RecordingActions actions;
      await tester.pumpWidget(
        _host(
          actions: (Ref ref) =>
              actions = _RecordingActions(ref, technitiumTestInstance),
          child:
              const TechnitiumBlockedZonesTab(instance: technitiumTestInstance),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add zone'));
      await tester.pumpAndSettle();
      expect(find.text('Add Blocked Zone'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Add Blocked Zone'), findsNothing);

      await tester.tap(find.byTooltip('Import domains'));
      await tester.pumpAndSettle();
      expect(find.text('Import Blocked Domains'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Import Blocked Domains'), findsNothing);

      expect(actions.calls, isEmpty);
    });

    testWidgets('Allowed zones: Cancel on Allow domain and Import domains',
        (WidgetTester tester) async {
      late _RecordingActions actions;
      await tester.pumpWidget(
        _host(
          actions: (Ref ref) =>
              actions = _RecordingActions(ref, technitiumTestInstance),
          child: const TechnitiumAllowedZonesScreen(
            instance: technitiumTestInstance,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Allow domain'));
      await tester.pumpAndSettle();
      expect(find.text('Allow Domain'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Allow Domain'), findsNothing);

      await tester.tap(find.byTooltip('Import domains'));
      await tester.pumpAndSettle();
      expect(find.text('Import Allowed Domains'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Import Allowed Domains'), findsNothing);

      expect(actions.calls, isEmpty);
    });

    testWidgets('Zone detail: Cancel on Add record',
        (WidgetTester tester) async {
      late _RecordingActions actions;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            technitiumActionsProvider(technitiumTestInstance).overrideWith(
              (Ref ref) =>
                  actions = _RecordingActions(ref, technitiumTestInstance),
            ),
            technitiumZoneRecordsProvider(
              (instance: technitiumTestInstance, zone: 'home.arpa'),
            ).overrideWith(
              (_) async => const TechnitiumZoneRecordsResult(
                zone: TechnitiumZone(name: 'home.arpa', type: 'Primary'),
                records: <TechnitiumDnsRecord>[],
              ),
            ),
          ],
          child: MaterialApp(
            theme:
                AtriumTheme.light(ColorScheme.fromSeed(seedColor: Colors.teal)),
            home: Consumer(
              builder: (BuildContext context, WidgetRef ref, Widget? _) {
                ref.watch(technitiumActionsProvider(technitiumTestInstance));
                return const TechnitiumZoneDetailScreen(
                  instance: technitiumTestInstance,
                  zone: TechnitiumZone(name: 'home.arpa', type: 'Primary'),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add record'));
      await tester.pumpAndSettle();
      expect(find.text('Add DNS Record'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Add DNS Record'), findsNothing);
      expect(actions.calls, isEmpty);
    });
  });
}
