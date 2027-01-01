import 'dart:async';

import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_digarr/service_digarr.dart';
import 'package:service_digarr/src/widgets/digarr_recommendation_card.dart';

import 'fake_digarr.dart';

const Instance _instance = Instance(
  id: 'digarr-1',
  name: 'Home Digarr',
  kind: ServiceKind.digarr,
  localUrl: 'http://digarr.local',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.apiKey(apiKey: 'token'),
);

Future<FakeDigarrServer> _pump(
  WidgetTester tester, {
  List<Map<String, dynamic>>? pending,
}) async {
  final FakeDigarrServer server = FakeDigarrServer(
    pending ??
        <Map<String, dynamic>>[
          recommendation(
            1,
            name: 'Vela Station',
            score: 0.94,
            genres: <Object?>['dream pop', 'shoegaze'],
          ),
          recommendation(
            2,
            name: 'Glass Harbor Trio',
            kind: 'album',
            albumTitle: 'Glass Harbor',
          ),
        ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        digarrApiProvider(_instance)
            .overrideWith((Ref ref) async => DigarrApi(server.dio)),
      ],
      child: MaterialApp(
        theme: AtriumTheme.light(null),
        home: const Scaffold(body: DigarrHome(instance: _instance)),
      ),
    ),
  );
  await _settle(tester);
  return server;
}

/// A running scan animates forever, so `pumpAndSettle` would never return.
Future<void> _settle(WidgetTester tester) async {
  for (int i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Unmounts the screen, so its polling timers stop before the test ends.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('lists score, genres, and artist or album',
      (WidgetTester tester) async {
    await _pump(tester);

    expect(find.text('2 pending'), findsOneWidget);
    expect(find.text('Vela Station'), findsOneWidget);
    expect(find.text('94% match'), findsOneWidget);
    expect(find.text('dream pop'), findsOneWidget);
    expect(find.text('shoegaze'), findsOneWidget);
    expect(find.text('Glass Harbor'), findsOneWidget);
    expect(find.text('Album by Glass Harbor Trio'), findsOneWidget);
    expect(find.text('No scan running'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('approving says what was added and removes the card',
      (WidgetTester tester) async {
    await _pump(tester);

    await tester.tap(find.text('Approve').first);
    await _settle(tester);

    expect(find.text('Vela Station'), findsNothing);
    expect(
      find.text(
        'Vela Station was added to Lidarr. Approving does not monitor any '
        'albums.',
      ),
      findsOneWidget,
    );
    expect(find.text('1 pending'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('a failed approval keeps the card, with the reason and a retry',
      (WidgetTester tester) async {
    final FakeDigarrServer server = await _pump(tester);
    server.approvals[1] = (200, <String, dynamic>{'status': 'add_failed'});

    await tester.tap(find.text('Approve').first);
    await _settle(tester);

    expect(find.text('Vela Station'), findsOneWidget);
    expect(
      find.textContaining('no download target for it'),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('a read-only token is told apart from a failure',
      (WidgetTester tester) async {
    final FakeDigarrServer server = await _pump(tester);
    server.approvals[1] = (
      403,
      <String, dynamic>{
        'type': '/problems/token-read-only',
        'title': 'Read-only token',
      },
    );

    await tester.tap(find.text('Approve').first);
    await _settle(tester);

    expect(find.text('Vela Station'), findsOneWidget);
    // On the card, which stays, and not in a message that goes away.
    expect(
      find.descendant(
        of: find.byType(DigarrRecommendationCard),
        matching: find.textContaining('Create one with write scope'),
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Try again'), findsNothing);
    await _close(tester);
  });

  testWidgets('a failure is still there after leaving and coming back',
      (WidgetTester tester) async {
    final FakeDigarrServer server = FakeDigarrServer(
      <Map<String, dynamic>>[recommendation(1, name: 'Vela Station')],
    )
      ..approvals[1] = (200, <String, dynamic>{'status': 'add_failed'})
      ..hold = Completer<void>();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        digarrApiProvider(_instance)
            .overrideWith((Ref ref) async => DigarrApi(server.dio)),
      ],
    );
    addTearDown(container.dispose);
    Future<void> show(Widget child) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: Scaffold(body: child)),
        ),
      );
      await _settle(tester);
    }

    await show(const DigarrHome(instance: _instance));
    await tester.tap(find.text('Approve'));
    await tester.pump();
    await show(const SizedBox());
    server.hold!.complete();
    await _settle(tester);
    await show(const DigarrHome(instance: _instance));

    expect(find.text('Vela Station'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    await show(const SizedBox());
  });

  testWidgets('leaving during a pull to refresh is not an error',
      (WidgetTester tester) async {
    final FakeDigarrServer server = await _pump(tester);
    final Completer<void> slow = Completer<void>();
    server.beforePage = () => slow.future;
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await _settle(tester);
    await _close(tester);
    slow.complete();
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits a narrow screen with large text',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester);
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(find.text('Start scan')).dy,
      greaterThan(tester.getBottomLeft(find.text('No scan running')).dy),
    );
    await _close(tester);
  });

  testWidgets('a scan shows while it runs, and its finds when it ends',
      (WidgetTester tester) async {
    final FakeDigarrServer server =
        await _pump(tester, pending: <Map<String, dynamic>>[]);
    expect(find.text('Nothing to review'), findsOneWidget);

    await tester.tap(find.text('Start scan'));
    await _settle(tester);
    expect(find.text('Scan running'), findsOneWidget);
    expect(find.text('Start scan'), findsNothing);

    server
      ..scanning = false
      ..pending = <Map<String, dynamic>>[
        recommendation(9, name: 'Moss and Marrow'),
      ];
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester);

    expect(find.text('No scan running'), findsOneWidget);
    expect(find.text('Moss and Marrow'), findsOneWidget);
    await _close(tester);
  });
}
