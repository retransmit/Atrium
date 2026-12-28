import 'package:atrium/src/dashboard/widgets/upcoming_widget.dart';
import 'package:atrium/src/screens/calendar_groups.dart';
import 'package:atrium/src/screens/calendar_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_silo/service_silo.dart';

Instance makeSilo() {
  const String fixtureKey = 'silo-' 'key';
  return Instance(
    id: 'silo-1',
    name: 'Silo',
    kind: ServiceKind.silo,
    localUrl: 'http://silo.test',
    externalUrl: '',
    urlMode: UrlMode.auto,
    auth: InstanceAuth.apiKey(apiKey: fixtureKey),
  );
}

SiloCalendarItem episode({
  String contentId = 'ep-1',
  String seriesId = 'series-1',
  int season = 1,
  int number = 1,
  String? episodeTitle = 'Pilot',
  String? localAirDate = '2026-12-28',
  String? airDate,
  DateTime? airAt,
}) =>
    SiloCalendarItem(
      contentId: contentId,
      type: 'episode',
      title: 'Test Show',
      episodeTitle: episodeTitle,
      seriesId: seriesId,
      seasonNumber: season,
      episodeNumber: number,
      localAirDate: localAirDate,
      airDate: airDate,
      airAt: airAt,
      posterUrl: '/api/v2/artwork/x.webp?exp=1&sig=b',
    );

SiloCalendarItem movie({
  String contentId = 'movie-1',
  String title = 'Test Movie',
  List<String> badges = const <String>[],
}) =>
    SiloCalendarItem(
      contentId: contentId,
      type: 'movie',
      title: title,
      localAirDate: '2026-12-25',
      badges: badges,
    );

