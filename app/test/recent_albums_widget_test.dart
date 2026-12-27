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

const Instance _instance2 = Instance(
  id: 'navidrome-2',
  name: 'Office Music',
  kind: ServiceKind.navidrome,
  localUrl: 'http://music2.local',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.userPass(username: 'u2', password: 'p2'),
);

const Instance _instance3 = Instance(
  id: 'navidrome-3',
  name: 'Cabin Music',
  kind: ServiceKind.navidrome,
  localUrl: 'http://music3.local',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.userPass(username: 'u3', password: 'p3'),
);

/// An offline client per instance: cover URLs build without a network.
Override _clientOverride(Instance i) => navidromeClientProvider(i).overrideWith(
      (_) async => NavidromeClient(
        instance: i,
        dio: Dio(BaseOptions(baseUrl: i.localUrl)),
      ),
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

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer container, {
  List<Instance>? instances,
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AtriumTheme.light(null),
        home: Scaffold(
          body: DashboardRecentAlbumsWidget(
            instances: instances ?? <Instance>[_instance],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('shows the newest albums labeled Album with artist and year', (
    WidgetTester tester,
  ) async {
    final ProviderContainer container = ProviderContainer(
      overrides: _overrides(_albums),
    );
    addTearDown(container.dispose);
    await _pump(tester, container);

    expect(find.text('Recent albums'), findsOneWidget);
    expect(find.text('Stranger to Stranger'), findsOneWidget);
    expect(find.text('Album · Paul Simon · 2016'), findsOneWidget);
    expect(find.text('Album · Unknown Artist'), findsOneWidget);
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

  testWidgets(
      'shares the row across instances instead of letting the first fill it',
      (WidgetTester tester) async {
    // Sixteen albums on the first instance would take every visible slot
    // under a plain concatenation; the row must still carry the second
    // instance's albums, each server keeping its own newest-first order.
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        navidromeAlbumsProvider((_instance, 'newest')).overrideWith(
          (_) async => <NavidromeAlbum>[
            for (int n = 1; n <= 16; n++)
              _album(id: 'a-$n', name: 'A$n', coverArt: 'a-${n}_0'),
          ],
        ),
        navidromeAlbumsProvider((_instance2, 'newest')).overrideWith(
          (_) async => <NavidromeAlbum>[
            _album(id: 'b-1', name: 'B1', coverArt: 'b-1_0'),
            _album(id: 'b-2', name: 'B2', coverArt: 'b-2_0'),
          ],
        ),
        _clientOverride(_instance),
        _clientOverride(_instance2),
      ],
    );
    addTearDown(container.dispose);
    await _pump(
      tester,
      container,
      instances: <Instance>[_instance, _instance2],
    );

    expect(find.text('B1'), findsOneWidget);
    expect(find.text('B2'), findsOneWidget);
    // Interleaved round-robin: A1, B1, A2, B2, ...
    final double a1 = tester.getTopLeft(find.text('A1')).dx;
    final double b1 = tester.getTopLeft(find.text('B1')).dx;
    final double a2 = tester.getTopLeft(find.text('A2')).dx;
    expect(a1, lessThan(b1));
    expect(b1, lessThan(a2));
  });

  testWidgets('a late instance finishing does not reset a scrolled row', (
    WidgetTester tester,
  ) async {
    // The first instance populates the row and the user scrolls it; a
    // second instance finishing while a third still loads must not yank
    // the populated row back to the start.
    final Completer<List<NavidromeAlbum>> second =
        Completer<List<NavidromeAlbum>>();
    final Completer<List<NavidromeAlbum>> third =
        Completer<List<NavidromeAlbum>>();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        navidromeAlbumsProvider((_instance, 'newest')).overrideWith(
          (_) async => <NavidromeAlbum>[
            for (int n = 1; n <= 8; n++)
              _album(id: 'a-$n', name: 'A$n', coverArt: 'a-${n}_0'),
          ],
        ),
        navidromeAlbumsProvider((_instance2, 'newest'))
            .overrideWith((_) => second.future),
        navidromeAlbumsProvider((_instance3, 'newest'))
            .overrideWith((_) => third.future),
        _clientOverride(_instance),
        _clientOverride(_instance2),
        _clientOverride(_instance3),
      ],
    );
    addTearDown(container.dispose);
    await _pump(
      tester,
      container,
      instances: <Instance>[_instance, _instance2, _instance3],
    );

    // Eight covers overflow the row; scroll it away from the start.
    await tester.drag(find.byType(ListView), const Offset(-300, 0));
    await tester.pump();
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      greaterThan(0),
    );

    // The second instance lands while the third still loads.
    second.complete(<NavidromeAlbum>[
      _album(id: 'b-1', name: 'B1', coverArt: 'b-1_0'),
      _album(id: 'b-2', name: 'B2', coverArt: 'b-2_0'),
    ]);
    await tester.pump();
    await tester.pump();

    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      greaterThan(0),
    );
  });

  testWidgets("states a failed instance beside a healthy one's albums", (
    WidgetTester tester,
  ) async {
    // One instance erroring beside a healthy one must not pass as silence:
    // the list stays visible, the failure is stated, and Retry reloads.
    bool secondAttempt = false;
    final ProviderContainer container = ProviderContainer(
      retry: (int retryCount, Object error) => null,
      overrides: <Override>[
        navidromeAlbumsProvider((_instance, 'newest'))
            .overrideWith((_) async => _albums),
        navidromeAlbumsProvider((_instance2, 'newest')).overrideWith((_) async {
          if (!secondAttempt) {
            secondAttempt = true;
            throw Exception('boom');
          }
          return <NavidromeAlbum>[_album(id: 'b-1', name: 'B1')];
        }),
        _clientOverride(_instance),
        _clientOverride(_instance2),
      ],
    );
    addTearDown(container.dispose);
    await _pump(
      tester,
      container,
      instances: <Instance>[_instance, _instance2],
    );

    expect(find.text('Stranger to Stranger'), findsOneWidget);
    expect(find.text('Some albums could not load'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();

    expect(find.text('B1'), findsOneWidget);
    expect(find.text('Some albums could not load'), findsNothing);
    expect(find.text('Retry'), findsNothing);
  });
}
