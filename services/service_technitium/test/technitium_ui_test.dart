import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_technitium/service_technitium.dart';

import 'support/technitium_test_instance.dart';

/// Stands in for the server's zone list, handing out [zoneNames] a page at a
/// time so paging behaviour can be observed.
class _ZonePager {
  _ZonePager(this.zoneNames, {this.failFromPage});

  final List<String> zoneNames;

  /// The page from which reads throw, when set.
  final int? failFromPage;

  /// Enough zones per page to overflow the viewport, so the footer starts
  /// below the fold and paging is driven by scrolling rather than by the
  /// footer simply being built.
  static const int perPage = 30;

  /// Every page asked for, in order.
  final List<int> pages = <int>[];

  Future<TechnitiumZonePage> load({required int page}) async {
    pages.add(page);
    if (failFromPage != null && page >= failFromPage!) {
      throw StateError('zones page $page failed');
    }
    final int start = ((page - 1) * perPage).clamp(0, zoneNames.length);
    final int end = (start + perPage).clamp(0, zoneNames.length);
    final int totalPages =
        zoneNames.isEmpty ? 0 : (zoneNames.length / perPage).ceil();
    return TechnitiumZonePage(
      pageNumber: page,
      totalPages: totalPages,
      totalZones: zoneNames.length,
      zones: <TechnitiumZone>[
        for (final String name in zoneNames.sublist(start, end))
          TechnitiumZone(name: name, type: 'Primary', dnssecStatus: 'Signed'),
      ],
    );
  }
}

/// The list's own scrollable. The tab also has a search box, which is one too.
Finder _listScrollable() => find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );

Future<void> _pumpZones(WidgetTester tester, _ZonePager pager) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        technitiumZonesLoaderProvider(technitiumTestInstance)
            .overrideWithValue(pager.load),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: TechnitiumZonesTab(instance: technitiumTestInstance),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _RecordingActions extends TechnitiumActions {
  _RecordingActions(super.ref, super.instance);

  final List<String> calls = <String>[];

  @override
  Future<void> setProtection({required bool enabled, Duration? pause}) async {
    calls.add('setProtection($enabled,${pause?.inSeconds})');
  }

  @override
  Future<void> flushDnsCache() async {
    calls.add('flushDnsCache');
  }

  @override
  Future<void> forceUpdateBlockLists() async {
    calls.add('forceUpdateBlockLists');
  }

  @override
  Future<void> addBlockedZone(String domain) async {
    calls.add('addBlockedZone($domain)');
  }

  @override
  Future<void> deleteBlockedZone(String domain) async {
    calls.add('deleteBlockedZone($domain)');
  }
}

/// Captures the parameters the DNS settings screen submits.
class _RecordingSettingsActions extends TechnitiumActions {
  _RecordingSettingsActions()
      : super(_sharedContainer.read(_refProvider), technitiumTestInstance);

  Map<String, dynamic>? lastParams;

  /// Number of times the screen asked for a refresh.
  int refreshCount = 0;

  /// Optional gate so a test can hold the refresh open.
  Future<void> Function()? onRefresh;

  /// The widget scope's [Ref], so `refreshSettings` can invalidate the
  /// settings provider the way the real implementation does.
  Ref? widgetRef;

  @override
  Future<void> updateSettings(Map<String, dynamic> params) async {
    lastParams = params;
  }

  @override
  Future<void> refreshSettings() async {
    refreshCount++;
    if (onRefresh != null) await onRefresh!();
    final Ref? ref = widgetRef;
    if (ref == null) return;
    // The real implementation awaits the reload; invalidating alone would let
    // the caller read the retained pre-refresh value.
    ref.invalidate(technitiumSettingsProvider(technitiumTestInstance));
    await ref.read(technitiumSettingsProvider(technitiumTestInstance).future);
  }
}

/// Hands out a real [Ref] for tests that need a `TechnitiumActions` whose
/// methods are all overridden.
final ProviderContainer _sharedContainer = ProviderContainer();

final Provider<Ref> _refProvider = Provider<Ref>((Ref ref) => ref);

