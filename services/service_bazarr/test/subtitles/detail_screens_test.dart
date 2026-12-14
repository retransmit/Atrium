import 'package:core_subtitles/core_subtitles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_bazarr/src/bazarr_movie_detail_screen.dart';
import 'package:service_bazarr/src/bazarr_series_detail_screen.dart';
import 'package:service_bazarr/src/models/bazarr_models.dart';

import '../support/fake_scheduler.dart';
import 'subtitle_test_support.dart';

void main() {
  late FakeSubtitlesApi api;
  late FakeScheduler scheduler;

  setUp(() {
    api = FakeSubtitlesApi();
    scheduler = FakeScheduler();
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    BazarrMovie Function()? movie,
    BazarrSeries Function()? series,
  }) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        retry: (int _, Object __) => null,
        overrides: subtitleOverrides(
          api: api,
          scheduler: scheduler,
          movie: movie,
          series: series,
          profiles: () => <BazarrLanguageProfile>[
            ...profilesFixture,
            ...seriesProfiles,
          ],
        ),
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the movie screen lists the subtitles with their actions',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const BazarrMovieDetailScreen(
        instance: bazarr,
        radarrId: 42,
        title: 'Film',
      ),
    );
    expect(find.text('German'), findsOneWidget);
    expect(find.text('External · SRT · 84 KB'), findsOneWidget);
    expect(find.bySemanticsLabel('Search French subtitles'), findsOneWidget);
    expect(find.bySemanticsLabel('Language profile: Default'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Search French subtitles'));
    await settle(tester);
    expect(api.calls, <String>['search m42 fr']);
  });

  testWidgets('the series screen opens an episode sheet from its card',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const BazarrSeriesDetailScreen(instance: bazarr, series: seriesFixture),
    );
    expect(find.text('S02E01 · Episode 1'), findsOneWidget);
    expect(find.byType(SubtitleTrackChip), findsNWidgets(5));

    await tester.tap(find.text('S02E01 · Episode 1'));
    await tester.pumpAndSettle();
    expect(find.text('S02E01 subtitles'), findsOneWidget);
    expect(find.text('S01E02'), findsOneWidget);
  });

  testWidgets('the movie screen shows what Bazarr knows about the movie',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const BazarrMovieDetailScreen(
        instance: bazarr,
        radarrId: 42,
        title: 'Film',
      ),
      movie: () => movieFixture.copyWith(
        year: 1922,
        monitored: true,
        overview: 'A vampire comes to town.',
        sceneName: 'Film.1922.1080p',
        path: '/movies/Film (1922)/Film.mkv',
        tags: <String>['classics'],
        imdbId: 'tt0013442',
      ),
    );

    expect(find.text('1922'), findsOneWidget);
    expect(find.text('Monitored'), findsOneWidget);
    expect(find.text('1 missing'), findsOneWidget);
    expect(find.text('A vampire comes to town.'), findsWidgets);
    expect(find.text('Details'), findsOneWidget);
    for (final String value in <String>[
      'English',
      'Film.1922.1080p',
      '/movies/Film (1922)/Film.mkv',
      'classics',
      'tt0013442',
    ]) {
      expect(find.text(value), findsWidgets, reason: value);
    }
  });

  testWidgets('the series screen shows its details above the episodes',
      (WidgetTester tester) async {
    await pumpScreen(
      tester,
      const BazarrSeriesDetailScreen(instance: bazarr, series: seriesFixture),
      series: () => seriesFixture.copyWith(
        ended: true,
        seriesType: 'standard',
        episodeFileCount: 2,
        lastAired: '2010-03-01T12:00:00Z',
        tvdbId: 81189,
      ),
    );

    expect(find.text('Standard'), findsOneWidget);
    expect(find.text('Ended'), findsOneWidget);
    expect(find.text('2 files'), findsOneWidget);
    expect(find.text('Subtitles complete'), findsOneWidget);
    expect(find.text('2010-03-01'), findsOneWidget);
    expect(find.text('81189'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Details')).dy,
      lessThan(tester.getTopLeft(find.text('Episodes')).dy),
    );
    expect(find.text('S02E01 · Episode 1'), findsOneWidget);
  });
}
