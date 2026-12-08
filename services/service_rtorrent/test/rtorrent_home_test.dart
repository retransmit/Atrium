import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';
import 'support/rt_harness.dart';

void main() {
  testWidgets('owns its app bar, search and add button', (WidgetTester tester) async {
    final ProviderContainer c = await pumpRt(
      tester,
      const RtorrentHome(instance: rtInstance),
      overrides: rtOverrides(torrents: <RtorrentTorrent>[rtSeeding(name: 'ubuntu')]),
    );
    expect(find.byType(Scaffold), findsWidgets);
    expect(find.text('homeserver'), findsWidgets);
    expect(find.byTooltip('Add torrent'), findsOneWidget);
    expect(find.byTooltip('Sort'), findsOneWidget);

    await tester.tap(find.byTooltip('Search'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'ubu');
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)).query, 'ubu');

    await tester.tap(find.byTooltip('Close search'));
    await tester.pump();
    expect(c.read(rtorrentFilterProvider(rtInstance)).query, '');
  });
}
