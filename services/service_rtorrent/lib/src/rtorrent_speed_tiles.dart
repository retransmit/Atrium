import 'dart:math' as math;

import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/rtorrent_detail.dart';
import 'rtorrent_api.dart';
import 'rtorrent_format.dart';
import 'rtorrent_providers.dart';
import 'rtorrent_speed_dialog.dart';
import 'rtorrent_speed_history.dart';

/// The two live rates as bold tiles, each with a graph of recent polls. A tap
/// sets that direction's global limit, and a set limit is shown on the tile,
/// so the caps stay one tap away.
class RtorrentSpeedTiles extends ConsumerWidget {
  const RtorrentSpeedTiles({
    required this.instance,
    required this.run,
    super.key,
  });

  final Instance instance;

  /// Runs an API call the way the screen does: errors to a snackbar, then a
  /// refresh.
  final void Function(Future<void> Function(RtorrentApi api) action) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final RtorrentGlobal g = ref.watch(rtorrentGlobalProvider(instance)).value ??
        const RtorrentGlobal();
    final List<RtorrentSpeedSample> history =
        ref.watch(rtorrentSpeedHistoryProvider(instance));

    Future<void> pickLimit(String title, int current, bool down) async {
      final int? bytes = await showRtorrentSpeedDialog(
        context,
        title: title,
        currentBytesPerSec: current,
      );
      if (bytes == null) return;
      run(
        (RtorrentApi api) =>
            down ? api.setDownLimit(bytes) : api.setUpLimit(bytes),
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: _SpeedTile(
              label: 'Download',
              icon: Icons.south,
              rate: g.downRate,
              limit: g.downLimit,
              series: <int>[for (final RtorrentSpeedSample s in history) s.down],
              background: scheme.primaryContainer,
              foreground: scheme.onPrimaryContainer,
              shape: const BorderRadius.horizontal(
                left: Radius.circular(24),
                right: Radius.circular(8),
              ),
              onTap: () => pickLimit('Download limit', g.downLimit, true),
            ),
          ),
          const SizedBox(width: Insets.xs),
          Expanded(
            child: _SpeedTile(
              label: 'Upload',
              icon: Icons.north,
              rate: g.upRate,
              limit: g.upLimit,
              series: <int>[for (final RtorrentSpeedSample s in history) s.up],
              background: scheme.tertiaryContainer,
              foreground: scheme.onTertiaryContainer,
              shape: const BorderRadius.horizontal(
                left: Radius.circular(8),
                right: Radius.circular(24),
              ),
              onTap: () => pickLimit('Upload limit', g.upLimit, false),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeedTile extends StatelessWidget {
  const _SpeedTile({
    required this.label,
    required this.icon,
    required this.rate,
    required this.limit,
    required this.series,
    required this.background,
    required this.foreground,
    required this.shape,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final int rate;
  final int limit;
  final List<int> series;
  final Color background;
  final Color foreground;
  final BorderRadius shape;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final (String value, String unit) = rtSplitRate(rate);
    final String limitText = limit > 0 ? 'Limit ${rtFmtLimit(limit)}' : '';
    return Semantics(
      button: true,
      label: '$label ${rtFmtRate(rate)}'
          '${limit > 0 ? ', limit ${rtFmtLimit(limit)}' : ''}',
      excludeSemantics: true,
      // Excluding the InkWell's semantics drops its tap too, so screen
      // readers get it from here.
      onTap: onTap,
      child: Material(
        color: background,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Insets.md,
              Insets.sm,
              Insets.md,
              Insets.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(icon, size: 14, color: foreground),
                    const SizedBox(width: Insets.xxs),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelMedium?.copyWith(color: foreground),
                      ),
                    ),
                  ],
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      children: <InlineSpan>[
                        TextSpan(
                          text: value,
                          style: text.headlineMedium?.copyWith(
                            color: foreground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (unit.isNotEmpty)
                          TextSpan(
                            text: ' ',
                            style: text.labelMedium,
                          ),
                        if (unit.isNotEmpty)
                          TextSpan(
                            text: unit,
                            style:
                                text.labelMedium?.copyWith(color: foreground),
                          ),
                      ],
                    ),
                    maxLines: 1,
                  ),
                ),
                const SizedBox(height: Insets.xxs),
                SizedBox(
                  height: 22,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _RateGraphPainter(series: series, color: foreground),
                  ),
                ),
                if (limitText.isNotEmpty) ...<Widget>[
                  const SizedBox(height: Insets.xxs),
                  Text(
                    limitText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelSmall
                        ?.copyWith(color: foreground.withValues(alpha: 0.8)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A line of recent rates across the full width. Missing early points take
/// the first real value, so the line spans the tile from the first poll and
/// moves as new polls arrive instead of growing from one edge.
class _RateGraphPainter extends CustomPainter {
  _RateGraphPainter({required this.series, required this.color});

  final List<int> series;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty || size.width <= 0) return;
    final List<int> points = <int>[
      for (int i = series.length; i < rtorrentSpeedHistoryLength; i++)
        series.first,
      ...series,
    ];
    final int peak = math.max(1, points.reduce(math.max));
    final double dx = size.width / (points.length - 1);
    const double stroke = 2.4;
    final double usable = size.height - stroke;
    final Path line = Path();
    for (int i = 0; i < points.length; i++) {
      final double x = i * dx;
      final double y = size.height - stroke / 2 - usable * points[i] / peak;
      i == 0 ? line.moveTo(x, y) : line.lineTo(x, y);
    }
    final Path fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.12));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_RateGraphPainter old) =>
      old.color != color || !identical(old.series, series);
}
