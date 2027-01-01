import 'package:atrium/src/dashboard/widgets/digarr_widget.dart';
import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_digarr/service_digarr.dart';

Instance _instance(String name) => Instance(
      id: name,
      name: name,
      kind: ServiceKind.digarr,
      localUrl: 'http://digarr.local',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: InstanceAuth.apiKey(apiKey: name),
    );

Future<void> _pump(
  WidgetTester tester,
  Map<String, Future<int> Function()> counts,
) async {
  final List<Instance> instances = <Instance>[
    for (final String name in counts.keys) _instance(name),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        for (final Instance i in instances)
          digarrPendingCountProvider(i)
              .overrideWith((Ref ref) => counts[i.name]!()),
      ],
      child: MaterialApp(
        theme: AtriumTheme.light(null),
        home: Scaffold(body: DashboardDigarrWidget(instances: instances)),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('shows the pending count', (WidgetTester tester) async {
    await _pump(tester, <String, Future<int> Function()>{'Home': () async => 12});

    expect(find.text('Digarr'), findsOneWidget);
    expect(find.text('12 recommendations to review'), findsOneWidget);
  });

  testWidgets('names the instances when there are several',
      (WidgetTester tester) async {
    await _pump(tester, <String, Future<int> Function()>{
      'Mine': () async => 1,
      'Shared': () async => 0,
    });

    expect(find.text('Mine'), findsOneWidget);
    expect(find.text('1 recommendation to review'), findsOneWidget);
    expect(find.text('Shared'), findsOneWidget);
    expect(find.text('Nothing to review'), findsOneWidget);
  });

  testWidgets('an unreachable server is an error, not zero',
      (WidgetTester tester) async {
    await _pump(tester, <String, Future<int> Function()>{
      'Home': () async => throw const DigarrException('Token refused.'),
    });

    expect(find.textContaining('Token refused.'), findsOneWidget);
    expect(find.text('Nothing to review'), findsNothing);
  });
}
