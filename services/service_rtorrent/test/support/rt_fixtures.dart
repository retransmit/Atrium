import 'package:service_rtorrent/service_rtorrent.dart';

/// A torrent built the way the API builds one, from a `d.multicall2` row in
/// [RtorrentTorrent.fields] order. Defaults describe a stopped, half-done,
/// unlabelled torrent so a test only spells out what it is about.
RtorrentTorrent rtTorrent({
  String hash = 'HASH',
  String name = 'name',
  int size = 100,
  int completed = 50,
  int down = 0,
  int up = 0,
  int ratio = 0,
  int uploaded = 0,
  bool active = false,
  bool open = false,
  bool complete = false,
  int hashing = 0,
  String message = '',
  String label = '',
  int priority = 2,
  int state = 0,
  int peersConnected = 0,
  int peersComplete = 0,
}) {
  return RtorrentTorrent.fromRow(<Object?>[
    hash,
    name,
    size,
    completed,
    size - completed,
    down,
    up,
    uploaded,
    ratio,
    active ? 1 : 0,
    open ? 1 : 0,
    complete ? 1 : 0,
    hashing,
    message,
    peersConnected,
    peersComplete,
    '/downloads',
    label,
    priority,
    state,
  ]);
}

/// A downloading torrent (started, open, active, incomplete).
RtorrentTorrent rtDownloading({String name = 'dl', String label = '', int down = 0}) =>
    rtTorrent(name: name, label: label, state: 1, open: true, active: true, down: down);

/// A seeding torrent (started, open, active, complete).
RtorrentTorrent rtSeeding({String name = 'seed', String label = '', int up = 0}) =>
    rtTorrent(
      name: name,
      label: label,
      state: 1,
      open: true,
      active: true,
      complete: true,
      completed: 100,
      up: up,
    );
