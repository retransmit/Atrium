import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

RtorrentFile _f(String path, {int size = 100, double done = 0, int priority = 1}) =>
    RtorrentFile(
      path: path,
      sizeBytes: size,
      completedChunks: (done * 100).round(),
      sizeChunks: 100,
      priority: priority,
    );

void main() {
  test('a single file stays at the root', () {
    final List<RtorrentFileNode> tree = buildRtorrentFileTree(<RtorrentFile>[_f('debian.iso')]);
    expect(tree, hasLength(1));
    expect(tree.single.isFolder, isFalse);
    expect(tree.single.fileIndex, 0);
    expect(tree.single.name, 'debian.iso');
  });

  test('paths become nested folders, folders first', () {
    final List<RtorrentFileNode> tree = buildRtorrentFileTree(<RtorrentFile>[
      _f('README'),
      _f('casper/vmlinuz'),
      _f('pool/main/a.deb'),
      _f('casper/initrd'),
    ]);
    expect(tree.map((RtorrentFileNode n) => n.name), <String>['casper', 'pool', 'README']);
    final RtorrentFileNode casper = tree.first;
    expect(casper.fileCount, 2);
    expect(casper.children.map((RtorrentFileNode n) => n.name), <String>['initrd', 'vmlinuz']);
    expect(casper.children.first.fileIndex, 3);
    expect(casper.path, 'casper');
    expect(tree[1].children.single.name, 'main');
    expect(tree[1].children.single.path, 'pool/main');
  });

  test('folder size and progress add up by bytes', () {
    final RtorrentFileNode d = buildRtorrentFileTree(<RtorrentFile>[
      _f('d/a', done: 1),
      _f('d/b', size: 300),
    ]).single;
    expect(d.sizeBytes, 400);
    expect(d.progress, 0.25);
  });

  test('folder priority is shared or null', () {
    expect(
      buildRtorrentFileTree(<RtorrentFile>[_f('d/a', priority: 2), _f('d/b', priority: 2)])
          .single
          .priority,
      2,
    );
    expect(
      buildRtorrentFileTree(<RtorrentFile>[_f('d/a', priority: 2), _f('d/b', priority: 0)])
          .single
          .priority,
      isNull,
    );
  });

  test('fileIndexes lists every file below', () {
    final RtorrentFileNode d = buildRtorrentFileTree(<RtorrentFile>[
      _f('x'),
      _f('d/a'),
      _f('d/e/b'),
    ]).first;
    expect(d.fileIndexes..sort(), <int>[1, 2]);
  });

  group('time formats', () {
    final DateTime now = DateTime(2026, 12, 9, 12);
    int ago(Duration d) => now.subtract(d).millisecondsSinceEpoch ~/ 1000;

    test('rtFmtAgo', () {
      expect(rtFmtAgo(0, now), '-');
      expect(rtFmtAgo(ago(const Duration(seconds: 45)), now), '45s');
      expect(rtFmtAgo(ago(const Duration(minutes: 12)), now), '12m');
      expect(rtFmtAgo(ago(const Duration(hours: 2, minutes: 10)), now), '2h 10m');
      expect(rtFmtAgo(ago(const Duration(days: 3, hours: 4)), now), '3d 4h');
    });

    test('rtFmtDay', () {
      int at(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
      expect(rtFmtDay(0, now), '-');
      expect(rtFmtDay(at(DateTime(2026, 12, 8, 9)), now), '8 Dec');
      expect(rtFmtDay(at(DateTime(2025, 12, 8, 9)), now), '8 Dec 2025');
    });
  });
}
