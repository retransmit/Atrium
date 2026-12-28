import 'package:atrium/src/screens/silo_search.dart';
import 'package:core_models/core_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_jellyfin/service_jellyfin.dart';

JellyfinItem hit(String type, {String? seriesName, String name = 'Hit'}) =>
    JellyfinItem(id: 'item-1', name: name, type: type, seriesName: seriesName);

const Instance silo = Instance(
  id: 'silo-1',
  name: 'Silo',
  kind: ServiceKind.silo,
  localUrl: 'http://silo.test',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: const InstanceAuth.apiKey(apiKey: 'k'),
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
}
