import 'dart:async';

import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_seerr/service_seerr.dart';

/// A Seerr whose details for every title are [details] and whose
/// signed-in user is [user]. Watchlist calls are counted and answer with
/// [addResult] / [removeResult] (null: succeed at once).
class _FakeApi extends SeerrApi {
  _FakeApi({
    required this.details,
    this.user = const SeerrUser(id: 7, permissions: 2),
  }) : super(Dio(BaseOptions(baseUrl: 'http://seerr.test/')));

  SeerrDiscoverResult details;
  final SeerrUser user;
  Future<void> Function()? addResult;
  Future<void> Function()? removeResult;
  int adds = 0;
  int removes = 0;
  int detailReads = 0;

  /// Whether a successful add or remove shows up in the next details
  /// read, as on a real Seerr. False plays another client undoing it.
  bool persist = true;

  Future<SeerrUser>? meFuture;

  @override
  Future<SeerrUser> me() => meFuture ?? Future<SeerrUser>.value(user);

  @override
  Future<SeerrDiscoverResult> getMediaDetails(
    String mediaType,
    int tmdbId,
  ) async {
    detailReads++;
    // A fresh object each read, like a real network response.
    return details.copyWith();
  }

  @override
  Future<void> addToWatchlist({
    required int tmdbId,
    required String mediaType,
    String? title,
  }) {
    adds++;
    final Future<void> r = addResult?.call() ?? Future<void>.value();
    return r.then((_) {
      if (persist) details = details.copyWith(onUserWatchlist: true);
    });
  }

  @override
  Future<void> removeFromWatchlist({
    required int tmdbId,
    required String mediaType,
  }) {
    removes++;
    final Future<void> r = removeResult?.call() ?? Future<void>.value();
    return r.then((_) {
      if (persist) details = details.copyWith(onUserWatchlist: false);
    });
  }

  @override
  Future<List<SeerrServer>> getServers(String mediaType) async =>
      <SeerrServer>[];

  @override
  Future<List<SeerrDiscoverResult>> getRecommendations(
    String mediaType,
    int tmdbId,
  ) async =>
      <SeerrDiscoverResult>[];

  @override
  Future<List<SeerrDiscoverResult>> getSimilar(
    String mediaType,
    int tmdbId,
  ) async =>
      <SeerrDiscoverResult>[];
}

const Instance _instance = Instance(
  id: 'test-seerr',
  name: 'Test Seerr',
  kind: ServiceKind.seerr,
  localUrl: 'http://seerr.test',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.cookieLogin(username: 'kid@example.com', password: 'p'),
);

