import 'dart:convert';
import 'dart:typed_data';

import 'package:atrium/src/screens/silo_search.dart';
import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_jellyfin/service_jellyfin.dart';

const String _apiKey = 'silo-key-1';

JellyfinItem hit(String type, {String? seriesName, String name = 'Hit'}) =>
    JellyfinItem(id: 'item-1', name: name, type: type, seriesName: seriesName);

JellyfinItem episode(String id, String name, {String? seriesName}) =>
    JellyfinItem(id: id, name: name, type: 'Episode', seriesName: seriesName);

/// Mirrors the compat surface for one search: `/Users/Me` for the token
/// identity, the search path for the hits, and per-episode detail paths.
/// A detail path mapped to an int answers that status instead of a body.
class _FakeCompat implements HttpClientAdapter {
  _FakeCompat({required this.searchItems, required this.details});

  final List<Object> searchItems;
  final Map<String, Object> details;
  final List<String> paths = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.path);
    final Object body;
    final int status;
    if (options.path == 'Users/Me') {
      body = <String, Object>{
        'Id': 'user-1',
        'Name': 'silo-profile',
        'ServerId': 'srv-1',
      };
      status = 200;
    } else if (options.path == 'Users/user-1/Items') {
      body = <String, Object>{'Items': searchItems};
      status = 200;
    } else if (details.containsKey(options.path)) {
      final Object detail = details[options.path]!;
      if (detail is int) {
        body = <String, Object>{};
        status = detail;
      } else {
        body = detail;
        status = 200;
      }
    } else {
      body = <String, Object>{};
      status = 404;
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

JellyfinClient _fakeClient(_FakeCompat fake) {
  const String base = 'http://silo-compat.example.test:8096/';
  final Dio dio = Dio(BaseOptions(baseUrl: base))..httpClientAdapter = fake;
  return JellyfinClient(
    dio: dio,
    baseUrl: Uri.parse(base),
    username: '',
    password: '',
    deviceId: 'device-1',
    apiKey: _apiKey,
  );
}

const Instance silo = Instance(
  id: 'silo-1',
  name: 'Silo',
  kind: ServiceKind.silo,
  localUrl: 'http://silo.test',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.apiKey(apiKey: 'k'),
);

void main() {
  group('siloSearchHitLabel', () {
    test('names the three kinds the way the requestable section words them',
        () {
      expect(siloSearchHitLabel(hit('Movie')), 'Movie');
      expect(siloSearchHitLabel(hit('Series')), 'Series');
      expect(
        siloSearchHitLabel(hit('Episode', seriesName: 'Foundation')),
        'Episode of Foundation',
      );
    });

    test('an episode without its series names itself alone', () {
      expect(siloSearchHitLabel(hit('Episode')), 'Episode');
      expect(siloSearchHitLabel(hit('Episode', seriesName: '')), 'Episode');
    });

    test('kinds outside the three ride unlabeled rather than guessed', () {
      expect(siloSearchHitLabel(hit('Season')), isNull);
      expect(siloSearchHitLabel(hit('MusicAlbum')), isNull);
    });

    test(
        'a resolved series name outranks the hit\'s own, and empties fall back',
        () {
      expect(
        siloSearchHitLabel(hit('Episode', seriesName: 'Stale'),
            seriesName: 'Xena: Warrior Princess'),
        'Episode of Xena: Warrior Princess',
      );
      expect(
        siloSearchHitLabel(hit('Episode'), seriesName: 'Foundation'),
        'Episode of Foundation',
      );
      expect(
        siloSearchHitLabel(hit('Episode', seriesName: 'Foundation'),
            seriesName: ''),
        'Episode of Foundation',
      );
    });
  });

  testWidgets('the banner card renders the label above the name',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: JellyfinBannerCard(
              instance: silo,
              item: hit('Episode', seriesName: 'Foundation', name: 'Pilot'),
              imageUrl: null,
              label: siloSearchHitLabel(
                hit('Episode', seriesName: 'Foundation'),
              ),
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Episode of Foundation'), findsOneWidget);
    // The episode's headline is its series, as the card has always done.
    expect(find.text('Foundation'), findsOneWidget);
  });

  group('the library half', () {
    test('names episode series from the details endpoint, failures ride bare',
        () async {
      final _FakeCompat fake = _FakeCompat(
        searchItems: <Object>[
          episode('ep-1', 'Chariots of Fur'),
          episode('ep-2', 'Chariots of War'),
          hit('Movie', name: 'Chariot'),
        ],
        details: <String, Object>{
          'Users/user-1/Items/ep-1': <String, Object>{
            'Id': 'ep-1',
            'Name': 'Chariots of Fur',
            'Type': 'Episode',
            'SeriesName': 'Looney Tunes',
          },
          'Users/user-1/Items/ep-2': 500,
        },
      );

      final (List<JellyfinItem> hits, Map<String, String> series) =
          await siloLibraryHalf(_fakeClient(fake), 'chariots');

      expect(hits.length, 3);
      expect(series['ep-1'], 'Looney Tunes');
      expect(series.containsKey('ep-2'), isFalse);
      expect(
        siloSearchHitLabel(hits[0], seriesName: series[hits[0].id]),
        'Episode of Looney Tunes',
      );
      expect(
        siloSearchHitLabel(hits[1], seriesName: series[hits[1].id]),
        'Episode',
      );
      expect(siloSearchHitLabel(hits[2]), 'Movie');
    });

    test('episodes that arrived with a series name cost no fetch', () async {
      final _FakeCompat fake = _FakeCompat(
        searchItems: <Object>[
          episode('ep-1', 'Chariots of Fur',
              seriesName: 'Xena: Warrior Princess'),
        ],
        details: <String, Object>{},
      );

      final (List<JellyfinItem> hits, Map<String, String> series) =
          await siloLibraryHalf(_fakeClient(fake), 'chariots');

      expect(series, isEmpty);
      expect(fake.paths, isNot(contains('Users/user-1/Items/ep-1')));
      expect(
        siloSearchHitLabel(hits[0], seriesName: series[hits[0].id]),
        'Episode of Xena: Warrior Princess',
      );
    });
  });
}
