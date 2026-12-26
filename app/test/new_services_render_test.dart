import 'dart:convert';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_ui/core_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_bazarr/service_bazarr.dart';
import 'package:service_seerr/service_seerr.dart';
import 'package:service_lidarr/service_lidarr.dart';
import 'package:service_ombi/service_ombi.dart';
import 'package:service_plex/service_plex.dart';
import 'package:service_radarr/service_radarr.dart';
import 'package:service_sabnzbd/service_sabnzbd.dart';
import 'package:service_tautulli/service_tautulli.dart';
import 'package:service_myspeed/service_myspeed.dart';
import 'package:service_adguard_home/service_adguard_home.dart';
import 'package:service_aria2/service_aria2.dart';
import 'package:service_bookorbit/service_bookorbit.dart';
import 'package:atrium/src/preferences.dart';
import 'package:atrium/src/screens/calendar_screen.dart';

/// Deterministic render tests for the service modules added in the final pass.
///
/// Emulator UI-automation of the Add-service dropdown proved flaky, so instead
/// of driving taps we pump each `*Home` widget directly with its leaf data
/// provider overridden to fixed data. This exercises the real widget tree of
/// each new module and asserts it renders the expected content - proving the
/// screens are wired and build, not just that they compile.
Instance _instance(ServiceKind kind) => Instance(
      id: 'test-${kind.name}',
      name: 'Test ${kind.displayName}',
      kind: kind,
      localUrl: 'http://localhost',
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: const InstanceAuth.apiKey(apiKey: 'k'),
    );

Future<void> _pump(
  WidgetTester tester,
  List<Override> overrides,
  Widget home, {
  int pumps = 1,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AtriumTheme.light(null),
        home: Scaffold(body: home),
      ),
    ),
  );
  // Overridden FutureProviders complete on the next microtask; each pump
  // surfaces one async stage. Screens with nested providers (e.g. Plex:
  // libraries → items grid) need more than one. pumpAndSettle would hang on
  // the loading spinner, so we pump a fixed number of frames instead.
  for (int i = 0; i < pumps; i++) {
    await tester.pump();
  }
}

/// Keeps CalendarScreen from reaching for the real settings box.
class _FakePreferencesController extends PreferencesController {
  @override
  Preferences build() => const Preferences();
}