Future<void> _pump(WidgetTester tester, _FakeApi api) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        seerrApiProvider.overrideWith((Ref ref, Instance i) async => api),
      ],
      child: const MaterialApp(
        home: SeerrItemDetailScreen(
          instance: _instance,
          item: SeerrDiscoverResult(id: 550, title: 'Fight Club'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final Finder _off = find.byIcon(Icons.bookmark_add_outlined);
final Finder _on = find.byIcon(Icons.bookmark_added);

void main() {
  testWidgets('shows an outlined bookmark and adds on tap',
      (WidgetTester tester) async {
    final _FakeApi api = _FakeApi(
      details: const SeerrDiscoverResult(id: 550, title: 'Fight Club'),
    );
    await _pump(tester, api);

    await tester.tap(_off);
    await tester.pumpAndSettle();

    expect(api.adds, 1);
    expect(_on, findsOneWidget);
    expect(find.text('Added to watchlist'), findsOneWidget);
  });

  testWidgets('removes when already on the watchlist',
      (WidgetTester tester) async {
    final _FakeApi api = _FakeApi(
      details: const SeerrDiscoverResult(
        id: 550,
        title: 'Fight Club',
        onUserWatchlist: true,
      ),
    );
    await _pump(tester, api);

    await tester.tap(_on);
    await tester.pumpAndSettle();

    expect(api.removes, 1);
    expect(_off, findsOneWidget);
    expect(find.text('Removed from watchlist'), findsOneWidget);
  });

  testWidgets('a Plex account gets no toggle', (WidgetTester tester) async {
    final _FakeApi api = _FakeApi(
      details: const SeerrDiscoverResult(id: 550, title: 'Fight Club'),
      user: const SeerrUser(id: 7, permissions: 2, userType: 1),
    );
    await _pump(tester, api);

    expect(_off, findsNothing);
    expect(_on, findsNothing);
  });

  testWidgets('a blocklisted title gets no toggle',
      (WidgetTester tester) async {
    final _FakeApi api = _FakeApi(
      details: const SeerrDiscoverResult(
        id: 550,
        title: 'Fight Club',
        mediaInfo: SeerrMedia(id: 3, status: 6),
      ),
    );
    await _pump(tester, api);

    expect(_off, findsNothing);
    expect(_on, findsNothing);
  });

  testWidgets('a failed add keeps the icon and shows the error',
      (WidgetTester tester) async {
    final _FakeApi api = _FakeApi(
      details: const SeerrDiscoverResult(id: 550, title: 'Fight Club'),
    )..addResult = () => Future<void>.error(Exception('boom'));
    await _pump(tester, api);

    await tester.tap(_off);
    await tester.pumpAndSettle();

    expect(_off, findsOneWidget);
    expect(_on, findsNothing);
    expect(find.textContaining('Watchlist update failed'), findsOneWidget);
  });

  testWidgets('a second tap while busy sends nothing',
      (WidgetTester tester) async {
    final Completer<void> held = Completer<void>();
    final _FakeApi api = _FakeApi(
      details: const SeerrDiscoverResult(id: 550, title: 'Fight Club'),
    )..addResult = () => held.future;
    await _pump(tester, api);

    await tester.tap(_off);
    await tester.pump();
    final Finder busyButton = find.byTooltip('Add to watchlist');
    await tester.tap(busyButton, warnIfMissed: false);
    await tester.pump();
    expect(api.adds, 1);

    held.complete();
    await tester.pumpAndSettle();
    expect(api.adds, 1);
    expect(_on, findsOneWidget);
  });

  testWidgets('toggling refreshes the cached details',
      (WidgetTester tester) async {
    final _FakeApi api = _FakeApi(
      details: const SeerrDiscoverResult(id: 550, title: 'Fight Club'),
    );
    await _pump(tester, api);
    final int before = api.detailReads;

    api.details = const SeerrDiscoverResult(
      id: 550,
      title: 'Fight Club',
      onUserWatchlist: true,
    );
    await tester.tap(_off);
    await tester.pumpAndSettle();

    expect(api.detailReads, greaterThan(before));
    expect(_on, findsOneWidget);
  });

  testWidgets('no toggle until the account is known',
      (WidgetTester tester) async {
    final Completer<SeerrUser> me = Completer<SeerrUser>();
    final _FakeApi api = _FakeApi(
      details: const SeerrDiscoverResult(id: 550, title: 'Fight Club'),
    )..meFuture = me.future;
    await _pump(tester, api);

    expect(_off, findsNothing);

    me.complete(const SeerrUser(id: 7, permissions: 2, userType: 3));
    await tester.pumpAndSettle();
    expect(_off, findsOneWidget);
  });

  testWidgets('leaving before Seerr answers still refreshes the title',
      (WidgetTester tester) async {
    final Completer<void> held = Completer<void>();
    final _FakeApi api = _FakeApi(
      details: const SeerrDiscoverResult(id: 550, title: 'Fight Club'),
    )..addResult = () => held.future;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          seerrApiProvider.overrideWith((Ref ref, Instance i) async => api),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SeerrItemDetailScreen(
                    instance: _instance,
                    item: SeerrDiscoverResult(id: 550, title: 'Fight Club'),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(_off);
    await tester.pump();
    Navigator.of(tester.element(find.byTooltip('Add to watchlist'))).pop();
    await tester.pumpAndSettle();

    api.details = const SeerrDiscoverResult(
      id: 550,
      title: 'Fight Club',
      onUserWatchlist: true,
    );
    held.complete();
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(_on, findsOneWidget);
  });

  testWidgets('refreshed details win over the last tap',
      (WidgetTester tester) async {
    final _FakeApi api = _FakeApi(
      details: const SeerrDiscoverResult(id: 550, title: 'Fight Club'),
    )..persist = false;
    await _pump(tester, api);

    await tester.tap(_off);
    await tester.pumpAndSettle();

    expect(api.adds, 1);
    expect(api.detailReads, greaterThan(1));
    expect(_off, findsOneWidget);
  });
}