Future<void> _loadRealFontsIfCapturing() async {
  if (!Platform.environment.containsKey('TECHNITIUM_SCREENSHOTS_DIR')) return;
  final String? flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot == null || flutterRoot.isEmpty) return;
  final String fontsDir =
      '$flutterRoot${Platform.pathSeparator}bin${Platform.pathSeparator}cache${Platform.pathSeparator}artifacts${Platform.pathSeparator}material_fonts';

  Future<void> loadFont(String family, List<String> files) async {
    final FontLoader loader = FontLoader(family);
    for (final String name in files) {
      final File file = File('$fontsDir${Platform.pathSeparator}$name');
      if (file.existsSync()) {
        final Uint8List bytes = file.readAsBytesSync();
        loader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
      }
    }
    await loader.load();
  }

  await loadFont('Roboto', <String>[
    'roboto-regular.ttf',
    'roboto-medium.ttf',
    'roboto-bold.ttf',
  ]);
  await loadFont('MaterialIcons', <String>['materialicons-regular.otf']);
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey key,
  String filename,
) async {
  final String? dir = Platform.environment['TECHNITIUM_SCREENSHOTS_DIR'];
  if (dir == null || dir.isEmpty) return;
  await tester.runAsync(() async {
    final RenderRepaintBoundary? boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return;
    final File file = File('$dir${Platform.pathSeparator}$filename');
    await file.writeAsBytes(bytes.buffer.asUint8List());
  });
}

