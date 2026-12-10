import 'package:flutter_test/flutter_test.dart';
import 'package:service_glances/service_glances.dart';

GlancesDisk _disk(
  String path, {
  double percent = 50,
  int total = 1000,
  String device = '',
  String fsType = 'ext4',
}) =>
    GlancesDisk(
      path: path,
      percentage: percent,
      used: (total * percent / 100).round(),
      total: total,
      device: device,
      fsType: fsType,
    );

GlancesNetwork _net(String name, int rx, int tx) =>
    GlancesNetwork(interface: name, rxSpeed: rx, txSpeed: tx);

void main() {
  group('realDisks', () {
    test('drops system mounts and container plumbing', () {
      final List<GlancesDisk> disks = realDisks(<GlancesDisk>[
        _disk('/', device: '/dev/sda2'),
        _disk('/boot/efi', device: '/dev/sda1', fsType: 'vfat'),
        _disk('/run/user/1000', fsType: 'tmpfs'),
        _disk('/snap/core/123', fsType: 'squashfs'),
        _disk('/var/lib/docker/overlay2/x/merged', fsType: 'overlay'),
        _disk('/mnt/media', device: '/dev/sdb1'),
      ]);
      expect(
        disks.map((GlancesDisk d) => d.path),
        unorderedEquals(<String>['/', '/mnt/media']),
      );
    });

    test('lists a drive bind-mounted into Docker once', () {
      // Glances in a container sees the host's root drive behind every file
      // Docker mounts into it.
      final List<GlancesDisk> disks = realDisks(<GlancesDisk>[
        _disk('/etc/hostname', device: '/dev/nvme0n1p2'),
        _disk('/etc/hosts', device: '/dev/nvme0n1p2'),
        _disk('/rootfs', device: '/dev/nvme0n1p2'),
        _disk('/rootfs/mnt/backup', device: '/dev/sdc1'),
      ]);
      expect(
        disks.map((GlancesDisk d) => d.path),
        unorderedEquals(<String>['/rootfs', '/rootfs/mnt/backup']),
      );
    });

    test('keeps a mount whose name only starts like a system one', () {
      final List<GlancesDisk> disks = realDisks(<GlancesDisk>[
        _disk('/devdata', device: '/dev/sdd1'),
        _disk('/etcetera', device: '/dev/sde1'),
      ]);
      expect(disks, hasLength(2));
    });

    test('sorts fullest first and skips drives with no size', () {
      final List<GlancesDisk> disks = realDisks(<GlancesDisk>[
        _disk('/', percent: 42, device: 'a'),
        _disk('/mnt/backup', percent: 93, device: 'b'),
        _disk('/mnt/media', percent: 86, device: 'c'),
        _disk('/mnt/empty', total: 0, device: 'd'),
      ]);
      expect(
        disks.map((GlancesDisk d) => d.path),
        <String>['/mnt/backup', '/mnt/media', '/'],
      );
    });

    test('keeps a real drive mounted at /var/lib/docker', () {
      final List<GlancesDisk> disks = realDisks(<GlancesDisk>[
        _disk('/', device: '/dev/sda2'),
        _disk('/var/lib/docker', percent: 95, device: '/dev/sdb1'),
        _disk(
          '/var/lib/docker/overlay2/abc/merged',
          device: 'overlay',
          fsType: 'overlay',
        ),
      ]);
      expect(
        disks.map((GlancesDisk d) => d.path),
        <String>['/var/lib/docker', '/'],
      );
    });

    test("drops the host's system mounts seen under /rootfs", () {
      // Glances in Docker usually sees the host's root mounted at /rootfs.
      final List<GlancesDisk> disks = realDisks(<GlancesDisk>[
        _disk('/rootfs', device: '/dev/sda2'),
        _disk('/rootfs/boot/efi', device: '/dev/sda1', fsType: 'vfat'),
        _disk('/rootfs/boot', device: '/dev/sda3'),
        _disk('/rootfs/mnt/media', device: '/dev/sdb1'),
      ]);
      expect(
        disks.map((GlancesDisk d) => d.path),
        unorderedEquals(<String>['/rootfs', '/rootfs/mnt/media']),
      );
    });

    test('keeps every drive when Glances names no device', () {
      final List<GlancesDisk> disks = realDisks(<GlancesDisk>[
        _disk('/'),
        _disk('/data'),
      ]);
      expect(disks, hasLength(2));
    });
  });

  test('diskLabel is the last path segment, or / for the root', () {
    expect(diskLabel('/'), '/');
    expect(diskLabel('/mnt/media'), 'media');
    expect(diskLabel('/rootfs/mnt/backup/'), 'backup');
  });

  group('pickNetwork', () {
    final List<GlancesNetwork> nets = <GlancesNetwork>[
      _net('lo', 900, 900),
      _net('docker0', 500, 500),
      _net('br-486a8b7222de', 400, 400),
      _net('veth2f7ea72', 300, 300),
      _net('enx803f5df7ae23', 21520, 23698),
      _net('wlp0s20f3', 17837, 0),
      _net('tailscale0', 100, 100),
    ];

    test('with nothing pinned, takes the first real interface', () {
      final GlancesNetPick? pick = pickNetwork(nets, <String>{});
      expect(pick?.label, 'enx803f5df7ae23');
      expect(pick?.rx, 21520);
      expect(pick?.tx, 23698);
    });

    test('adds up the pinned interfaces', () {
      final GlancesNetPick? pick =
          pickNetwork(nets, <String>{'enx803f5df7ae23', 'wlp0s20f3'});
      expect(pick?.label, '2 interfaces');
      expect(pick?.rx, 21520 + 17837);
      expect(pick?.tx, 23698);
    });

    test('a single pinned interface is named, even a virtual one', () {
      final GlancesNetPick? pick = pickNetwork(nets, <String>{'tailscale0'});
      expect(pick?.label, 'tailscale0');
      expect(pick?.rx, 100);
    });

    test('pins that no longer exist fall back to the first real one', () {
      final GlancesNetPick? pick = pickNetwork(nets, <String>{'eth9'});
      expect(pick?.label, 'enx803f5df7ae23');
    });

    test('is null when there are only virtual interfaces', () {
      expect(
        pickNetwork(<GlancesNetwork>[_net('lo', 1, 1)], <String>{}),
        isNull,
      );
      expect(pickNetwork(const <GlancesNetwork>[], <String>{}), isNull);
    });
  });

  test('appendSample keeps the newest glancesHistoryLength samples', () {
    List<GlancesSample> history = <GlancesSample>[];
    for (int i = 0; i < glancesHistoryLength + 5; i++) {
      history =
          appendSample(history, GlancesSample(cpu: i.toDouble(), memory: 0));
    }
    expect(history, hasLength(glancesHistoryLength));
    expect(history.first.cpu, 5);
    expect(history.last.cpu, glancesHistoryLength + 4);
  });

  group('heldSeries', () {
    test('a missing reading repeats the last real one', () {
      expect(heldSeries(<double?>[60, null, 60]), <double>[60, 60, 60]);
    });

    test('a measured zero stays at zero', () {
      expect(heldSeries(<double?>[60, 0, 60]), <double>[60, 0, 60]);
    });

    test('missing readings before the first real one take its value', () {
      expect(heldSeries(<double?>[null, null, 40]), <double>[40, 40, 40]);
    });

    test('no readings at all is empty', () {
      expect(heldSeries(<double?>[null, null]), isEmpty);
      expect(heldSeries(const <double?>[]), isEmpty);
    });
  });

  test('formatRate picks a unit and keeps one decimal below 100', () {
    expect(formatRate(0), (value: '0', unit: 'B/s'));
    expect(formatRate(900), (value: '900', unit: 'B/s'));
    expect(formatRate(21520), (value: '21.0', unit: 'KB/s'));
    expect(formatRate(13002342), (value: '12.4', unit: 'MB/s'));
    expect(formatRate(150 * 1024 * 1024), (value: '150', unit: 'MB/s'));
  });
}
