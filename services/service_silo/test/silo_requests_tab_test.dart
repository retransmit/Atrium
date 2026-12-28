import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_silo/service_silo.dart';

Instance makeSilo() => const Instance(
      id: 'silo-1',
      name: 'Silo',
      kind: ServiceKind.silo,
      localUrl: 'http://silo.test',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: InstanceAuth.apiKey(apiKey: 'k'),
    );

SiloRequestItem request(
  String id,
  String title,
  String state, {
  String mediaType = 'movie',
  DateTime? updatedAt,
}) =>
    SiloRequestItem(
      id: id,
      title: title,
      year: 2021,
      mediaType: mediaType,
      state: state,
      status: state == 'available' ? 'completed' : 'downloading',
      outcome: 'active',
      source: '',
      provider: '',
      isAnime: false,
      seasons: mediaType == 'series' ? const <int>[1] : const <int>[],
      createdAt: DateTime.parse('2026-07-01'),
      updatedAt: updatedAt ?? DateTime.parse('2026-07-10'),
    );

Future<void> pumpTab(
  WidgetTester tester,
  Instance silo,
  List<Override> overrides,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AtriumTheme.light(null),
        home: Scaffold(body: SiloRequestsTab(instance: silo)),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('lists requests newest activity first, with their one state each',
      (WidgetTester tester) async {
    final Instance silo = makeSilo();
    await pumpTab(tester, silo, <Override>[
      siloRequestsConfiguredProvider(silo).overrideWith((Ref ref) => true),
      siloRequestsProvider((silo, '')).overrideWith(
        (Ref ref) async => SiloRequestPage(
          items: <SiloRequestItem>[
            request(
              'r1',
              'Foundation',
              'available',
              mediaType: 'series',
              updatedAt: DateTime.parse('2026-07-10'),
            ),
            request(
              'r2',
              'Dune',
              'processing',
              updatedAt: DateTime.parse('2026-07-11'),
            ),
          ],
        ),
      ),
    ]);
    expect(find.text('Foundation (2021)'), findsOneWidget);
    expect(find.text('Dune (2021)'), findsOneWidget);
    expect(find.text('Available'), findsOneWidget);
    expect(find.text('Processing'), findsOneWidget);
    // Newest activity first.
    expect(
      tester.getTopLeft(find.text('Dune (2021)')).dy,
      lessThan(tester.getTopLeft(find.text('Foundation (2021)')).dy),
    );
  });

  testWidgets('says so when nothing has been requested',
      (WidgetTester tester) async {
    final Instance silo = makeSilo();
    await pumpTab(tester, silo, <Override>[
      siloRequestsConfiguredProvider(silo).overrideWith((Ref ref) => true),
      siloRequestsProvider((silo, ''))
          .overrideWith((Ref ref) async => const SiloRequestPage()),
    ]);
    expect(find.text('No Requests'), findsOneWidget);
  });

  testWidgets('gates an instance without its key or address',
      (WidgetTester tester) async {
    final Instance silo = makeSilo();
    await pumpTab(tester, silo, <Override>[
      siloRequestsConfiguredProvider(silo).overrideWith((Ref ref) => false),
    ]);
    expect(find.text('No Request Surface'), findsOneWidget);
  });
}