void main() {
  final DateTime fixedNow = DateTime(2026, 12, 3, 12);

  final TechnitiumStatus activeStatus = TechnitiumStatus(
    version: '13.4.0',
    dnsServerDomain: 'dns-server.production.network.example.internal',
    serverIp: '192.168.1.2',
    uptimeSeconds: 90000,
    isBlockingEnabled: true,
    readAt: fixedNow,
  );

  const TechnitiumStats sampleStats = TechnitiumStats(
    totalQueries: 12450,
    blockedQueries: 2490,
    cachedQueries: 4100,
    clientsCount: 18,
    queriesSeries: <int>[100, 180, 240, 190, 310, 280, 350],
    blockedSeries: <int>[20, 35, 48, 30, 62, 55, 70],
    cachedSeries: <int>[40, 60, 80, 70, 110, 95, 120],
    topClients: <TechnitiumTopItem>[
      TechnitiumTopItem(
        name: '192.168.1.50',
        domain: 'macbook.lan',
        hits: 4200,
      ),
      TechnitiumTopItem(name: '192.168.1.80', hits: 1900),
    ],
    topDomains: <TechnitiumTopItem>[
      TechnitiumTopItem(name: 'github.com', hits: 1100),
    ],
    topBlockedDomains: <TechnitiumTopItem>[
      TechnitiumTopItem(name: 'telemetry.example.com', hits: 950),
    ],
  );

  const TechnitiumSettings sampleSettings = TechnitiumSettings(
    dnsServerDomain: 'dns-server.production.network.example.internal',
    blockLists: <String>[
      'https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts',
    ],
  );

  testWidgets(
      'Technitium tabs render cleanly, handle interactions, and capture UI',
      (WidgetTester tester) async {
    await tester.runAsync(_loadRealFontsIfCapturing);
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late _RecordingActions actions;
    final GlobalKey boundaryKey = GlobalKey();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          technitiumStatusProvider(technitiumTestInstance)
              .overrideWith((_) async => activeStatus),
          technitiumStatsProvider(technitiumTestInstance)
              .overrideWith((_) async => sampleStats),
          technitiumSettingsProvider(technitiumTestInstance)
              .overrideWith((_) async => sampleSettings),
          technitiumBlockedZonesProvider(technitiumTestInstance).overrideWith(
            (_) async => const <TechnitiumBlockedZone>[
              TechnitiumBlockedZone(domain: 'ads.example.com'),
              TechnitiumBlockedZone(domain: 'tracker.example.net'),
            ],
          ),
          technitiumAllowedZonesProvider(technitiumTestInstance).overrideWith(
            (_) async => const <TechnitiumBlockedZone>[
              TechnitiumBlockedZone(domain: 'analytics.example.com'),
            ],
          ),
          technitiumZonesLoaderProvider(technitiumTestInstance)
              .overrideWithValue(
            ({required int page}) async => const TechnitiumZonePage(
              zones: <TechnitiumZone>[
                TechnitiumZone(
                  name: 'home.arpa',
                  type: 'Primary',
                  dnssecStatus: 'Signed',
                ),
                TechnitiumZone(
                  name: 'corp.internal',
                  type: 'Forwarder',
                ),
              ],
            ),
          ),
          technitiumQueryLogLoaderProvider(technitiumTestInstance).overrideWithValue(
            ({required int page, required String filter, required String search}) async {
              if (search == 'empty') {
                return const TechnitiumQueryLogPage(
                  entries: <TechnitiumQueryEntry>[],
                );
              }
              return const TechnitiumQueryLogPage(
                entries: <TechnitiumQueryEntry>[
                  TechnitiumQueryEntry(
                    qname: 'api.github.com',
                    qtype: 'A',
                    clientIp: '192.168.1.50',
                    responseType: 'Cached',
                    rcode: 'NoError',
                    protocol: 'UDP',
                    roundTripTimeMs: 1.2,
                    answer: '140.82.114.6',
                  ),
                  TechnitiumQueryEntry(
                    qname: 'telemetry.example.com',
                    qtype: 'AAAA',
                    clientIp: '192.168.1.80',
                    responseType: 'Blocked',
                    rcode: 'NxDomain',
                    protocol: 'HTTPS',
                    roundTripTimeMs: 0.4,
                    answer: '0.0.0.0',
                  ),
                ],
                totalEntries: 2,
              );
            },
          ),
          technitiumActionsProvider(technitiumTestInstance).overrideWith(
            (Ref ref) =>
                actions = _RecordingActions(ref, technitiumTestInstance),
          ),
        ],
        child: RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            theme: ThemeData.light(useMaterial3: true),
            home: const TechnitiumShell(instance: technitiumTestInstance),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // 1. Overview Tab
    expect(find.byType(EasyRefresh), findsOneWidget);
    expect(find.text('Protection is on'), findsOneWidget);
    expect(find.text(formatTechnitiumCompact(12450)), findsOneWidget);
    // Tiles side by side line up: same top and same height, whether or not
    // one of them has a percentage line under its number.
    Rect tile(String label) =>
        tester.getRect(find.widgetWithText(TechnitiumStatTile, label));
    for (final (String a, String b) in <(String, String)>[
      ('Total Queries', 'Blocked'),
      ('Cached', 'Clients'),
    ]) {
      expect(tile(a).top, tile(b).top, reason: '$a / $b top');
      expect(tile(a).height, tile(b).height, reason: '$a / $b height');
    }
    await _capture(tester, boundaryKey, 'technitium_overview.png');

    // Open pause menu & trigger 5 minutes pause
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(find.text('5 minutes'), findsOneWidget);
    await tester.tap(find.text('5 minutes'));
    await tester.pumpAndSettle();
    expect(actions.calls, contains('setProtection(false,300)'));

    // 2. Query Log Tab
    await tester.tap(find.text('Query log'));
    await tester.pumpAndSettle();
    expect(find.text('api.github.com'), findsOneWidget);
    // The server matches whole names only, so the hint must not suggest a
    // partial search.
    expect(find.text('Exact domain, *.domain or client IP'), findsOneWidget);
    await _capture(tester, boundaryKey, 'technitium_query_log.png');

    // Open Query Detail Modal and block domain
    await tester.tap(find.text('api.github.com'));
    await tester.pumpAndSettle();
    expect(find.text('Block domain'), findsOneWidget);
    await tester.tap(find.text('Block domain'));
    await tester.pumpAndSettle();
    expect(actions.calls, contains('addBlockedZone(api.github.com)'));

    // Test search -> empty scrollable state -> clear button resets page to 1
    final Finder searchField = find.byType(TextField);
    await tester.enterText(searchField, 'empty');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('No queries found'), findsOneWidget);
    expect(find.byIcon(Icons.clear), findsOneWidget);
    await tester.tap(find.byIcon(Icons.clear));
    await tester.pumpAndSettle();
    expect(find.text('api.github.com'), findsOneWidget);

    // 3. Filtering Tab & Blocked Zones Sub-screen
    await tester.tap(find.text('Filtering'));
    await tester.pumpAndSettle();
    expect(find.text('Blocked zones'), findsOneWidget);
    expect(find.text('Allowed zones'), findsOneWidget);
    await _capture(tester, boundaryKey, 'technitium_filtering.png');

    await tester.tap(find.text('Blocked zones'));
    await tester.pumpAndSettle();
    expect(find.text('ads.example.com'), findsOneWidget);
    await _capture(tester, boundaryKey, 'technitium_blocked_zones.png');

    // Add zone dialog
    await tester.tap(find.text('Add zone'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'bad.ads.com',
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(actions.calls, contains('addBlockedZone(bad.ads.com)'));

    // Delete zone dialog
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(actions.calls, contains('deleteBlockedZone(ads.example.com)'));

    // Pop back to Filtering tab
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 4. Zones Tab
    await tester.tap(find.byIcon(Icons.dns_outlined));
    await tester.pumpAndSettle();
    expect(find.text('home.arpa'), findsOneWidget);
    await _capture(tester, boundaryKey, 'technitium_zones.png');

    // 5. Settings Tab
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('DNS & Forwarders'), findsOneWidget);
    expect(find.text('DNS Cache'), findsOneWidget);
    await _capture(tester, boundaryKey, 'technitium_settings.png');

    // Flush DNS cache confirmation dialog (cancel then confirm)
    await tester.tap(find.byTooltip('Flush cache'));
    await tester.pumpAndSettle();
    expect(find.text('Flush DNS Cache?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(actions.calls, isNot(contains('flushDnsCache')));

    await tester.tap(find.byTooltip('Flush cache'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flush'));
    await tester.pumpAndSettle();
    expect(actions.calls, contains('flushDnsCache'));
  });

  testWidgets('Blocked zones error state offers Retry button',
      (WidgetTester tester) async {
    bool shouldFail = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          technitiumBlockedZonesProvider(technitiumTestInstance).overrideWith(
            (_) async {
              if (shouldFail) {
                throw Exception('boom');
              }
              return const <TechnitiumBlockedZone>[
                TechnitiumBlockedZone(domain: 'recovered.example.com'),
              ];
            },
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: TechnitiumBlockedZonesTab(instance: technitiumTestInstance),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);

    shouldFail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('recovered.example.com'), findsOneWidget);
  });

  testWidgets('DNS settings keeps host (ip) forwarders intact on save', (
    WidgetTester tester,
  ) async {
    final _RecordingSettingsActions actions = _RecordingSettingsActions();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          technitiumSettingsProvider(technitiumTestInstance).overrideWith(
            (_) async => const TechnitiumSettings(
              dnsServerDomain: 'dns.example.com',
              forwarders: <String>['cloudflare-dns.com (1.1.1.1)'],
            ),
          ),
          technitiumActionsProvider(
            technitiumTestInstance,
          ).overrideWith((Ref ref) => actions),
        ],
        child: const MaterialApp(
          home: TechnitiumDnsSettingsScreen(instance: technitiumTestInstance),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    // Splitting on whitespace turned this into `cloudflare-dns.com,(1.1.1.1)`,
    // which the server reads as two forwarders and drops the bootstrap IP.
    expect(actions.lastParams?['forwarders'], 'cloudflare-dns.com (1.1.1.1)');
    expect(actions.lastParams?['dnsServerDomain'], 'dns.example.com');
  });

  testWidgets('DNS settings adopts server changes after a successful save', (
    WidgetTester tester,
  ) async {
    final _RecordingSettingsActions actions = _RecordingSettingsActions();
    final List<String> domain = <String>['old.example.com'];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          technitiumSettingsProvider(technitiumTestInstance).overrideWith((
            Ref ref,
          ) async {
            // Read the live value, not a snapshot taken when the override was
            // installed: the test mutates it to simulate another client.
            return TechnitiumSettings(dnsServerDomain: domain.single);
          }),
          technitiumActionsProvider(
            technitiumTestInstance,
          ).overrideWith((Ref ref) {
            actions.widgetRef = ref;
            return actions;
          }),
        ],
        child: const MaterialApp(
          home: TechnitiumDnsSettingsScreen(instance: technitiumTestInstance),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Edit and save.
    await tester.enterText(
      find.widgetWithText(TextField, 'DNS Server Domain'),
      'mine.example.com',
    );
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(actions.lastParams?['dnsServerDomain'], 'mine.example.com');

    // Another client changes it, then the user pulls to refresh.
    domain[0] = 'theirs.example.com';
    final EasyRefresh refreshable = tester.widget<EasyRefresh>(
      find.byType(EasyRefresh),
    );
    unawaited(Future<void>.sync(() => refreshable.onRefresh!()));
    await tester.pumpAndSettle();

    // A stale "has ever been edited" flag would keep the old value here,
    // forcing a screen reopen to see the server's current state.
    final TextField field = tester.widget<TextField>(
      find.widgetWithText(TextField, 'DNS Server Domain'),
    );
    expect(field.controller?.text, 'theirs.example.com');
  });

  testWidgets('DNS settings locks the form while a refresh is in flight', (
    WidgetTester tester,
  ) async {
    final _RecordingSettingsActions actions = _RecordingSettingsActions();
    final Completer<void> reload = Completer<void>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          technitiumSettingsProvider(technitiumTestInstance).overrideWith(
            (_) async => const TechnitiumSettings(
              dnsServerDomain: 'old.example.com',
            ),
          ),
          technitiumActionsProvider(
            technitiumTestInstance,
          ).overrideWith((Ref ref) => actions),
        ],
        child: const MaterialApp(
          home: TechnitiumDnsSettingsScreen(instance: technitiumTestInstance),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // A refresh reloads settings *and* status; settings can land first.
    actions.onRefresh = () => reload.future;
    final EasyRefresh refreshable = tester.widget<EasyRefresh>(
      find.byType(EasyRefresh),
    );
    unawaited(Future<void>.sync(() => refreshable.onRefresh!()));
    await tester.pump();

    // Edits made in this window would be overwritten when the reload lands,
    // so the form is locked rather than silently losing input.
    final TextField domain = tester.widget<TextField>(
      find.widgetWithText(TextField, 'DNS Server Domain'),
    );
    expect(domain.enabled, isFalse);
    expect(find.text('old.example.com'), findsOneWidget);

    reload.complete();
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(
            find.widgetWithText(TextField, 'DNS Server Domain'),
          )
          .enabled,
      isTrue,
    );
  });

  testWidgets('DNS settings Save is disabled until settings load', (
    WidgetTester tester,
  ) async {
    final _RecordingSettingsActions actions = _RecordingSettingsActions();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // Never completes: the screen stays in its loading state.
          technitiumSettingsProvider(technitiumTestInstance).overrideWith(
            (Ref ref) async {
              await Completer<void>().future;
              return const TechnitiumSettings();
            },
          ),
          technitiumActionsProvider(
            technitiumTestInstance,
          ).overrideWith((Ref ref) => actions),
        ],
        child: const MaterialApp(
          home: TechnitiumDnsSettingsScreen(instance: technitiumTestInstance),
        ),
      ),
    );
    await tester.pump();

    final TextButton saveButton = tester.widget<TextButton>(
      find.ancestor(of: find.text('Save'), matching: find.byType(TextButton)),
    );
    expect(saveButton.onPressed, isNull);
    expect(actions.lastParams, isNull);
  });

  testWidgets('Zones tab reads the next page as the list is scrolled', (
    WidgetTester tester,
  ) async {
    final _ZonePager pager = _ZonePager(
      <String>[
        for (int i = 0; i < 30; i++) 'zone$i.example.com',
        'zzz.example.com',
      ],
    );

    await _pumpZones(tester, pager);

    // Page 1 is read on its own, without the tab asking for more yet.
    expect(pager.pages, <int>[1]);
    expect(find.text('zone0.example.com'), findsOneWidget);
    expect(find.text('zzz.example.com'), findsNothing);

    // Reaching the end of the list asks for the page after it, by itself.
    await tester.scrollUntilVisible(
      find.text('zzz.example.com'),
      300,
      scrollable: _listScrollable(),
    );
    await tester.pumpAndSettle();

    expect(pager.pages, <int>[1, 2]);
    expect(find.text('zzz.example.com'), findsOneWidget);
  });

  testWidgets('Zones list keeps the zones read when a later page fails', (
    WidgetTester tester,
  ) async {
    final _ZonePager pager = _ZonePager(
      <String>[
        for (int i = 0; i < 30; i++) 'zone$i.example.com',
        'zzz.example.com',
      ],
      failFromPage: 2,
    );

    await _pumpZones(tester, pager);
    expect(find.text('zone0.example.com'), findsOneWidget);

    // The failure costs the page that failed, not the list already read.
    await tester.scrollUntilVisible(
      find.text('Retry'),
      300,
      scrollable: _listScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not load more zones'), findsOneWidget);
    expect(pager.pages, <int>[1, 2]);

    // Retry asks for the page that failed again, not the one after it.
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(pager.pages, <int>[1, 2, 2]);

    // The zones from page 1 are still there, above the failure.
    await tester.scrollUntilVisible(
      find.text('zone0.example.com'),
      -300,
      scrollable: _listScrollable(),
    );
    expect(find.text('zone0.example.com'), findsOneWidget);
  });

  testWidgets('Zones list does not repeat a zone a later page overlaps', (
    WidgetTester tester,
  ) async {
    // A zone added while the list is being read shifts the pages under it, so
    // page 2 can begin with a zone page 1 already showed.
    final List<int> pages = <int>[];
    Future<TechnitiumZonePage> load({required int page}) async {
      pages.add(page);
      return TechnitiumZonePage(
        pageNumber: page,
        totalPages: 2,
        totalZones: 3,
        zones: <TechnitiumZone>[
          const TechnitiumZone(
            name: 'home.arpa',
            type: 'Primary',
            dnssecStatus: 'Signed',
          ),
          if (page == 2)
            const TechnitiumZone(
              name: 'corp.internal',
              type: 'Forwarder',
            ),
        ],
      );
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          technitiumZonesLoaderProvider(technitiumTestInstance)
              .overrideWithValue(load),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: TechnitiumZonesTab(instance: technitiumTestInstance),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(_listScrollable(), const Offset(0, -300));
    await tester.pumpAndSettle();

    expect(pages, <int>[1, 2]);
    // Shown once, even though both pages carried it.
    expect(find.text('home.arpa'), findsOneWidget);
    expect(find.text('corp.internal'), findsOneWidget);
  });

  testWidgets('Zones tab stops reading pages once another tab is in front', (
    WidgetTester tester,
  ) async {
    // Every page after the first waits on a gate, so the tab can be left while
    // a read is still in the air.
    final List<int> pages = <int>[];
    final List<Completer<void>> gates = <Completer<void>>[];
    Future<TechnitiumZonePage> load({required int page}) async {
      pages.add(page);
      if (page > 1) {
        final Completer<void> gate = Completer<void>();
        gates.add(gate);
        await gate.future;
      }
      return TechnitiumZonePage(
        pageNumber: page,
        totalPages: 20,
        totalZones: 200,
        zones: <TechnitiumZone>[
          for (int i = 0; i < 2; i++)
            TechnitiumZone(
              name: 'zone${(page - 1) * 2 + i}.example.com',
              type: 'Primary',
            ),
        ],
      );
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          technitiumZonesLoaderProvider(technitiumTestInstance)
              .overrideWithValue(load),
        ],
        child: const MaterialApp(
          home: TechnitiumShell(instance: technitiumTestInstance),
        ),
      ),
    );
    for (int i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // Open the Zones tab, which starts reading.
    await tester.tap(find.text('Zones'));
    await tester.pump();
    await tester.pump();

    // Leave for another tab while the next page is still in the air.
    await tester.tap(find.text('Overview'));
    await tester.pump();

    // Let the pending read land. The footer is rebuilt, but the tab is no
    // longer the one in front, so it must not ask for another page.
    for (final Completer<void> gate in gates) {
      if (!gate.isCompleted) gate.complete();
    }
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      for (final Completer<void> gate in gates) {
        if (!gate.isCompleted) gate.complete();
      }
    }

    // Page 1, plus the one read while the tab was still in front; the rest
    // wait until the user comes back to them.
    expect(pages, <int>[1, 2]);
  });

  testWidgets('Zones count describes what the filter is showing', (
    WidgetTester tester,
  ) async {
    final _ZonePager pager = _ZonePager(
      <String>['home.arpa', 'corp.internal'],
    );

    await _pumpZones(tester, pager);
    expect(find.text('All 2 zones shown'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'home');
    await tester.pumpAndSettle();

    // One zone is left on screen out of the two the server holds, so counting
    // both as shown would be wrong, and so would calling one of two "all".
    expect(find.text('Showing 1 of 2 zones'), findsOneWidget);
    expect(find.text('All 2 zones shown'), findsNothing);
    expect(find.text('All 1 zones shown'), findsNothing);
  });

  testWidgets('Zones filter reaches zones on a page not yet read', (
    WidgetTester tester,
  ) async {
    final _ZonePager pager = _ZonePager(
      <String>[
        for (int i = 0; i < 30; i++) 'zone$i.example.com',
        'zzz.example.com',
      ],
    );

    await _pumpZones(tester, pager);

    // `zzz` lands on a page the tab has not asked for. Filtering to it must
    // not strand the user on pages that cannot match.
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('zzz.example.com'),
      300,
      scrollable: _listScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('zzz.example.com'), findsOneWidget);
  });

  testWidgets('Query detail modal scrolls without overflow on short landscape',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TechnitiumQueryDetailModal(
            entry: const TechnitiumQueryEntry(
              qname: 'very.long.subdomain.example.com',
              qtype: 'TXT',
              clientIp: '192.168.1.50',
              responseType: 'Recursive',
              rcode: 'NoError',
              protocol: 'HTTPS',
              roundTripTimeMs: 12.4,
              answer: 'v=spf1 include:_spf.example.com ~all',
            ),
            onBlockDomain: (_) async {},
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Block domain'), 100);
    expect(find.text('Block domain'), findsOneWidget);
  });
}
