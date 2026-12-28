import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_navidrome/service_navidrome.dart';
import 'package:service_navidrome/src/widgets/navidrome_requests_tab.dart';

import 'aurral_monitoring_test.dart' as monitoring;

/// A fake Aurral that routes the Requests tab's endpoints: the queue page,
/// the followed-artists list, unified search, and track requests. [gated]
/// holds track requests until [gate] completes; [failSearch] answers the
/// search route with a 500; [artistsOnly] answers the search with artists
/// and no albums or tracks; [manyTracks] pads the track section so a
/// quick-nav jump has something to scroll to.
class _RequestsFake implements HttpClientAdapter {
  _RequestsFake({
    this.gated = false,
    this.failSearch = false,
    this.artistsOnly = false,
    this.manyTracks = false,
  });

  final bool gated;
  final bool failSearch;
  final bool artistsOnly;
  final bool manyTracks;
  final Completer<void> gate = Completer<void>();
  int queueRequests = 0;
  int searchRequests = 0;
  int trackRequests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String path = options.uri.path;
    if (path.endsWith('/api/requests/page')) {
      queueRequests++;
      return _json(<String, dynamic>{
        'items': <dynamic>[],
        'filters': <dynamic>[],
      });
    }
    if (path.endsWith('/api/library/artists')) {
      return _json(<dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'artistName': 'Alpha',
          'monitored': true,
        },
      ]);
    }
    if (path.endsWith('/api/search/unified')) {
      searchRequests++;
      if (failSearch) {
        return ResponseBody.fromString(
          '{}',
          500,
          headers: <String, List<String>>{
            'content-type': <String>['application/json'],
          },
        );
      }
      return _json(<String, dynamic>{
        'query': options.uri.queryParameters['q'] ?? '',
        'artists': <dynamic>[
          <String, dynamic>{
            'id': 'mbid-radio',
            'name': 'Radio Head',
            'disambiguation': 'alt rock',
            'hasMbid': true,
            'inLibrary': false,
          },
          <String, dynamic>{
            'id': 'mbid-gamma',
            'name': 'Gamma Band',
            'hasMbid': true,
            'inLibrary': true,
          },
        ],
        'albums': <dynamic>[],
        'tracks': artistsOnly
            ? <dynamic>[]
            : <dynamic>[
                <String, dynamic>{
                  'id': 't1',
                  'title': 'One',
                  'artistName': 'Artist A',
                },
                <String, dynamic>{
                  'id': 't2',
                  'title': 'Two',
                  'artistName': 'Artist B',
                },
                if (manyTracks)
                  for (int i = 3; i <= 12; i++)
                    <String, dynamic>{
                      'id': 't$i',
                      'title': 'Filler $i',
                      'artistName': 'Artist A',
                    },
              ],
      });
    }
    if (path.endsWith('/api/library/downloads/track')) {
      trackRequests++;
      if (gated) await gate.future;
      return _json(<String, dynamic>{
        'queued': true,
        'alreadyOwned': false,
        'reused': false,
      });
    }
    return _json(<String, dynamic>{});
  }

  ResponseBody _json(Object body) => ResponseBody.fromString(
        jsonEncode(body),
        200,
        headers: <String, List<String>>{
          'content-type': <String>['application/json'],
        },
      );

  @override
  void close({bool force = false}) {}
}

