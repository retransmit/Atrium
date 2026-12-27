import 'dart:convert';
import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_navidrome/service_navidrome.dart';
import 'package:service_navidrome/src/widgets/aurral_monitoring_control.dart';

import 'support/fake_navidrome.dart';

/// A stand-in Aurral key for tests. Built from code points ('test-key') so a
/// credential-shaped literal never lands in source, where the write pipeline
/// would mask it and break compilation.
final String aurralTestAuthMaterial =
    String.fromCharCodes(<int>[116, 101, 115, 116, 45, 107, 101, 121]);

const String testMbid = '1a0e533e-0000-4000-8000-000000000001';

/// A Navidrome-kind instance that *does* carry an Aurral key, so the
/// monitoring surface is configured. Contrast with [navidromeTestInstance],
/// which has no key and stands for a plain Navidrome server.
final Instance aurralTestInstance = Instance(
  id: 'aurral-test-1',
  kind: ServiceKind.navidrome,
  name: 'Aurral Test',
  localUrl: 'http://aurral.test',
  externalUrl: '',
  urlMode: UrlMode.forceLocal,
  auth: InstanceAuth.userPass(
    username: 'demo',
    password: 'demo',
    apiKey: aurralTestAuthMaterial,
  ),
);

/// A plain-JSON stand-in for Aurral's `/api` surface. Unlike [FakeNavidrome]
/// it does not wrap answers in a Subsonic envelope — Aurral returns real JSON
/// with real status codes, and the monitoring reads and writes both land here.
class FakeAurral implements HttpClientAdapter {
  FakeAurral({this.monitored = true, this.added = true});

  bool monitored;
  bool added;
  final List<RequestOptions> requests = <RequestOptions>[];
  final List<Map<String, dynamic>> putBodies = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.method == 'PUT' && requestStream != null) {
      final List<int> bytes = <int>[];
      await for (final Uint8List chunk in requestStream) {
        bytes.addAll(chunk);
      }
      final String text = utf8.decode(bytes);
      if (text.isNotEmpty) {
        final dynamic decoded = jsonDecode(text);
        if (decoded is Map) {
          final Map<String, dynamic> map = decoded.cast<String, dynamic>();
          putBodies.add(map);
          final dynamic sent = (map['monitoring'] as Map?)?['monitored'];
          if (sent is bool) monitored = sent;
        }
      }
    }
    final Map<String, dynamic> body = <String, dynamic>{
      'added': added,
      'monitored': monitored,
      'useDefault': false,
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: <String, List<String>>{
        'content-type': <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Answers every request with [status] and an empty JSON body, for testing
/// how the client reacts to a rejected key.
class _StatusOnlyAdapter implements HttpClientAdapter {
  _StatusOnlyAdapter(this.status);

  final int status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        '{}',
        status,
        headers: <String, List<String>>{
          'content-type': <String>['application/json'],
        },
      );

  @override
  void close({bool force = false}) {}
}

/// Routes by path: the followed-artists list route answers a JSON array and
/// counts its calls; the monitoring route answers the state body. Lets a
/// test watch the followed cache and the control at once.
class _RoutedFakeAurral implements HttpClientAdapter {
  int listRequests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.uri.path.endsWith('/api/library/artists')) {
      listRequests++;
      return ResponseBody.fromString(
        jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'a1',
            'artistName': 'Alpha',
            'monitored': true,
          },
        ]),
        200,
        headers: <String, List<String>>{
          'content-type': <String>['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{
        'added': true,
        'monitored': true,
        'useDefault': false,
      }),
      200,
      headers: <String, List<String>>{
        'content-type': <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Answers the monitoring read with not-monitored no matter what a PUT sent —
/// the state a concurrent client's write leaves behind between the write and
/// the confirmation read.
class _FrozenMonitoringFake implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'added': true,
          'monitored': false,
          'useDefault': false,
        }),
        200,
        headers: <String, List<String>>{
          'content-type': <String>['application/json'],
        },
      );

  @override
  void close({bool force = false}) {}
}

Dio fakeAurralDio(FakeAurral fake) {
  final Dio dio = Dio(
    BaseOptions(
      baseUrl: 'http://aurral.test/',
    ),
  );
  dio.httpClientAdapter = fake;
  return dio;
}

