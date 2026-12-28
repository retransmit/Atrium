import 'package:atrium/src/home_widget/upcoming_snapshot.dart';
import 'package:atrium/src/screens/calendar_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:service_lidarr/service_lidarr.dart';
import 'package:service_radarr/service_radarr.dart';
import 'package:service_silo/service_silo.dart';
import 'package:service_sonarr/service_sonarr.dart';

Instance _instance(String name, ServiceKind kind) => Instance(
      id: '$name-${kind.name}',
      name: name,
      kind: kind,
      localUrl: 'http://$name.test',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: const InstanceAuth.apiKey(apiKey: 'secret-key'),
    );

final Instance _sonarr = _instance('Home', ServiceKind.sonarr);
final Instance _radarr = _instance('Home', ServiceKind.radarr);
final Instance _lidarr = _instance('Home', ServiceKind.lidarr);

const SonarrSeries _show = SonarrSeries(id: 7, title: 'Stick', monitored: true);

int _ids = 0;

SonarrCalendarEvent _ep(DateTime airs, {int episode = 1, int season = 1, bool hasFile = false, Instance? on}) =>
    SonarrCalendarEvent(
      SonarrEpisode(
        id: ++_ids,
        seriesId: _show.id,
        seasonNumber: season,
        episodeNumber: episode,
        title: 'Episode $episode',
        hasFile: hasFile,
        monitored: true,
        airDateUtc: airs.toUtc().toIso8601String(),
        series: _show,
      ),
      on ?? _sonarr,
      posterUrl: 'http://Home.test/poster.jpg',
      backdropUrl: 'http://Home.test/fanart.jpg',
    );

RadarrCalendarEvent _movie(DateTime release, {int id = 550}) => RadarrCalendarEvent(
      RadarrMovie(
        id: id,
        title: 'Movie $id',
        inCinemas: release.toIso8601String(),
        monitored: true,
        hasFile: false,
      ),
      _radarr,
      DateTime(release.year, release.month),
    );

final Instance _silo = _instance('Silo', ServiceKind.silo);

SiloCalendarEvent _siloEp(
  DateTime day, {
  int episode = 1,
  int season = 1,
  DateTime? airAt,
}) =>
    SiloCalendarEvent(
      SiloCalendarItem(
        contentId: 'ep-$season-$episode',
        type: 'episode',
        title: 'Test Show',
        seriesId: 'series-1',
        seasonNumber: season,
        episodeNumber: episode,
        localAirDate: DateFormat('yyyy-MM-dd').format(day),
        airAt: airAt,
      ),
      _silo,
    );

SiloCalendarEvent _siloMovie(DateTime day, {DateTime? airAt}) =>
    SiloCalendarEvent(
      SiloCalendarItem(
        contentId: 'movie-1',
        type: 'movie',
        title: 'Test Movie',
        localAirDate: DateFormat('yyyy-MM-dd').format(day),
        airAt: airAt,
      ),
      _silo,
    );

