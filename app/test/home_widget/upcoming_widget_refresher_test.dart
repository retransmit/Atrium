import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:atrium/src/home_widget/upcoming_snapshot.dart';
import 'package:atrium/src/home_widget/upcoming_widget_refresher.dart';
import 'package:atrium/src/screens/calendar_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_sonarr/service_sonarr.dart';

class _Host implements UpcomingWidgetHost {
  String? saved;
  int redraws = 0;

  @override
  Future<String?> readSnapshot() async => saved;

  @override
  Future<void> writeSnapshot(String json) async => saved = json;

  @override
  Future<void> redraw() async => redraws++;

  bool widgets = true;

  @override
  Future<bool> hasWidgets() async => widgets;

  UpcomingSnapshot get snapshot => UpcomingSnapshot.fromJsonString(saved!)!;
}

final Instance _sonarr = Instance(
  id: 'sonarr',
  name: 'Home',
  kind: ServiceKind.sonarr,
  localUrl: 'http://home.test',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: const InstanceAuth.apiKey(apiKey: 'k'),
);

int _ids = 0;

SonarrCalendarEvent _ep(int seriesId, DateTime airs) => SonarrCalendarEvent(
      SonarrEpisode(
        id: ++_ids,
        seriesId: seriesId,
        seasonNumber: 1,
        episodeNumber: 1,
        title: 'Episode',
        hasFile: false,
        monitored: true,
        airDateUtc: airs.toUtc().toIso8601String(),
        series: SonarrSeries(id: seriesId, title: 'Show $seriesId'),
      ),
      _sonarr,
      posterUrl: 'http://home.test/poster/$seriesId.jpg',
      backdropUrl: 'http://home.test/fanart/$seriesId.jpg',
    );

Future<Uint8List> _png(int width, int height) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF336699),
  );
  final ui.Image image = await recorder.endRecording().toImage(width, height);
  final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Future<int> _width(String path) async {
  final ui.Codec codec =
      await ui.instantiateImageCodec(await File(path).readAsBytes());
  return (await codec.getNextFrame()).image.width;
}