void main() {
  group('SiloCalendarEvent wording', () {
    test('an episode names its series and code', () {
      final SiloCalendarEvent e = SiloCalendarEvent(episode(), makeSilo());
      expect(e.title, 'Test Show - S01E01');
      expect(e.subtitle, 'S01E01 - Pilot');
      expect(e.primaryTitle, 'Test Show');
      expect(e.hasFile, isFalse);
      expect(e.monitored, isTrue);
      expect(e.date, DateTime(2026, 12, 28));
    });

    test('an episode without a title rides the bare code', () {
      final SiloCalendarEvent e =
          SiloCalendarEvent(episode(episodeTitle: null), makeSilo());
      expect(e.subtitle, 'S01E01');
    });

    test('a movie rides its badges, capitalized', () {
      final SiloCalendarEvent badged =
          SiloCalendarEvent(movie(badges: <String>['digital']), makeSilo());
      expect(badged.title, 'Test Movie');
      expect(badged.subtitle, 'Digital');
      final SiloCalendarEvent plain = SiloCalendarEvent(movie(), makeSilo());
      expect(plain.subtitle, 'Movie');
    });

    test('the date falls back to the server day', () {
      final SiloCalendarEvent e = SiloCalendarEvent(
        episode(localAirDate: null, airDate: '2026-12-25'),
        makeSilo(),
      );
      expect(e.date, DateTime(2026, 12, 25));
    });

    test('the artwork route resolves against the native address', () {
      final SiloCalendarEvent e = siloCalendarEvent(makeSilo(), episode());
      expect(
        e.posterUrl,
        'http://silo.test/api/v2/artwork/x.webp?exp=1&sig=b',
      );
    });
  });

  group('the air instant decides aired-vs-upcoming', () {
    test('an episode is upcoming until its air instant, not its day', () {
      final SiloCalendarEvent e = SiloCalendarEvent(
        episode(airAt: DateTime.utc(2026, 12, 28, 2)),
        makeSilo(),
      );
      // The server's day has begun but the instant has not: reading the
      // day's midnight called this Missing an hour before it aired.
      expect(
        calendarStatusOf(e, DateTime.utc(2026, 12, 28, 1)),
        CalendarStatus.upcoming,
      );
      expect(
        calendarStatusOf(e, DateTime.utc(2026, 12, 28, 3)),
        CalendarStatus.missing,
      );
    });

    test('the day dots read the air instant, not the server day', () {
      // The grid's dot and the tile must agree: a UTC viewer at 01:00Z
      // with an episode airing 02:00Z on its server day reads Upcoming
      // on the tile, and the day's dot - reading the day, which had
      // already begun - said Missing.
      final SiloCalendarEvent e = SiloCalendarEvent(
        episode(airAt: DateTime.utc(2026, 12, 28, 2)),
        makeSilo(),
      );
      final ({bool downloaded, bool upcoming, bool missing}) dots =
          calendarDayDots(<CalendarEvent>[e], DateTime.utc(2026, 12, 28, 1));
      expect(dots.upcoming, isTrue);
      expect(dots.missing, isFalse);
      expect(dots.downloaded, isFalse);
    });

    test('without an air instant the episode stays upcoming until its day passes', () {
      // The server carries no air_at: the instant is unknown, and the
      // day's midnight must not stand in for one - calling the episode
      // missing from the day's first minute would declare it unaired
      // before it could have aired.
      final SiloCalendarEvent e = SiloCalendarEvent(episode(), makeSilo());
      expect(e.airInstant, isNull);
      expect(e.date, DateTime(2026, 12, 28));
      expect(
        calendarStatusOf(e, DateTime(2026, 12, 28, 12)),
        CalendarStatus.upcoming,
      );
      expect(
        calendarStatusOf(e, DateTime(2026, 12, 28, 23, 59)),
        CalendarStatus.upcoming,
      );
      // Once the server day itself has passed with no file, the day is
      // all there is and the release is missing.
      expect(
        calendarStatusOf(e, DateTime(2026, 12, 29)),
        CalendarStatus.missing,
      );
    });

    test('the day dots keep an unstamped episode upcoming on its day', () {
      // The grid's dot and the tile read the same status: an unknown
      // airtime must not flip the day to Missing before the day is over.
      final SiloCalendarEvent e = SiloCalendarEvent(episode(), makeSilo());
      final ({bool downloaded, bool upcoming, bool missing}) dots =
          calendarDayDots(<CalendarEvent>[e], DateTime(2026, 12, 28, 9));
      expect(dots.upcoming, isTrue);
      expect(dots.missing, isFalse);
      expect(dots.downloaded, isFalse);
    });
  });

  group('globalCalendarProvider folds Silo in', () {
    test('the instance calendar rides the month key', () async {
      final Instance silo = makeSilo();
      final DateTime month = DateTime(2026, 12);
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          activeInstancesProvider.overrideWithValue(<Instance>[silo]),
          siloCalendarProvider((silo, month, false)).overrideWith(
            (Ref ref) async => <SiloCalendarItem>[episode(), movie()],
          ),
        ],
      );
      addTearDown(container.dispose);
      // Keep the autoDispose provider alive across the async gap: a read
      // with no listener disposes it mid-load and the pending future then
      // completes into a disposed element.
      container.listen(globalCalendarProvider((month, false)), (_, __) {});

      final List<CalendarEvent> events =
          await container.read(globalCalendarProvider((month, false)).future);

      expect(events, hasLength(2));
      expect(
        events.every((CalendarEvent e) => e is SiloCalendarEvent),
        isTrue,
      );
      expect(events.first.date, DateTime(2026, 12, 28));
    });
  });

  group('groupCalendarEvents folds silo rows', () {
    test('episodes of one series on one day share a row', () {
      final Instance silo = makeSilo();
      final List<CalendarGroup> groups = groupCalendarEvents(<CalendarEvent>[
        siloCalendarEvent(silo, episode(contentId: 'ep-1')),
        siloCalendarEvent(silo, episode(contentId: 'ep-2', number: 2)),
      ]);
      expect(groups, hasLength(1));
      expect(groups.single.more, 1);
      expect(groups.single.first.primaryTitle, 'Test Show');
    });

    test('another series is another row; a movie keeps its own', () {
      final Instance silo = makeSilo();
      final List<CalendarGroup> groups = groupCalendarEvents(<CalendarEvent>[
        siloCalendarEvent(silo, episode()),
        siloCalendarEvent(
            silo, episode(seriesId: 'series-2', contentId: 'ep-2')),
        siloCalendarEvent(silo, movie()),
      ]);
      expect(groups, hasLength(3));
    });

    test('an episode arriving twice counts once', () {
      final Instance silo = makeSilo();
      final SiloCalendarEvent e = siloCalendarEvent(silo, episode());
      final List<CalendarGroup> groups =
          groupCalendarEvents(<CalendarEvent>[e, e]);
      expect(groups, hasLength(1));
      expect(groups.single.more, 0);
    });
  });

  testWidgets('DashboardUpcomingWidget shows silo releases',
      (WidgetTester tester) async {
    final Instance silo = makeSilo();
    final DateTime tomorrow = DateTime.now().add(const Duration(days: 1));
    String day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          for (final DateTime m in upcomingWindowMonths(DateTime.now()))
            globalCalendarProvider((m, false))
                .overrideWith((Ref ref) async => <CalendarEvent>[
                      siloCalendarEvent(
                        silo,
                        episode(localAirDate: day(tomorrow)),
                      ),
                    ]),
        ],
        child: const MaterialApp(
          home: Scaffold(body: DashboardUpcomingWidget()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Upcoming releases'), findsOneWidget);
    expect(find.textContaining('Test Show'), findsOneWidget);
  });
}
