import 'package:core_models/core_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';

import 'models/rtorrent_detail.dart';
import 'rtorrent_providers.dart';

/// One poll's global transfer rates, in bytes per second.
@immutable
class RtorrentSpeedSample {
  const RtorrentSpeedSample({required this.down, required this.up});

  final int down;
  final int up;
}

/// How many polls the speed graphs keep.
const int rtorrentSpeedHistoryLength = 30;

/// [history] with [sample] added at the end, oldest dropped past
/// [rtorrentSpeedHistoryLength].
List<RtorrentSpeedSample> appendRtorrentSpeed(
  List<RtorrentSpeedSample> history,
  RtorrentSpeedSample sample,
) {
  final List<RtorrentSpeedSample> next = <RtorrentSpeedSample>[
    ...history,
    sample,
  ];
  return next.length > rtorrentSpeedHistoryLength
      ? next.sublist(next.length - rtorrentSpeedHistoryLength)
      : next;
}

/// Recent global rates for an instance, newest last. rTorrent keeps no rate
/// history of its own, so this records the screen's own polls of
/// [rtorrentGlobalProvider]: one point per answer, none for a failed poll.
final rtorrentSpeedHistoryProvider = NotifierProvider.autoDispose
    .family<RtorrentSpeedHistory, List<RtorrentSpeedSample>, Instance>(
  RtorrentSpeedHistory.new,
);

class RtorrentSpeedHistory extends Notifier<List<RtorrentSpeedSample>> {
  RtorrentSpeedHistory(this.instance);

  final Instance instance;

  @override
  List<RtorrentSpeedSample> build() {
    ref.listen<AsyncValue<RtorrentGlobal>>(
      rtorrentGlobalProvider(instance),
      (AsyncValue<RtorrentGlobal>? previous, AsyncValue<RtorrentGlobal> next) {
        final RtorrentGlobal? value = next.value;
        if (value == null || next.hasError || next.isLoading) return;
        if (identical(value, previous?.value)) return;
        state = appendRtorrentSpeed(
          state,
          RtorrentSpeedSample(down: value.downRate, up: value.upRate),
        );
      },
    );
    final RtorrentGlobal? now = ref.read(rtorrentGlobalProvider(instance)).value;
    return now == null
        ? const <RtorrentSpeedSample>[]
        : <RtorrentSpeedSample>[
            RtorrentSpeedSample(down: now.downRate, up: now.upRate),
          ];
  }
}
