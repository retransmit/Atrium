import 'package:flutter_test/flutter_test.dart';
import 'package:service_rtorrent/service_rtorrent.dart';

import 'support/rt_fixtures.dart';

void main() {
  test('query matches name case-insensitively', () {
    final List<RtorrentTorrent> out = filterRtorrentTorrents(
      <RtorrentTorrent>[rtTorrent(name: 'Ubuntu.iso'), rtTorrent(name: 'debian.iso')],
      const RtorrentFilter(query: 'UBU'),
    );
    expect(out.map((RtorrentTorrent t) => t.name), <String>['Ubuntu.iso']);
  });

  test('noLabel keeps only unlabelled', () {
    final List<RtorrentTorrent> out = filterRtorrentTorrents(
      <RtorrentTorrent>[rtTorrent(name: 'a'), rtTorrent(name: 'b', label: 'linux')],
      const RtorrentFilter(label: rtorrentNoLabel),
    );
    expect(out.map((RtorrentTorrent t) => t.name), <String>['a']);
  });

  test('status, label and query combine', () {
    final List<RtorrentTorrent> all = <RtorrentTorrent>[
      rtSeeding(name: 'ubuntu', label: 'linux'),
      rtSeeding(name: 'ubuntu-tv', label: 'tv'),
      rtDownloading(name: 'ubuntu-dl', label: 'linux'),
      rtSeeding(name: 'debian', label: 'linux'),
    ];
    final List<RtorrentTorrent> out = filterRtorrentTorrents(
      all,
      const RtorrentFilter(
        status: RtorrentStatus.seeding,
        label: 'linux',
        query: 'ubu',
      ),
    );
    expect(out.map((RtorrentTorrent t) => t.name), <String>['ubuntu']);
  });

  test('a blank query matches everything', () {
    expect(
      filterRtorrentTorrents(
        <RtorrentTorrent>[rtTorrent(name: 'a'), rtTorrent(name: 'b')],
        const RtorrentFilter(query: '   '),
      ),
      hasLength(2),
    );
  });

  test('statusCounts covers every status', () {
    final Map<RtorrentStatus, int> empty = rtorrentStatusCounts(const <RtorrentTorrent>[]);
    expect(empty.keys, unorderedEquals(RtorrentStatus.values));
    expect(empty.values.every((int n) => n == 0), isTrue);

    final List<RtorrentTorrent> mixed = <RtorrentTorrent>[
      rtSeeding(),
      rtSeeding(),
      rtDownloading(),
      rtTorrent(),
      rtTorrent(message: 'Tracker: timed out', state: 1),
    ];
    final Map<RtorrentStatus, int> counts = rtorrentStatusCounts(mixed);
    expect(counts[RtorrentStatus.seeding], 2);
    expect(counts[RtorrentStatus.downloading], 1);
    expect(counts[RtorrentStatus.stopped], 1);
    expect(counts[RtorrentStatus.error], 1);
    expect(counts.values.fold(0, (int a, int b) => a + b), mixed.length);
  });

  test('staleLabelFallsBack', () {
    final List<RtorrentTorrent> all = <RtorrentTorrent>[rtTorrent(label: 'linux')];
    expect(
      effectiveRtorrentFilter(const RtorrentFilter(label: 'gone'), all).label,
      '',
    );
    expect(
      effectiveRtorrentFilter(const RtorrentFilter(label: 'linux'), all).label,
      'linux',
    );
    expect(
      effectiveRtorrentFilter(
        const RtorrentFilter(label: rtorrentNoLabel),
        <RtorrentTorrent>[...all, rtTorrent()],
      ).label,
      rtorrentNoLabel,
    );
  });

  test('filter equality includes the query', () {
    expect(const RtorrentFilter(query: 'a'), isNot(const RtorrentFilter()));
    expect(const RtorrentFilter(query: 'a').isActive, isTrue);
    expect(
      const RtorrentFilter(query: 'a').copyWith(query: '').query,
      '',
    );
  });

  test('No label falls back once it no longer applies', () {
    // Nothing unlabelled any more: the chip is gone, so the filter must go too.
    expect(
      effectiveRtorrentFilter(
        const RtorrentFilter(label: rtorrentNoLabel),
        <RtorrentTorrent>[rtTorrent(label: 'linux')],
      ).label,
      '',
    );
    // Nothing labelled at all: no chips are shown, so neither can this one be.
    expect(
      effectiveRtorrentFilter(
        const RtorrentFilter(label: rtorrentNoLabel),
        <RtorrentTorrent>[rtTorrent()],
      ).label,
      '',
    );
  });

  group('selection', () {
    test('prune drops hashes no longer in the list', () {
      expect(
        pruneRtorrentSelection(<String>{'a', 'b'}, <RtorrentTorrent>[rtTorrent(hash: 'a')]),
        <String>{'a'},
      );
    });

    test('prune returns the same set when nothing is gone', () {
      final Set<String> selected = <String>{'a'};
      expect(
        identical(
          pruneRtorrentSelection(selected, <RtorrentTorrent>[rtTorrent(hash: 'a'), rtTorrent(hash: 'b')]),
          selected,
        ),
        isTrue,
      );
    });

    test('toggle adds then removes', () {
      final Set<String> once = toggleRtorrentSelection(const <String>{}, 'a');
      expect(once, <String>{'a'});
      expect(toggleRtorrentSelection(once, 'a'), isEmpty);
    });
  });
}