/// Answers Ombi's music switch and pending movie list.
class _OmbiAnswers implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String path = options.uri.path;
    final Object body;
    if (path == '/api/v1/Lidarr/enabled') {
      body = false;
    } else if (path.startsWith('/api/v2/Requests/movie/pending/')) {
      // The one-row call the chips are counted from, and the list itself.
      body = <String, dynamic>{
        'total': 1,
        'collection': <Object>[
          <String, dynamic>{
            'id': 1,
            'title': 'Arrival',
            'approved': false,
            'available': false,
            'denied': false,
            'requestedUser': <String, dynamic>{'userName': 'alice'},
          },
        ],
      };
    } else {
      body = <String, dynamic>{};
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// A minimal BookOrbit stand-in: the routes the home screen reads, answered
/// with fixed rows, so the render test never touches the network.
class _FakeBookOrbitAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String path = options.uri.path.replaceFirst(RegExp(r'^/'), '');
    final String key = '${options.method} $path';
    Map<String, dynamic>? body;
    switch (key) {
      case 'GET api/v1/libraries':
        body = <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 6,
              'name': 'Audio and Books',
              'bookCount': 10,
            },
            <String, dynamic>{'id': 7, 'name': 'Comics', 'bookCount': 2},
          ],
        };
      case 'POST api/v1/books/query':
        body = <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 10085,
              'title': '11/22/63',
              'authors': <String>['Stephen King'],
              'status': 'present',
              'libraryId': 6,
              'hasCover': false,
              'coverVersion': '',
            },
          ],
          'total': 1,
        };
      case 'GET api/v1/book-requests':
        body = <String, dynamic>{
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 424,
              'title': "Break 'em Up",
              'mediaKind': 'ebook',
              'status': 'approved',
              'authors': <String>['Zephyr Teachout'],
              'targetLibraryId': 6,
              'targetLibraryName': 'Audio and Books',
              'createdAt': '2026-12-01T10:00:00.000Z',
            },
          ],
          'total': 1,
        };
      case 'GET api/v1/book-requests/summary':
        body = <String, dynamic>{
          'pending': 1,
          'active': 0,
          'mine': 0,
          'mineTotal': 0,
          'allTotal': 1,
        };
    }
    if (body == null) {
      return ResponseBody.fromString(
        '{"statusCode":404,"message":"Cannot $key"}',
        404,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets('BookOrbitHome renders the library and the request queue',
      (WidgetTester tester) async {
    final Instance instance = _instance(ServiceKind.bookorbit);
    final Dio dio = Dio(BaseOptions(baseUrl: 'http://bookorbit.test/'))
      ..httpClientAdapter = _FakeBookOrbitAdapter();
    addTearDown(() => dio.close(force: true));
    await _pump(
      tester,
      <Override>[
        bookorbitApiProvider(instance).overrideWith(
          (Ref ref) async => BookOrbitApi(dio),
        ),
      ],
      BookOrbitHome(instance: instance),
      pumps: 8,
    );
    // The overridden api provider hands out a real Dio, whose request path
    // waits on a timer; fake time has to pass for the answers to land.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    // The library tab: the library selector and a book card.
    expect(find.text('Audio and Books'), findsWidgets);
    expect(find.text('11/22/63'), findsOneWidget);
    // The requests tab is built beside it in the IndexedStack.
    expect(find.text("Break 'em Up", skipOffstage: false), findsWidgets);
    expect(find.text('Requests'), findsWidgets);
  });

  testWidgets('SabnzbdHome renders queue slots', (WidgetTester tester) async {
    final Instance instance = _instance(ServiceKind.sabnzbd);
    await _pump(
      tester,
      <Override>[
        sabQueueProvider(instance).overrideWith(
          (Ref ref) async => const SabQueue(
            status: 'Downloading',
            speed: '1.2 M',
            slots: <SabSlot>[
              SabSlot(
                nzoId: '1',
                filename: 'Ubuntu.24.04.iso',
                percentage: '45',
                status: 'Downloading',
                timeleft: '0:05:00',
              ),
            ],
          ),
        ),
      ],
      SabnzbdHome(instance: instance),
    );
    expect(find.text('Ubuntu.24.04.iso'), findsOneWidget);
  });

  testWidgets('TautulliHome renders active streams',
      (WidgetTester tester) async {
    final Instance instance = _instance(ServiceKind.tautulli);
    await _pump(
      tester,
      <Override>[
        tautulliActivityProvider(instance).overrideWith(
          (Ref ref) async => const TautulliActivity(
            streamCount: 1,
            sessions: <TautulliSession>[
              TautulliSession(
                friendlyName: 'Alice',
                fullTitle: 'The Matrix',
                progressPercent: 30,
                state: 'playing',
                player: 'Living Room TV',
              ),
            ],
          ),
        ),
      ],
      TautulliHome(instance: instance),
    );
    expect(find.text('The Matrix'), findsOneWidget);
  });

  testWidgets('OmbiHome renders a pending request',
      (WidgetTester tester) async {
    final Instance instance = _instance(ServiceKind.ombi);
    await _pump(
      tester,
      <Override>[
        instanceDioProvider(instance).overrideWith(
          (Ref ref) async => Dio(BaseOptions(baseUrl: 'http://localhost/'))
            ..httpClientAdapter = _OmbiAnswers(),
        ),
      ],
      OmbiHome(instance: instance),
      pumps: 6,
    );
    // Unlike the overridden leaf providers above, this goes through a real
    // Dio, whose request path waits on a timer, so fake time has to pass.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Arrival'), findsOneWidget);
    expect(find.text('Approve'), findsOneWidget);
  });

  testWidgets('SeerrHome renders a request with its media details',
      (WidgetTester tester) async {
    final Instance instance = _instance(ServiceKind.seerr);
    await _pump(
      tester,
      <Override>[
        seerrRequestsProvider(instance).overrideWith(
          (Ref ref) async => const <SeerrRequest>[
            SeerrRequest(
              id: 1,
              status: 1,
              type: 'movie',
              media: SeerrMedia(mediaType: 'movie', tmdbId: 603, status: 5),
              requestedBy: SeerrUser(displayName: 'Bob'),
            ),
          ],
        ),
        // The request tile resolves the title from Seerr's media details.
        seerrMediaDetailsProvider(
          (instance: instance, mediaType: 'movie', tmdbId: 603),
        ).overrideWith(
          (Ref ref) async => const SeerrDiscoverResult(
            id: 603,
            mediaType: 'movie',
            title: 'The Matrix',
          ),
        ),
      ],
      SeerrHome(instance: instance),
      pumps: 4,
    );
    expect(find.text('The Matrix'), findsOneWidget);
    // The redesigned SeerrRequestCard shows the requester name next to an
    // avatar (no "Requested by:" prefix).
    expect(find.text('Bob'), findsOneWidget);
  });

  testWidgets('BazarrHome renders wanted-subtitles rows',
      (WidgetTester tester) async {
    final Instance instance = _instance(ServiceKind.bazarr);
    await _pump(
      tester,
      <Override>[
        bazarrBadgesProvider(instance).overrideWith(
          (Ref ref) async =>
              const BazarrBadges(episodes: 3, movies: 1, providers: 5),
        ),
        bazarrWantedProvider(instance).overrideWith(
          (Ref ref) async => const <BazarrWantedRow>[
            BazarrWantedRow(
              title: 'Breaking Bad',
              subtitle: 'S01E01 · Pilot',
              missing: <BazarrSubtitle>[
                BazarrSubtitle(name: 'English', code2: 'en')
              ],
              isMovie: false,
            ),
          ],
        ),
        bazarrSeriesProvider(instance).overrideWith(
          (Ref ref) async => const <BazarrSeries>[],
        ),
        bazarrMoviesProvider(instance).overrideWith(
          (Ref ref) async => const <BazarrMovie>[],
        ),
      ],
      BazarrHome(instance: instance),
    );
    // Wanted is the third tab now; switch to it before asserting.
    await tester.tap(find.text('Wanted'));
    await tester.pump(); // register the tap, start the tab animation
    await tester.pump(const Duration(milliseconds: 400)); // finish animation
    await tester.pump(); // let the wanted provider resolve and render
    expect(find.text('Breaking Bad'), findsOneWidget);
  });

  testWidgets('PlexHome renders hub sections', (WidgetTester tester) async {
    final Instance instance = _instance(ServiceKind.plex);
    await _pump(
      tester,
      <Override>[
        // A throwaway PlexApi so the poster card can call imageUrl() without a
        // live connection; the test asserts on the title, not the poster.
        plexApiProvider(instance).overrideWith(
          (Ref ref) async => PlexApi(Dio(), token: 'tok'),
        ),
        plexLibrariesProvider(instance).overrideWith(
          (Ref ref) async => const <PlexLibrary>[
            PlexLibrary(key: '1', title: 'Movies', type: 'movie'),
          ],
        ),
        // No active streams: the Now Streaming row renders nothing (and the
        // real sessions poller must not run in tests).
        plexSessionsProvider(instance).overrideWith(
          (Ref ref) async => const <PlexSession>[],
        ),
        // The Home tab is the default view, so it renders the on-deck and
        // recently-added rows rather than a library grid.
        plexOnDeckProvider(instance).overrideWith(
          (Ref ref) async => const <PlexMetadata>[
            PlexMetadata(
              ratingKey: '10',
              title: 'Blade Runner',
              year: 1982,
              type: 'movie',
              viewOffset: 600000,
              duration: 6000000,
            ),
          ],
        ),
        plexRecentlyAddedProvider(instance).overrideWith(
          (Ref ref) async => const <PlexMetadata>[],
        ),
        // The hub renders a row per library, so its items provider must be
        // overridden too (a real fetch would leave a pending timer).
        plexItemsProvider((instance, '1')).overrideWith(
          (Ref ref) async => const <PlexMetadata>[],
        ),
      ],
      PlexHome(instance: instance),
      pumps: 4,
    );
    expect(find.text('Continue Watching'), findsOneWidget);
    // Once in the featured hero, once in the Continue Watching row.
    expect(find.text('Blade Runner'), findsNWidgets(2));
    expect(find.text('Movies'), findsOneWidget);
  });

  testWidgets('CalendarScreen renders Radarr aggregated entries',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final Instance radarr = _instance(ServiceKind.radarr);
    // The screen reads the test's clock, which stands still; the real time
    // would already be after it and count as upcoming.
    final DateTime airDate = clock.now();

    await _pump(
      tester,
      <Override>[
        preferencesProvider.overrideWith(_FakePreferencesController.new),
        activeInstancesProvider.overrideWith(
          (Ref ref) => <Instance>[radarr],
        ),
        radarrApiProvider(radarr).overrideWith(
          (Ref ref) async => RadarrApi(Dio(), apiKey: 'k'),
        ),
        radarrCalendarProvider.overrideWith(
          (Ref ref, (Instance, DateTime, bool) key) async => <RadarrMovie>[
            RadarrMovie(
              id: 1,
              title: 'Inception',
              year: 2010,
              inCinemas: airDate.toIso8601String(),
              monitored: true,
              hasFile: false,
            ),
          ],
        ),
      ],
      const CalendarScreen(),
      pumps: 3,
    );

    expect(find.text('Inception'), findsOneWidget);
    expect(find.text('Missing'), findsOneWidget);
  });

  testWidgets('CalendarScreen renders Lidarr aggregated entries',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final Instance lidarr = _instance(ServiceKind.lidarr);
    final DateTime airDate = DateTime.now();

    await _pump(
      tester,
      <Override>[
        preferencesProvider.overrideWith(_FakePreferencesController.new),
        activeInstancesProvider.overrideWith(
          (Ref ref) => <Instance>[lidarr],
        ),
        lidarrApiProvider(lidarr).overrideWith(
          (Ref ref) => LidarrApi(Dio()),
        ),
        lidarrCalendarProvider.overrideWith(
          (Ref ref, (Instance, DateTime) key) async => <AlbumResource>[
            AlbumResource(
              id: 42,
              title: 'A Moon Shaped Pool',
              releaseDate: airDate.toIso8601String(),
              albumType: 'Studio',
              monitored: true,
              artistId: 10,
              artist: const ArtistResource(
                id: 10,
                artistName: 'Radiohead',
              ),
              statistics: const AlbumStatisticsResource(
                trackFileCount: 11,
                percentOfTracks: 100.0,
              ),
            ),
          ],
        ),
      ],
      const CalendarScreen(),
      pumps: 3,
    );

    expect(find.text('Radiohead - A Moon Shaped Pool'), findsOneWidget);
    expect(find.text('Downloaded'), findsOneWidget);
  });

  testWidgets('MySpeedHome renders', (WidgetTester tester) async {
    final Instance myspeed = _instance(ServiceKind.myspeed);
    await _pump(
      tester,
      <Override>[
        myspeedStatusProvider(myspeed).overrideWith(
          (ref) async => const MySpeedStatus(isRunning: false),
        ),
      ],
      MySpeedHome(instance: myspeed),
      pumps: 2,
    );

    expect(find.text('Execution status'), findsOneWidget);
    expect(find.text('Idle'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('AdguardHomeShell renders protection and the statistics',
      (WidgetTester tester) async {
    final Instance instance = _instance(ServiceKind.adguardHome);
    await _pump(
      tester,
      <Override>[
        adguardHomeStatusProvider(instance).overrideWith(
          (Ref ref) async => AdguardHomeStatus(
            version: 'v0.107.79',
            running: true,
            protectionEnabled: true,
            pauseLeft: Duration.zero,
            readAt: DateTime(2026, 10, 7),
          ),
        ),
        adguardHomeStatsProvider(instance).overrideWith(
          (Ref ref) async => const AdguardHomeStats(queries: 68),
        ),
        adguardHomeStatsPeriodProvider(instance)
            .overrideWith((Ref ref) async => const Duration(hours: 24)),
        // The tab shows the rules on the blocklists beside the statistics.
        adguardHomeFilteringProvider(instance)
            .overrideWith((Ref ref) async => const AdguardHomeFiltering()),
      ],
      AdguardHomeShell(instance: instance),
      pumps: 2,
    );

    expect(find.text('Protection is on'), findsOneWidget);
    expect(find.text('DNS queries'), findsOneWidget);
    expect(find.text('68'), findsOneWidget);
  });

  testWidgets('Aria2Home renders the daemon totals and the active download',
      (WidgetTester tester) async {
    final Instance instance = _instance(ServiceKind.aria2);
    await _pump(
      tester,
      <Override>[
        aria2SnapshotProvider(instance).overrideWith(
          (Ref ref) async => Aria2Snapshot(
            stat: const Aria2GlobalStat(
              downloadSpeed: 1048576,
              uploadSpeed: 0,
              numActive: 1,
              numWaiting: 0,
              numStopped: 0,
            ),
            version: const Aria2Version(version: '1.37.0'),
            active: const <Aria2Download>[
              Aria2Download(
                gid: '2089b05ecca3d829',
                status: 'active',
                totalLength: 1000000,
                completedLength: 250000,
                downloadSpeed: 1048576,
                files: <Aria2File>[
                  Aria2File(path: '/downloads/ubuntu.iso'),
                ],
              ),
            ],
            waiting: const <Aria2Download>[],
            stopped: const <Aria2Download>[],
          ),
        ),
      ],
      Aria2Home(instance: instance),
      pumps: 2,
    );

    // Download rate is rendered both in the hero telemetry card and the active download row.
    expect(find.text('1.0 MB/s'), findsNWidgets(2));
    expect(find.text('aria2'), findsOneWidget);
    expect(find.text('1.37.0'), findsOneWidget);
    // The active download is named after its file, since aria2 has no name of
    // its own for a plain HTTP download.
    expect(find.text('ubuntu.iso'), findsOneWidget);
    expect(find.text('Active (1)'), findsOneWidget);
    expect(find.text('Queued (0)'), findsOneWidget);
  });
}
