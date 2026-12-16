import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';

import '../screens/calendar_screen.dart';
import 'upcoming_snapshot.dart';

/// What one fetch of the next 7 days found.
class UpcomingLoadResult {
  const UpcomingLoadResult({
    required this.events,
    required this.hasServices,
    required this.failedInstances,
    required this.totalInstances,
  });

  final List<CalendarEvent> events;

  /// The active profile has a Sonarr, Radarr or Lidarr at all.
  final bool hasServices;
  final int failedInstances;
  final int totalInstances;
}

typedef UpcomingLoad = Future<UpcomingLoadResult> Function();

/// Downloads one piece of [event]'s artwork, or null when it cannot.
typedef ImageFetch = Future<Uint8List?> Function(
    CalendarEvent event, String url);

/// Where the snapshot is kept and how Android is told to redraw.
abstract interface class UpcomingWidgetHost {
  Future<String?> readSnapshot();
  Future<void> writeSnapshot(String json);
  Future<void> redraw();

  /// Whether any of the widgets is on the home screen. Without one there is
  /// nothing to refresh, so nothing is fetched.
  Future<bool> hasWidgets();
}

/// Poster width: sharp at the poster strip's size on a dense screen.
const int upcomingPosterWidth = 200;

/// [bytes] decoded at [width] pixels wide and saved as PNG, or null when they
/// are not an image. Decoding at the target width keeps a 4K fanart from
/// ever being held at full size.
Future<Uint8List?> resizePng(Uint8List bytes, {required int width}) async {
  try {
    final ui.Codec codec =
        await ui.instantiateImageCodec(bytes, targetWidth: width);
    final ui.Image image = (await codec.getNextFrame()).image;
    final ByteData? data =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    codec.dispose();
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

/// Fetches the next 7 days, saves them for the Upcoming home-screen widget,
/// and asks Android to redraw it.
class UpcomingWidgetRefresher {
  UpcomingWidgetRefresher({
    required Directory imageDir,
    required UpcomingWidgetHost host,
    required ImageFetch fetchImage,
    DateTime Function() now = DateTime.now,
  })  : _imageDir = imageDir,
        _host = host,
        _fetchImage = fetchImage,
        _now = now;

  final Directory _imageDir;
  final UpcomingWidgetHost _host;
  final ImageFetch _fetchImage;
  final DateTime Function() _now;

  /// Refreshes from [load], the services of the profile [profileId].
  Future<void> refresh(UpcomingLoad load, {String? profileId}) async {
    if (!await _host.hasWidgets()) return;
    UpcomingLoadResult? result;
    try {
      result = await load();
    } catch (_) {
      result = null;
    }

    if (result == null ||
        (result.totalInstances > 0 &&
            result.failedInstances >= result.totalInstances)) {
      // Nothing answered: keep what the widget had from this profile, marked
      // as stale. Another profile's rows would link to the wrong services.
      final String? previous = await _host.readSnapshot();
      final UpcomingSnapshot? before =
          previous == null ? null : UpcomingSnapshot.fromJsonString(previous);
      final UpcomingSnapshot kept =
          before != null && before.profileId == profileId
              ? before
              : UpcomingSnapshot(
                  state: UpcomingSnapshotState.unreachable,
                  updatedAt: _now(),
                  rows: const <UpcomingRow>[],
                  profileId: profileId,
                );
      await _host
          .writeSnapshot(kept.copyWith(lastAttemptFailed: true).toJsonString());
      await _host.redraw();
      return;
    }

    final UpcomingSnapshot snapshot = buildUpcomingSnapshot(
      result.events,
      now: _now(),
      hasServices: result.hasServices,
    ).copyWith(profileId: profileId);

    // Rows keep the event that drew them, for the artwork's instance.
    final Map<String, CalendarEvent> byLink = <String, CalendarEvent>{
      for (final CalendarEvent e in result.events) upcomingRowLink(e): e,
    };
    await _imageDir.create(recursive: true);
    final Set<String> keep = <String>{};
    for (final UpcomingRow row in snapshot.rows) {
      final CalendarEvent? event = byLink[row.link];
      final String stem = sha1.convert(utf8.encode(row.key)).toString();
      row.posterFile = await _saveImage(
          event, row.posterUrl, '${stem}_poster.png', upcomingPosterWidth);
      if (row.posterFile != null) keep.add(_name(row.posterFile!));
    }
    // By file name: the listing and the saved paths need not share
    // separators.
    for (final FileSystemEntity f in _imageDir.listSync()) {
      final String name = _name(f.path);
      if (f is File && name.endsWith('.png') && !keep.contains(name)) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }

    await _host.writeSnapshot(snapshot.toJsonString());
    await _host.redraw();
  }

  static String _name(String path) => path.split(RegExp(r'[/\\]')).last;

  /// The saved file's path, reusing one already saved, or null when there is
  /// no artwork or it cannot be fetched.
  Future<String?> _saveImage(
    CalendarEvent? event,
    String? url,
    String name,
    int width,
  ) async {
    if (event == null || url == null) {
      return null;
    }
    final File file = File('${_imageDir.path}/$name');
    if (file.existsSync()) {
      return file.path;
    }
    try {
      final Uint8List? bytes = await _fetchImage(event, url);
      if (bytes == null) {
        return null;
      }
      final Uint8List? png = await resizePng(bytes, width: width);
      if (png == null) {
        return null;
      }
      await file.writeAsBytes(png, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
