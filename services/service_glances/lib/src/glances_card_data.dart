import 'models/glances_stats.dart';

/// Filesystem types that are never a real drive: container layers, memory
/// filesystems and the like.
const Set<String> _pseudoFsTypes = <String>{
  'aufs',
  'devtmpfs',
  'efivarfs',
  'fuse.lxcfs',
  'nsfs',
  'overlay',
  'proc',
  'ramfs',
  'squashfs',
  'sysfs',
  'tmpfs',
};

/// Mount points under these are system plumbing, not storage anyone fills.
const List<String> _systemMountPrefixes = <String>[
  '/boot',
  '/dev',
  '/etc',
  '/proc',
  '/run',
  '/snap',
  '/sys',
];

/// Where Glances running in Docker usually sees the host's root.
const String _hostRoot = '/rootfs';

bool _isSystemMount(String mountPath) {
  final String path = mountPath.startsWith('$_hostRoot/')
      ? mountPath.substring(_hostRoot.length)
      : mountPath;
  for (final String prefix in _systemMountPrefixes) {
    if (path == prefix || path.startsWith('$prefix/')) {
      return true;
    }
  }
  return false;
}

/// The drives worth showing, fullest first.
///
/// Drops container layers, memory filesystems and system mounts such as
/// `/boot/efi` (also as the host's `/rootfs/boot/efi`), and the files Docker
/// bind-mounts into the Glances container (`/etc/hostname` and friends). A
/// drive mounted in several places is listed once, under its shortest mount
/// point.
List<GlancesDisk> realDisks(List<GlancesDisk> disks) {
  final Map<String, GlancesDisk> byDevice = <String, GlancesDisk>{};
  final List<GlancesDisk> noDevice = <GlancesDisk>[];
  for (final GlancesDisk disk in disks) {
    if (disk.total <= 0 ||
        _pseudoFsTypes.contains(disk.fsType) ||
        _isSystemMount(disk.path)) {
      continue;
    }
    if (disk.device.isEmpty) {
      noDevice.add(disk);
      continue;
    }
    final GlancesDisk? seen = byDevice[disk.device];
    if (seen == null || disk.path.length < seen.path.length) {
      byDevice[disk.device] = disk;
    }
  }
  return <GlancesDisk>[...byDevice.values, ...noDevice]
    ..sort(
      (GlancesDisk a, GlancesDisk b) => b.percentage.compareTo(a.percentage),
    );
}

/// A short name for a mount point: its last segment, or `/` for the root.
String diskLabel(String path) {
  final List<String> parts =
      path.split('/').where((String p) => p.isNotEmpty).toList();
  return parts.isEmpty ? '/' : parts.last;
}

/// Interface names that belong to containers, bridges and VPNs. Counting them
/// alongside the real link would count the same traffic twice.
final RegExp _virtualInterface = RegExp(
  r'^(lo|veth|docker|br-|virbr|tailscale|wg|tun|tap|zt|cni|flannel|cali|vnet)',
);

/// The traffic the card shows for one server.
class GlancesNetPick {
  const GlancesNetPick({
    required this.label,
    required this.rx,
    required this.tx,
  });

  /// The interface name, or how many interfaces were added up.
  final String label;

  /// Bytes per second received and sent.
  final int rx;
  final int tx;
}

/// The traffic to show: the interfaces pinned on the Glances screen added
/// up, or, with none pinned, the first one that is not virtual. Null when
/// there is nothing to show.
GlancesNetPick? pickNetwork(
  List<GlancesNetwork> networks,
  Set<String> pinned,
) {
  if (pinned.isNotEmpty) {
    final List<GlancesNetwork> chosen = <GlancesNetwork>[
      for (final GlancesNetwork n in networks)
        if (pinned.contains(n.interface)) n,
    ];
    if (chosen.isNotEmpty) {
      return GlancesNetPick(
        label: chosen.length == 1
            ? chosen.single.interface
            : '${chosen.length} interfaces',
        rx: chosen.fold(0, (int sum, GlancesNetwork n) => sum + n.rxSpeed),
        tx: chosen.fold(0, (int sum, GlancesNetwork n) => sum + n.txSpeed),
      );
    }
  }
  for (final GlancesNetwork n in networks) {
    if (!_virtualInterface.hasMatch(n.interface)) {
      return GlancesNetPick(label: n.interface, rx: n.rxSpeed, tx: n.txSpeed);
    }
  }
  return null;
}

/// One poll's worth of the numbers the card draws as graphs.
class GlancesSample {
  const GlancesSample({
    required this.cpu,
    required this.memory,
    this.gpu,
    this.rx,
    this.tx,
  });

  factory GlancesSample.of(GlancesStats stats, Set<String> pinned) {
    final GlancesNetPick? net = pickNetwork(stats.network, pinned);
    return GlancesSample(
      cpu: stats.cpu.totalUsage,
      memory: stats.memory.percentage,
      gpu: stats.gpus.isEmpty ? null : stats.gpus.first.proc,
      rx: net?.rx,
      tx: net?.tx,
    );
  }

  final double cpu;
  final double memory;
  final double? gpu;
  final int? rx;
  final int? tx;
}

/// How many polls the graphs keep.
const int glancesHistoryLength = 30;

/// [history] with [sample] added at the end, oldest dropped past
/// [glancesHistoryLength].
List<GlancesSample> appendSample(
  List<GlancesSample> history,
  GlancesSample sample,
) {
  final List<GlancesSample> next = <GlancesSample>[...history, sample];
  return next.length > glancesHistoryLength
      ? next.sublist(next.length - glancesHistoryLength)
      : next;
}

/// A speed in bytes per second, split into number and unit for display.
({String value, String unit}) formatRate(num bytesPerSecond) {
  const List<String> units = <String>['B/s', 'KB/s', 'MB/s', 'GB/s'];
  double v = bytesPerSecond.toDouble();
  int u = 0;
  while (v >= 1024 && u < units.length - 1) {
    v /= 1024;
    u++;
  }
  final String value = u == 0 || v >= 100
      ? v.round().toString()
      : v.toStringAsFixed(1);
  return (value: value, unit: units[u]);
}

/// [readings] with each missing one (a poll where the value could not be
/// read) replaced by the last real reading, so a failed request does not
/// draw as a drop to zero. Missing readings before the first real one take
/// its value. Empty when nothing was ever read.
List<double> heldSeries(List<double?> readings) {
  double? last;
  for (final double? r in readings) {
    if (r != null) {
      last = r;
      break;
    }
  }
  if (last == null) {
    return const <double>[];
  }
  return <double>[
    for (final double? r in readings) last = r ?? last!,
  ];
}