void main() {
  final DateTime now = DateTime.now();
  final DateTime soon = DateTime(now.year, now.month, now.day, 23);
  late Directory dir;
  late _Host host;
  late Uint8List small;
  late int fetches;

  UpcomingWidgetRefresher refresher({ImageFetch? fetch}) =>
      UpcomingWidgetRefresher(
        imageDir: dir,
        host: host,
        fetchImage: fetch ??
            (CalendarEvent e, String url) async {
              fetches++;
              return small;
            },
      );

  UpcomingLoad loaded(List<CalendarEvent> events,
          {int failed = 0, int total = 1, bool hasServices = true}) =>
      () async => UpcomingLoadResult(
            events: events,
            hasServices: hasServices,
            failedInstances: failed,
            totalInstances: total,
          );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('upcoming_widget');
    host = _Host();
    fetches = 0;
  });
  tearDown(() => dir.delete(recursive: true));

  testWidgets('all instances failing keeps the last rows and marks them stale',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      small = await _png(10, 10);
      await refresher().refresh(loaded(<CalendarEvent>[_ep(1, soon)]));
      await refresher()
          .refresh(loaded(const <CalendarEvent>[], failed: 1, total: 1));
      expect(host.snapshot.rows, hasLength(1));
      expect(host.snapshot.lastAttemptFailed, isTrue);
      await refresher().refresh(() async => throw StateError('offline'));
      expect(host.snapshot.rows, hasLength(1));
      expect(host.snapshot.lastAttemptFailed, isTrue);
    });
  });

  testWidgets('one instance failing still shows the others',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      small = await _png(10, 10);
      await refresher().refresh(
          loaded(<CalendarEvent>[_ep(1, soon)], failed: 1, total: 2));
      expect(host.snapshot.rows, hasLength(1));
      // A fresh list from the servers that answered is not stale.
      expect(host.snapshot.lastAttemptFailed, isFalse);
    });
  });

  testWidgets('no services replaces old rows', (WidgetTester tester) async {
    await tester.runAsync(() async {
      small = await _png(10, 10);
      await refresher().refresh(loaded(<CalendarEvent>[_ep(1, soon)]));
      expect(dir.listSync().whereType<File>(), isNotEmpty);
      await refresher().refresh(loaded(const <CalendarEvent>[],
          total: 0, hasServices: false));
      expect(host.snapshot.state, UpcomingSnapshotState.noServices);
      expect(host.snapshot.rows, isEmpty);
      expect(
          dir.listSync().whereType<File>().where((File f) => f.path.endsWith('.png')),
          isEmpty);
    });
  });

  testWidgets('a failed image leaves a placeholder',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      await refresher(fetch: (CalendarEvent e, String url) async => null)
          .refresh(loaded(<CalendarEvent>[_ep(1, soon)]));
      expect(host.snapshot.rows.single.posterFile, isNull);
      await refresher(
              fetch: (CalendarEvent e, String url) async =>
                  Uint8List.fromList(<int>[1, 2, 3]))
          .refresh(loaded(<CalendarEvent>[_ep(1, soon)]));
      expect(host.snapshot.rows.single.posterFile, isNull);
    });
  });

  testWidgets('unreferenced images are deleted, kept ones are not refetched',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      small = await _png(10, 10);
      await refresher()
          .refresh(loaded(<CalendarEvent>[_ep(1, soon), _ep(2, soon)]));
      expect(fetches, 2);
      final String gone = host.snapshot.rows
          .firstWhere((UpcomingRow r) => r.title == 'Show 2')
          .posterFile!;
      await refresher().refresh(loaded(<CalendarEvent>[_ep(1, soon)]));
      expect(fetches, 2);
      expect(File(gone).existsSync(), isFalse);
      expect(File(host.snapshot.rows.single.posterFile!).existsSync(), isTrue);
    });
  });

  testWidgets('a huge image is scaled to the target width',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      small = await _png(2000, 3000);
      await refresher().refresh(loaded(<CalendarEvent>[_ep(1, soon)]));
      final UpcomingRow row = host.snapshot.rows.single;
      expect(await _width(row.posterFile!), 200);
    });
  });

  testWidgets('redraw is called once per refresh', (WidgetTester tester) async {
    await tester.runAsync(() async {
      small = await _png(10, 10);
      await refresher().refresh(loaded(<CalendarEvent>[_ep(1, soon)]));
      await refresher().refresh(() async => throw StateError('offline'));
      expect(host.redraws, 2);
    });
  });

  testWidgets('no widget on the home screen fetches nothing',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      small = await _png(10, 10);
      host.widgets = false;
      int loads = 0;
      await refresher().refresh(() async {
        loads++;
        return loaded(<CalendarEvent>[_ep(1, soon)])();
      });
      expect(loads, 0);
      expect(fetches, 0);
      expect(host.saved, isNull);
    });
  });

  testWidgets('a failed refresh does not keep another profile\'s rows',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      small = await _png(10, 10);
      await refresher()
          .refresh(loaded(<CalendarEvent>[_ep(1, soon)]), profileId: 'home');
      await refresher().refresh(
          loaded(const <CalendarEvent>[], failed: 1, total: 1),
          profileId: 'remote');
      expect(host.snapshot.rows, isEmpty);
      expect(host.snapshot.state, UpcomingSnapshotState.unreachable);
    });
  });

  testWidgets('a failed refresh of the same profile keeps its rows',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      small = await _png(10, 10);
      await refresher()
          .refresh(loaded(<CalendarEvent>[_ep(1, soon)]), profileId: 'home');
      await refresher().refresh(
          loaded(const <CalendarEvent>[], failed: 1, total: 1),
          profileId: 'home');
      expect(host.snapshot.rows, hasLength(1));
      expect(host.snapshot.lastAttemptFailed, isTrue);
    });
  });

  testWidgets('a first refresh that reaches nothing says so',
      (WidgetTester tester) async {
    await tester.runAsync(() async {
      await refresher()
          .refresh(loaded(const <CalendarEvent>[], failed: 1, total: 1));
      expect(host.snapshot.state, UpcomingSnapshotState.unreachable);
    });
  });
}
