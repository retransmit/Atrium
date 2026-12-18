import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpPage(
    WidgetTester tester, {
    required ScrollController controller,
    List<Widget> children = const <Widget>[],
  }) =>
      tester.pumpWidget(
        MaterialApp(
          home: MediaDetailScaffold(
            controller: controller,
            title: 'Nosferatu',
            children: children,
          ),
        ),
      );

  testWidgets(
      'the hero card shows the poster fallback, title, chips and status',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaHeroCard(
            poster: MediaPoster(fallbackIcon: Icons.movie_outlined),
            title: 'Nosferatu',
            chips: <Widget>[
              MediaMetaChip(label: '1922'),
              MediaMetaChip(label: '94 min'),
            ],
            status: Text('Monitored'),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
    expect(find.text('Nosferatu'), findsOneWidget);
    expect(find.text('1922'), findsOneWidget);
    expect(find.text('94 min'), findsOneWidget);
    expect(find.text('Monitored'), findsOneWidget);
  });

  testWidgets('info rows read as one label and value',
      (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaInfoCard(
            title: 'Details',
            rows: <Widget>[
              MediaInfoRow(
                icon: Icons.folder_outlined,
                label: 'Path',
                value: '/movies/Nosferatu (1922)',
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Details'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Path\n/movies/Nosferatu (1922)'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('back to top appears once scrolled and scrolls up',
      (WidgetTester tester) async {
    final ScrollController controller = ScrollController();
    addTearDown(controller.dispose);
    await pumpPage(
      tester,
      controller: controller,
      children: <Widget>[
        for (int i = 0; i < 40; i++) SizedBox(height: 80, child: Text('$i')),
      ],
    );

    final Finder button = find.byTooltip('Back to top');
    expect(
      tester
          .widget<AnimatedScale>(
            find.ancestor(of: button, matching: find.byType(AnimatedScale)),
          )
          .scale,
      0,
    );

    controller.jumpTo(1500);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AnimatedScale>(
            find.ancestor(of: button, matching: find.byType(AnimatedScale)),
          )
          .scale,
      1,
    );

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
  });

  testWidgets('the app bar buttons turn from white to the surface color',
      (WidgetTester tester) async {
    final ScrollController controller = ScrollController();
    addTearDown(controller.dispose);
    final List<Color> colors = <Color>[];
    await tester.pumpWidget(
      MaterialApp(
        home: MediaDetailScaffold(
          controller: controller,
          title: 'Nosferatu',
          actions: <Widget>[
            MediaAppBarButton(
              controller: controller,
              builder: (Color c) {
                colors.add(c);
                return const SizedBox.square(dimension: 24);
              },
            ),
          ],
          children: <Widget>[
            for (int i = 0; i < 40; i++)
              SizedBox(height: 80, child: Text('$i')),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(colors.last, Colors.white);

    controller.jumpTo(mediaBackdropHeight);
    await tester.pump();
    final ThemeData theme = Theme.of(tester.element(find.byType(Scaffold)));
    expect(colors.last, theme.colorScheme.onSurface);
  });

  testWidgets('the refresh header locator is only there with pull to refresh',
      (WidgetTester tester) async {
    final ScrollController controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaDetailScaffold(
          controller: controller,
          title: 'Nosferatu',
          onRefresh: () async {},
          children: const <Widget>[],
        ),
      ),
    );
    expect(find.byType(HeaderLocator, skipOffstage: false), findsOneWidget);

    await pumpPage(tester, controller: controller);
    expect(find.byType(HeaderLocator, skipOffstage: false), findsNothing);
  });
}
