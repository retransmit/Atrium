import 'dart:io';

import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';

import 'upcoming_widget_refresher.dart';

/// Where the home-screen widgets' files live: the source for the background
/// job and the saved artwork.
Future<Directory> homeWidgetDirectory() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/home_widget');

/// The Upcoming widgets' snapshot in `home_widget`'s store, where the Kotlin
/// widget reads it.
class HomeWidgetHost implements UpcomingWidgetHost {
  static const String snapshotKey = 'upcoming_snapshot';
  /// Both widgets draw the same snapshot: the list and the poster strip.
  static const List<String> receivers = <String>[
    'app.atrium.widget.UpcomingWidgetReceiver',
    'app.atrium.widget.UpcomingPostersWidgetReceiver',
  ];

  @override
  Future<String?> readSnapshot() =>
      HomeWidget.getWidgetData<String>(snapshotKey);

  @override
  Future<void> writeSnapshot(String json) =>
      HomeWidget.saveWidgetData<String>(snapshotKey, json);

  @override
  Future<void> redraw() async {
    for (final String receiver in receivers) {
      try {
        await HomeWidget.updateWidget(qualifiedAndroidName: receiver);
      } catch (_) {
        // No widget to redraw is not a failure of the refresh.
      }
    }
  }

  @override
  Future<bool> hasWidgets() async {
    try {
      return (await HomeWidget.getInstalledWidgets()).isNotEmpty;
    } catch (_) {
      // Unknown: refresh rather than leave a placed widget stale.
      return true;
    }
  }
}
