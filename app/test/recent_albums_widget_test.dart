import 'dart:async';

import 'package:atrium/src/dashboard/widgets/recent_albums_widget.dart';
import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_navidrome/service_navidrome.dart';

const Instance _instance = Instance(
  id: 'navidrome-1',
  name: 'Home Music',
  kind: ServiceKind.navidrome,
  localUrl: 'http://music.local',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.userPass(username: 'u', password: 'p'),
);

NavidromeAlbum _album({
  required String id,
  required String name,
  String artist = 'Unknown Artist',
  String? coverArt,
  int? year,
}) =>
    NavidromeAlbum(
      id: id,
      name: name,
      artist: artist,
      coverArt: coverArt,
      year: year,
    );

final List<NavidromeAlbum> _albums = <NavidromeAlbum>[
  _album(
    id: 'al-1',
    name: 'Stranger to Stranger',
    artist: 'Paul Simon',
    coverArt: 'al-1_0',
    year: 2016,
  ),
  _album(
    id: 'al-2',
    name: 'Graceland',
    artist: 'Paul Simon',
    coverArt: 'al-2_0',
    year: 1986,
  ),
  _album(id: 'al-3', name: 'Broken Record'),
];

/// Serves the newest-album page and a client that builds cover URLs offline.
List<Override> _overrides(List<NavidromeAlbum> albums) => <Override>[
      navidromeAlbumsProvider((_instance, 'newest'))
          .overrideWith((_) async => albums),
      navidromeClientProvider(_instance).overrideWith(
        (_) async => NavidromeClient(
          instance: _instance,
          dio: Dio(BaseOptions(baseUrl: 'http://music.local')),
        ),
      ),
    ];

Future<void> _pump(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AtriumTheme.light(null),
        home: const Scaffold(
          body: DashboardRecentAlbumsWidget(instances: <Instance>[_instance]),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('shows the newest albums with artist and year', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      overrides: _overrides(_albums),
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    expect(find.text('Recent albums'), findsOneWidget);
    expect(find.text('Stranger to Stranger'), findsOneWidget);
    expect(find.text('Paul Simon · 2016'), findsOneWidget);
    expect(find.text('Broken Record'), findsOneWidget);
    // Covers with an identity render artwork; the rest fall back to the
    // album icon.
    expect(find.byType(AtriumNetworkImage), findsNWidgets(2));
  });

  testWidgets('keeps the server order instead of re-sorting', (
    WidgetTester tester,
  ) async {
    // The Subsonic album summary carries no added-at timestamp, so the
    // widget displays the server's newest-first order exactly as given.
    final ProviderContainer container = ProviderContainer(
      overrides: _overrides(<NavidromeAlbum>[
        _album(id: 'al-c', name: 'Third Added'),
        _album(id: 'al-b', name: 'Second Added'),
        _album(id: 'al-a', name: 'Newest Added'),
      ]),
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    final double xFirst = tester.getTopLeft(find.text('Third Added')).dx;
    final double xLast = tester.getTopLeft(find.text('Newest Added')).dx;
    expect(xFirst, lessThan(xLast));
  });

  testWidgets('spins while the newest page is in flight', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        navidromeAlbumsProvider((_instance, 'newest')).overrideWith(
          (_) => Completer<List<NavidromeAlbum>>().future,
        ),
        navidromeClientProvider(_instance).overrideWith(
          (_) async => NavidromeClient(
            instance: _instance,
            dio: Dio(BaseOptions(baseUrl: 'http://music.local')),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('shows an error row whose retry reloads the page', (
    WidgetTester tester,
  ) async {
    bool firstAttempt = true;
    final ProviderContainer container = ProviderContainer(
      // No retry: the error is the state under test, and riverpod's default
      // retry timer would outlive the test.
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        navidromeAlbumsProvider((_instance, 'newest')).overrideWith((_) async {
          if (firstAttempt) {
            firstAttempt = false;
            throw Exception('boom');
          }
          return _albums;
        }),
        navidromeClientProvider(_instance).overrideWith(
          (_) async => NavidromeClient(
            instance: _instance,
            dio: Dio(BaseOptions(baseUrl: 'http://music.local')),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    expect(find.text('Could not load'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Stranger to Stranger'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('says so when the library has no albums', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      overrides: _overrides(const <NavidromeAlbum>[]),
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    expect(find.text('No recent albums found'), findsOneWidget);
  });
}
