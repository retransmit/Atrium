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
      if (await file.exists()) {
        final Uint8List bytes = await file.readAsBytes();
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
          name: '192.168.1.50', domain: 'macbook.lan', hits: 4200),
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
    enableBlocking: true,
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
          technitiumZonesProvider(technitiumTestInstance).overrideWith(
            (_) async => const TechnitiumZonePage(
              zones: <TechnitiumZone>[
                TechnitiumZone(
                  name: 'home.arpa',
                  type: 'Primary',
                  disabled: false,
                  dnssecStatus: 'Signed',
                ),
                TechnitiumZone(
                  name: 'corp.internal',
                  type: 'Forwarder',
                  disabled: false,
                ),
              ],
            ),
          ),
          technitiumQueryLogProvider(technitiumTestInstance).overrideWith(
            (Ref ref) async {
              final String search = ref.watch(
                  technitiumQueryLogSearchProvider(technitiumTestInstance));
              if (search == 'empty') {
                return const TechnitiumQueryLogPage(
                    entries: <TechnitiumQueryEntry>[]);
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
