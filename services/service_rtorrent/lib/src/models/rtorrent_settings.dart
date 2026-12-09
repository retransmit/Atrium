import 'package:flutter/foundation.dart';

/// rTorrent's runtime settings that Atrium can show and change. A null field
/// is one this rTorrent did not report (an older build without the command),
/// and its row is left out.
///
/// rTorrent cannot save these: they last until it restarts, when its config
/// file sets them again.
@immutable
class RtorrentSettings {
  const RtorrentSettings({
    this.downLimit,
    this.upLimit,
    this.minPeers,
    this.maxPeers,
    this.minPeersSeed,
    this.maxPeersSeed,
    this.maxUploads,
    this.maxUploadsGlobal,
    this.maxDownloadsGlobal,
    this.udpTrackers,
    this.pex,
    this.defaultDirectory,
    this.hashOnCompletion,
    this.maxOpenFiles,
    this.listenPorts,
    this.dhtMode,
  });

  /// Built from getter results by command name; [dhtMode] comes separately
  /// from `dht.statistics`.
  factory RtorrentSettings.fromCommands(
    Map<String, Object?> values, {
    String? dhtMode,
  }) {
    int? i(String field) {
      final Object? v = values[getters[field]];
      if (v == null) return null;
      return v is int ? v : (v is num ? v.toInt() : int.tryParse('$v'));
    }

    bool? b(String field) {
      final int? n = i(field);
      return n == null ? null : n != 0;
    }

    String? s(String field) {
      final Object? v = values[getters[field]];
      return v == null ? null : '$v';
    }

    return RtorrentSettings(
      downLimit: i('downLimit'),
      upLimit: i('upLimit'),
      minPeers: i('minPeers'),
      maxPeers: i('maxPeers'),
      minPeersSeed: i('minPeersSeed'),
      maxPeersSeed: i('maxPeersSeed'),
      maxUploads: i('maxUploads'),
      maxUploadsGlobal: i('maxUploadsGlobal'),
      maxDownloadsGlobal: i('maxDownloadsGlobal'),
      udpTrackers: b('udpTrackers'),
      pex: b('pex'),
      defaultDirectory: s('defaultDirectory'),
      hashOnCompletion: b('hashOnCompletion'),
      maxOpenFiles: i('maxOpenFiles'),
      listenPorts: s('listenPorts'),
      dhtMode: dhtMode,
    );
  }

  /// Each field's getter; its setter is the same name plus `.set`.
  static const Map<String, String> getters = <String, String>{
    'downLimit': 'throttle.global_down.max_rate',
    'upLimit': 'throttle.global_up.max_rate',
    'minPeers': 'throttle.min_peers.normal',
    'maxPeers': 'throttle.max_peers.normal',
    'minPeersSeed': 'throttle.min_peers.seed',
    'maxPeersSeed': 'throttle.max_peers.seed',
    'maxUploads': 'throttle.max_uploads',
    'maxUploadsGlobal': 'throttle.max_uploads.global',
    'maxDownloadsGlobal': 'throttle.max_downloads.global',
    'udpTrackers': 'trackers.use_udp',
    'pex': 'protocol.pex',
    'defaultDirectory': 'directory.default',
    'hashOnCompletion': 'pieces.hash.on_completion',
    'maxOpenFiles': 'network.max_open_files',
    'listenPorts': 'network.listen.port.range',
  };

  /// DHT has a setter only; its mode is read from this struct's `dht` key.
  static const String dhtStatistics = 'dht.statistics';

  final int? downLimit;
  final int? upLimit;
  final int? minPeers;
  final int? maxPeers;
  final int? minPeersSeed;
  final int? maxPeersSeed;
  final int? maxUploads;
  final int? maxUploadsGlobal;
  final int? maxDownloadsGlobal;
  final bool? udpTrackers;
  final bool? pex;
  final String? defaultDirectory;
  final bool? hashOnCompletion;
  final int? maxOpenFiles;
  final String? listenPorts;
  final String? dhtMode;
}