Future<void> _pumpTab(WidgetTester tester, _RequestsFake fake) async {
  final Dio dio = Dio(
    BaseOptions(
      baseUrl: 'http://aurral.test/',
    ),
  )..httpClientAdapter = fake;
  await tester.pumpWidget(
    ProviderScope(
      retry: (int _, Object __) => null,
      overrides: <Override>[
        instanceDioProvider(monitoring.aurralTestInstance)
            .overrideWith((ref) async => dio),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: NavidromeRequestsTab(
            instance: monitoring.aurralTestInstance,
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _submitSearch(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(TextField), query);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('albumRequestMessage', () {
    test('reports the queued job count as a number', () {
      expect(
        albumRequestMessage(
          const AurralAlbumRequestResult(queued: true, jobCount: 3),
        ),
        'Requested \u2014 Aurral will download 3 tracks.',
      );
    });

    test('singularises a single job', () {
      expect(
        albumRequestMessage(
          const AurralAlbumRequestResult(queued: true, jobCount: 1),
        ),
        'Requested \u2014 Aurral will download 1 track.',
      );
    });

    test('covers a queued result with no job count', () {
      expect(
        albumRequestMessage(
          const AurralAlbumRequestResult(queued: true),
        ),
        'Requested \u2014 Aurral is on it.',
      );
    });

    test('covers an album that is already available', () {
      expect(
        albumRequestMessage(
          const AurralAlbumRequestResult(),
        ),
        'That album is already available.',
      );
    });
  });

  group('NavidromeRequestsTab review fixes', () {
    testWidgets('a resubmitted search refetches instead of showing the cache',
        (WidgetTester tester) async {
      final _RequestsFake fake = _RequestsFake(failSearch: true);
      await _pumpTab(tester, fake);
      await _submitSearch(tester, 'radio');
      expect(
        find.text('Could not run that search. Try again.'),
        findsOneWidget,
      );
      expect(fake.searchRequests, 1);
      // The same query again: the fix drops the cached error so the search
      // actually reruns — "Try again" has to mean something.
      await tester.enterText(find.byType(TextField), 'radio');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.searchRequests, 2);
    });

    testWidgets('two rows can be in flight at once', (
      WidgetTester tester,
    ) async {
      final _RequestsFake fake = _RequestsFake(gated: true);
      await _pumpTab(tester, fake);
      await _submitSearch(tester, 'radio');
      // Add the first track, then the second while the first is still up.
      await tester.tap(find.text('Add').first);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('Add').first);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(fake.trackRequests, 2);
      // Both rows keep their spinner: the pending state is per row, not one
      // shared slot that the second tap steals.
      expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
      fake.gate.complete();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Added'), findsNWidgets(2));
    });

    testWidgets('a landed request refreshes the queue behind the search', (
      WidgetTester tester,
    ) async {
      final _RequestsFake fake = _RequestsFake();
      await _pumpTab(tester, fake);
      expect(fake.queueRequests, 1);
      await _submitSearch(tester, 'radio');
      await tester.tap(find.text('Add').first);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Added'), findsOneWidget);
      // Back to the queue view: the landed request invalidated the queue,
      // so it refetches instead of showing the pre-request cache.
      await tester.tap(find.byTooltip('Clear search'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.queueRequests, 2);
    });

    testWidgets('quick-nav chips zap to the results sections',
        (WidgetTester tester) async {
      final _RequestsFake fake = _RequestsFake(manyTracks: true);
      await _pumpTab(tester, fake);
      await _submitSearch(tester, 'radio');
      // One chip per section the results answer, with its count; the
      // empty Albums section gets no chip.
      expect(find.text('Artists (2)'), findsOneWidget);
      expect(find.text('Tracks (12)'), findsOneWidget);
      expect(find.textContaining('Albums'), findsNothing);

      ScrollableState resultsScroll() => tester.state(
            find.descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            ),
          );
      expect(resultsScroll().position.pixels, 0);
      await tester.tap(find.text('Tracks (12)'));
      await tester.pumpAndSettle();
      expect(resultsScroll().position.pixels, greaterThan(0));
    });

    testWidgets('search results name matching artists', (
      WidgetTester tester,
    ) async {
      final _RequestsFake fake = _RequestsFake();
      await _pumpTab(tester, fake);
      await _submitSearch(tester, 'radio');
      expect(find.text('Artists'), findsOneWidget);
      expect(find.text('Radio Head'), findsOneWidget);
      expect(find.text('alt rock'), findsOneWidget);
      // The in-library artist says so beside the name.
      expect(find.text('Gamma Band'), findsOneWidget);
      expect(find.text('In library'), findsOneWidget);
      // Tracks still render beside the artists.
      expect(find.text('One'), findsOneWidget);
    });

    testWidgets('an artist-only answer is still a result', (
      WidgetTester tester,
    ) async {
      final _RequestsFake fake = _RequestsFake(artistsOnly: true);
      await _pumpTab(tester, fake);
      await _submitSearch(tester, 'radio');
      expect(find.text('Radio Head'), findsOneWidget);
      expect(find.textContaining('No results'), findsNothing);
    });
  });
}
