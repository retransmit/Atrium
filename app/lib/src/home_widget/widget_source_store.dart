import 'dart:convert';
import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_profile/core_profile.dart';

/// The services Atrium's home-screen widgets read, for the background job.
///
/// The job runs in its own isolate and must not open the app's Hive boxes,
/// which the app may hold open at the same moment. So the app writes the
/// active profile here, keeping only the calendar services and with every
/// secret blanked, exactly as the profiles box holds it. The job reads it
/// back and takes the secrets from secure storage.
class WidgetSourceStore {
  WidgetSourceStore(this._dir, this._secrets);

  final Directory _dir;
  final ProfileSecrets _secrets;

  static const Set<ServiceKind> _kinds = <ServiceKind>{
    ServiceKind.sonarr,
    ServiceKind.radarr,
    ServiceKind.lidarr,
    ServiceKind.silo,
  };

  File get _file => File('${_dir.path}/source.json');

  /// Saves [active] for the job, or removes the saved copy when there is no
  /// active profile.
  Future<void> write(Profile? active) async {
    if (active == null) {
      if (_file.existsSync()) {
        await _file.delete();
      }
      return;
    }
    final Profile kept = ProfileSecrets.redact(active.copyWith(
      instances: active.instances
          .where((Instance i) => _kinds.contains(i.kind))
          .toList(),
    ));
    await _dir.create(recursive: true);
    final File tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(jsonEncode(kept.toJson()), flush: true);
    await tmp.rename(_file.path);
  }

  /// The saved profile with its secrets, or null when none is saved or it
  /// cannot be read.
  Future<Profile?> read() async {
    try {
      if (!_file.existsSync()) {
        return null;
      }
      final Profile redacted = Profile.fromJson(
        jsonDecode(await _file.readAsString()) as Map<String, dynamic>,
      );
      return await _secrets.rehydrate(redacted);
    } catch (_) {
      return null;
    }
  }
}