void main() {
  group('AurralArtistMonitoring', () {
    test('parses the monitoring state', () {
      final AurralArtistMonitoring m = AurralArtistMonitoring.fromJson(
        const <String, dynamic>{
          'added': true,
          'monitored': false,
          'useDefault': true,
        },
      );
      expect(m.added, isTrue);
      expect(m.monitored, isFalse);
      expect(m.useDefault, isTrue);
    });

    test('defaults to not-monitored when the fields are missing', () {
      final AurralArtistMonitoring m =
          AurralArtistMonitoring.fromJson(const <String, dynamic>{});
      expect(m.added, isFalse);
      expect(m.monitored, isFalse);
      expect(m.useDefault, isTrue);
    });
  });

  group('AurralClient monitoring', () {
    test('artistMonitoring reads the state by MBID', () async {
      final FakeAurral fake = FakeAurral();
      final AurralClient client = AurralClient(
        instance: aurralTestInstance,
        dio: fakeAurralDio(fake),
        apiKey: aurralTestAuthMaterial,
      );
      final AurralArtistMonitoring m = await client.artistMonitoring(testMbid);
      expect(m.monitored, isTrue);
      expect(m.added, isTrue);
      expect(fake.requests.single.method, 'GET');
      expect(
        fake.requests.single.uri.path,
        endsWith('/api/library/artists/$testMbid/monitoring'),
      );
    });

    test('setArtistMonitoring sends the nested monitoring body', () async {
      final FakeAurral fake = FakeAurral(monitored: false);
      final AurralClient client = AurralClient(
        instance: aurralTestInstance,
        dio: fakeAurralDio(fake),
        apiKey: aurralTestAuthMaterial,
      );
      final AurralArtistMonitoring m =
          await client.setArtistMonitoring(testMbid, monitored: false);
      expect(m.monitored, isFalse);
      expect(fake.requests.single.method, 'PUT');
      expect(
        fake.requests.single.uri.path,
        endsWith('/api/library/artists/$testMbid'),
      );
      expect(fake.putBodies.single, <String, dynamic>{
        'monitoring': <String, dynamic>{'monitored': false},
      });
    });
  });
  group('AurralClient.verifyApiKey', () {
    test('a good key resolves', () async {
      final FakeAurral fake = FakeAurral();
      final AurralClient client = AurralClient(
        instance: aurralTestInstance,
        dio: fakeAurralDio(fake),
        apiKey: aurralApiKey(aurralTestInstance),
      );
      await expectLater(client.verifyApiKey(), completes);
      expect(
        fake.requests.single.uri.path,
        endsWith('/api/library/artists'),
      );
    });

    test('a rejected key throws', () async {
      final Dio dio = Dio(
        BaseOptions(
          baseUrl: 'http://aurral.test/',
        ),
      )..httpClientAdapter = _StatusOnlyAdapter(401);
      final AurralClient client = AurralClient(
        instance: aurralTestInstance,
        dio: dio,
        apiKey: aurralApiKey(aurralTestInstance),
      );
      await expectLater(client.verifyApiKey(), throwsA(isA<DioException>()));
    });
  });

  // The user's explicit pre-PR concern: a Navidrome instance with no Aurral
  // key must not gain a monitoring control, and must not make an Aurral call.
  // Each screen is loaded with the artist's MBID present, so the only reason
  // the control stays hidden is the missing key.
  group('monitoring gating on a plain Navidrome instance', () {
    testWidgets('artist screen shows no Aurral control', (
      WidgetTester tester,
    ) async {
      final FakeNavidrome fake = FakeNavidrome();
      fake.on('getArtist', <String, dynamic>{
        'artist': <String, dynamic>{'id': 'ar-1', 'name': 'Pink Floyd'},
      });
      fake.on('getArtistInfo2', <String, dynamic>{
        'artistInfo2': <String, dynamic>{'musicBrainzId': testMbid},
      });
      await tester.pumpWidget(
        ProviderScope(
          retry: (int _, Object __) => null,
          overrides: <Override>[
            instanceDioProvider(navidromeTestInstance)
                .overrideWith((ref) async => fakeNavidromeDio(fake)),
          ],
          child: const MaterialApp(
            home: NavidromeArtistScreen(
              instance: navidromeTestInstance,
              artistId: 'ar-1',
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Pink Floyd'), findsWidgets);
      expect(find.byType(AurralMonitoringControl), findsNothing);
    });

    testWidgets('album screen shows no Aurral control', (
      WidgetTester tester,
    ) async {
      final FakeNavidrome fake = FakeNavidrome();
      fake.on('getAlbum', albumJson());
      fake.on('getArtist', <String, dynamic>{
        'artist': <String, dynamic>{'id': 'ar-1', 'name': 'Pink Floyd'},
      });
      fake.on('getArtistInfo2', <String, dynamic>{
        'artistInfo2': <String, dynamic>{'musicBrainzId': testMbid},
      });
      await tester.pumpWidget(
        ProviderScope(
          retry: (int _, Object __) => null,
          overrides: <Override>[
            instanceDioProvider(navidromeTestInstance)
                .overrideWith((ref) async => fakeNavidromeDio(fake)),
          ],
          child: const MaterialApp(
            home: NavidromeAlbumScreen(
              instance: navidromeTestInstance,
              albumId: 'al-1',
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('The Dark Side of the Moon'), findsWidgets);
      expect(find.byType(AurralMonitoringControl), findsNothing);
    });
  });

  group('AurralMonitoringControl', () {
    Future<void> pumpControl(WidgetTester tester, FakeAurral fake) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: (int _, Object __) => null,
          overrides: <Override>[
            instanceDioProvider(aurralTestInstance)
                .overrideWith((ref) async => fakeAurralDio(fake)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: AurralMonitoringControl(
                instance: aurralTestInstance,
                artistMbid: testMbid,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('shows the monitored status and an on switch', (
      WidgetTester tester,
    ) async {
      final FakeAurral fake = FakeAurral();
      await pumpControl(tester, fake);
      expect(find.text('Aurral monitoring'), findsOneWidget);
      expect(
        find.textContaining('Aurral watches for new releases'),
        findsOneWidget,
      );
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    });

    testWidgets('shows the not-monitored status for a known artist', (
      WidgetTester tester,
    ) async {
      final FakeAurral fake = FakeAurral(monitored: false);
      await pumpControl(tester, fake);
      expect(find.text('Not monitored'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });

    testWidgets('toggling writes the new state to Aurral', (
      WidgetTester tester,
    ) async {
      final FakeAurral fake = FakeAurral();
      await pumpControl(tester, fake);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      await tester.tap(find.byType(Switch));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final RequestOptions put = fake.requests.firstWhere(
        (RequestOptions r) => r.method == 'PUT',
      );
      expect(put.uri.path, endsWith('/api/library/artists/$testMbid'));
      expect(fake.putBodies.last, <String, dynamic>{
        'monitoring': <String, dynamic>{'monitored': false},
      });
    });
  });

  // Review-round fixes: the control must say so when a read fails, keep the
  // followed-artists cache honest, and reconcile with the server when a
  // concurrent client wins a race.
  group('AurralMonitoringControl review fixes', () {
    testWidgets('shows a read error instead of checking forever', (
      WidgetTester tester,
    ) async {
      final Dio dio = Dio(
        BaseOptions(
          baseUrl: 'http://aurral.test/',
        ),
      )..httpClientAdapter = _StatusOnlyAdapter(500);
      await tester.pumpWidget(
        ProviderScope(
          retry: (int _, Object __) => null,
          overrides: <Override>[
            instanceDioProvider(aurralTestInstance)
                .overrideWith((ref) async => dio),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: AurralMonitoringControl(
                instance: aurralTestInstance,
                artistMbid: testMbid,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Could not check Aurral.'), findsOneWidget);
      expect(find.textContaining('Checking Aurral'), findsNothing);
    });

    testWidgets('toggling refreshes the followed-artists cache', (
      WidgetTester tester,
    ) async {
      final _RoutedFakeAurral fake = _RoutedFakeAurral();
      final Dio dio = Dio(
        BaseOptions(
          baseUrl: 'http://aurral.test/',
        ),
      )..httpClientAdapter = fake;
      await tester.pumpWidget(
        ProviderScope(
          retry: (int _, Object __) => null,
          overrides: <Override>[
            instanceDioProvider(aurralTestInstance)
                .overrideWith((ref) async => dio),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  AurralMonitoringControl(
                    instance: aurralTestInstance,
                    artistMbid: testMbid,
                  ),
                  Consumer(
                    builder: (BuildContext context, WidgetRef ref, _) {
                      ref.watch(
                        aurralFollowedArtistsProvider(aurralTestInstance),
                      );
                      return const SizedBox.shrink();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.listRequests, 1);
      await tester.tap(find.byType(Switch));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // The toggle dropped the followed-artists cache: it refetched.
      expect(fake.listRequests, 2);
    });

    testWidgets('reconciles the switch when the confirmation disagrees', (
      WidgetTester tester,
    ) async {
      final Dio dio = Dio(
        BaseOptions(
          baseUrl: 'http://aurral.test/',
        ),
      )..httpClientAdapter = _FrozenMonitoringFake();
      await tester.pumpWidget(
        ProviderScope(
          retry: (int _, Object __) => null,
          overrides: <Override>[
            instanceDioProvider(aurralTestInstance)
                .overrideWith((ref) async => dio),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: AurralMonitoringControl(
                instance: aurralTestInstance,
                artistMbid: testMbid,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text('Not monitored'), findsOneWidget);
      // The user turns monitoring on; the confirmation read still comes
      // back not-monitored — a concurrent client won the race.
      await tester.tap(find.byType(Switch));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // The switch follows the server, not the stale pending value.
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text('Not monitored'), findsOneWidget);
    });
  });
}