void main() {
  final DateTime now = DateTime(2026, 12, 12, 10);
  final DateTime today = DateTime(2026, 12, 12);
  String dayKey(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  test('keeps only the next 7 days, in time order', () {
    final UpcomingSnapshot s = buildUpcomingSnapshot(
      <CalendarEvent>[
        _ep(today.add(const Duration(days: 7, hours: 10)), episode: 3),
        _ep(today.subtract(const Duration(hours: 4)), episode: 1),
        _ep(today.add(const Duration(hours: 21)), episode: 2),
        _ep(today.add(const Duration(days: 8)), episode: 4),
      ],
      now: now,
      hasServices: true,
    );
    expect(s.rows.map((UpcomingRow r) => r.day),
        <String>[dayKey(today), dayKey(today.add(const Duration(days: 7)))]);
  });

  test('one row per series per day with +N more', () {
    final DateTime at = today.add(const Duration(hours: 20));
    final UpcomingSnapshot s = buildUpcomingSnapshot(
      <CalendarEvent>[_ep(at, episode: 1), _ep(at, episode: 2), _ep(at, episode: 3)],
      now: now,
      hasServices: true,
    );
    expect(s.rows, hasLength(1));
    expect(s.rows.single.more, 2);
    expect(s.rows.single.title, 'Stick');
  });

  test('episode rows carry an air time, movies do not', () {
    final DateTime at = today.add(const Duration(hours: 21));
    final UpcomingSnapshot s = buildUpcomingSnapshot(
      <CalendarEvent>[_ep(at), _movie(today.add(const Duration(days: 2)))],
      now: now,
      hasServices: true,
    );
    expect(s.rows[0].airTime, DateFormat.jm().format(at));
    expect(s.rows[1].airTime, isNull);
    expect(s.rows[1].subtitle, endsWith('Movie'));
  });

  test('a Silo episode with an air instant carries its time', () {
    final DateTime airs = today.add(const Duration(hours: 21));
    final UpcomingSnapshot s = buildUpcomingSnapshot(
      <CalendarEvent>[_siloEp(airs, airAt: airs)],
      now: now,
      hasServices: true,
    );
    expect(s.rows.single.airTime, DateFormat.jm().format(airs));
  });

  test('a Silo episode without an air instant shows the day alone', () {
    final UpcomingSnapshot s = buildUpcomingSnapshot(
      <CalendarEvent>[_siloEp(today.add(const Duration(hours: 21)))],
      now: now,
      hasServices: true,
    );
    expect(s.rows.single.airTime, isNull);
  });

  test('a Silo movie carries no air time even with an instant', () {
    final DateTime day = today.add(const Duration(days: 2));
    final UpcomingSnapshot s = buildUpcomingSnapshot(
      <CalendarEvent>[
        _siloMovie(day, airAt: day.add(const Duration(hours: 20))),
      ],
      now: now,
      hasServices: true,
    );
    expect(s.rows.single.airTime, isNull);
  });

  test('day is the local calendar day', () {
    final UpcomingSnapshot s = buildUpcomingSnapshot(
      <CalendarEvent>[_ep(today.add(const Duration(hours: 23, minutes: 30)))],
      now: now,
      hasServices: true,
    );
    expect(s.rows.single.day, dayKey(today));
  });

  test('links', () {
    expect(upcomingRowLink(_ep(today)),
        'atrium://sonarr/series?id=7&instance=Home');
    expect(upcomingRowLink(_movie(today)),
        'atrium://radarr/movie?id=550&instance=Home');
    expect(
      upcomingRowLink(LidarrCalendarEvent(
        AlbumResource(id: 3, title: 'Album', releaseDate: today.toIso8601String()),
        _lidarr,
      )),
      'atrium://lidarr?instance=Home',
    );
    final Instance spaced = _instance('My Box', ServiceKind.sonarr);
    expect(upcomingRowLink(_ep(today, on: spaced)),
        'atrium://sonarr/series?id=7&instance=My+Box');
  });

  test('downloaded only when every event in the row has its file', () {
    final DateTime at = today.add(const Duration(hours: 20));
    UpcomingSnapshot build(List<bool> files) => buildUpcomingSnapshot(
          <CalendarEvent>[
            for (int i = 0; i < files.length; i++)
              _ep(at, episode: i + 1, hasFile: files[i]),
          ],
          now: now,
          hasServices: true,
        );
    expect(build(<bool>[true, false]).rows.single.downloaded, isFalse);
    expect(build(<bool>[true, true]).rows.single.downloaded, isTrue);
  });

  test('states', () {
    expect(
      buildUpcomingSnapshot(const <CalendarEvent>[], now: now, hasServices: false)
          .state,
      UpcomingSnapshotState.noServices,
    );
    expect(
      buildUpcomingSnapshot(const <CalendarEvent>[], now: now, hasServices: true)
          .state,
      UpcomingSnapshotState.empty,
    );
    expect(
      buildUpcomingSnapshot(<CalendarEvent>[_ep(today.add(const Duration(hours: 20)))],
              now: now, hasServices: true)
          .state,
      UpcomingSnapshotState.ok,
    );
  });

  test('json round trip leaves out urls', () {
    final UpcomingSnapshot s = buildUpcomingSnapshot(
      <CalendarEvent>[_ep(today.add(const Duration(hours: 20)))],
      now: now,
      hasServices: true,
    );
    s.rows.single.posterFile = '/data/poster.png';
    final String json = s.toJsonString();
    expect(json, isNot(contains('http')));
    expect(json, isNot(contains('secret-key')));
    final UpcomingSnapshot back = UpcomingSnapshot.fromJsonString(json)!;
    expect(back.state, s.state);
    expect(back.updatedAt, s.updatedAt);
    expect(back.lastAttemptFailed, s.lastAttemptFailed);
    final UpcomingRow a = s.rows.single;
    final UpcomingRow b = back.rows.single;
    expect(
      <Object?>[b.key, b.day, b.title, b.subtitle, b.more, b.airTime, b.downloaded, b.link, b.posterFile, b.tag],
      <Object?>[a.key, a.day, a.title, a.subtitle, a.more, a.airTime, a.downloaded, a.link, a.posterFile, a.tag],
    );
    expect(b.posterUrl, isNull);
  });

  group('tag', () {
    final DateTime at = today.add(const Duration(hours: 20));
    String tagOf(List<CalendarEvent> events) => buildUpcomingSnapshot(
          events,
          now: now,
          hasServices: true,
        ).rows.single.tag;

    test('one episode', () {
      expect(tagOf(<CalendarEvent>[_ep(at, season: 2, episode: 4)]), 'S2E4');
    });

    test('several episodes of a season are a range', () {
      expect(
        tagOf(<CalendarEvent>[
          _ep(at, season: 2, episode: 6),
          _ep(at, season: 2, episode: 4),
          _ep(at, season: 2, episode: 5),
        ]),
        'S2E4-E6',
      );
    });

    test('episodes with a gap show the first and a count, not a range', () {
      expect(
        tagOf(<CalendarEvent>[
          _ep(at, season: 2, episode: 6),
          _ep(at, season: 2, episode: 4),
        ]),
        'S2E4 +1',
      );
    });

    test('episodes across seasons show the first and a count', () {
      expect(
        tagOf(<CalendarEvent>[
          _ep(at, season: 1, episode: 10),
          _ep(at, season: 2, episode: 1),
        ]),
        'S1E10 +1',
      );
    });

    test('the same episode number in two seasons is not one episode', () {
      expect(
        tagOf(<CalendarEvent>[
          _ep(at, season: 1, episode: 1),
          _ep(at, season: 2, episode: 1),
        ]),
        'S1E1 +1',
      );
    });

    test('duplicate records of one episode count once', () {
      expect(
        tagOf(<CalendarEvent>[
          _ep(at, season: 2, episode: 4),
          _ep(at, season: 2, episode: 4),
          _ep(at, season: 2, episode: 6),
        ]),
        'S2E4 +1',
      );
    });

    test('a movie', () {
      expect(tagOf(<CalendarEvent>[_movie(today.add(const Duration(days: 1)))]),
          'Movie');
    });

    test('a Silo episode carries its code, not the movie fallback', () {
      expect(tagOf(<CalendarEvent>[_siloEp(at, season: 2, episode: 4)]), 'S2E4');
    });

    test('Silo episodes of a season are a range', () {
      expect(
        tagOf(<CalendarEvent>[
          _siloEp(at, season: 2, episode: 6),
          _siloEp(at, season: 2, episode: 4),
          _siloEp(at, season: 2, episode: 5),
        ]),
        'S2E4-E6',
      );
    });

    test('a Silo movie keeps the movie fallback', () {
      expect(
        tagOf(<CalendarEvent>[
          _siloMovie(today.add(const Duration(days: 1))),
        ]),
        'Movie',
      );
    });

    test('an album uses its type', () {
      LidarrCalendarEvent album(String? type) => LidarrCalendarEvent(
            AlbumResource(
              id: 3,
              title: 'Album',
              albumType: type,
              releaseDate: today.add(const Duration(days: 1)).toIso8601String(),
            ),
            _lidarr,
          );
      expect(tagOf(<CalendarEvent>[album('EP')]), 'EP');
      expect(tagOf(<CalendarEvent>[album(null)]), 'Album');
    });
  });
}
