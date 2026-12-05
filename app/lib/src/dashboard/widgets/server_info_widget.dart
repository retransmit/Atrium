import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:progress_indicator_m3e/progress_indicator_m3e.dart';
import 'package:service_glances/service_glances.dart';

import '../dashboard_widget_card.dart';
import '../dashboard_widget_kind.dart';

String _fmtBytes(num bytes) {
  if (bytes <= 0) {
    return '0 B';
  }
  const List<String> units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  double v = bytes.toDouble();
  int u = 0;
  while (v >= 1024 && u < units.length - 1) {
    v /= 1024;
    u++;
  }
  return '${v.toStringAsFixed(v >= 100 ? 0 : 1)} ${units[u]}';
}

/// Used of total in the total's unit: "9.8 / 16 GB".
String _fmtUsedOf(num used, num total) {
  if (total <= 0) {
    return _fmtBytes(used);
  }
  const List<String> units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  double t = total.toDouble();
  double u = used.toDouble();
  int i = 0;
  while (t >= 1024 && i < units.length - 1) {
    t /= 1024;
    u /= 1024;
    i++;
  }
  String num(double v) => v >= 10 ? v.round().toString() : v.toStringAsFixed(1);
  return '${num(u)} / ${num(t)} ${units[i]}';
}

/// Uptime as its largest unit: 12d, 5h or 40m.
String _shortUptime(GlancesUptime uptime) {
  if (uptime.days > 0) {
    return '${uptime.days}d';
  }
  if (uptime.hours > 0) {
    return '${uptime.hours}h';
  }
  return '${uptime.minutes}m';
}

/// Colour for a load: red from 90%, amber from 80%, otherwise the accent.
Color _loadColor(double percent, ThemeData theme) {
  final ColorScheme cs = theme.colorScheme;
  if (percent >= 90) {
    return cs.error;
  }
  if (percent >= 80) {
    return theme.brightness == Brightness.dark
        ? Colors.amber.shade300
        : Colors.orange.shade900;
  }
  return cs.primary;
}

const double _gap = 8;
const double _graphHeight = 40;

/// Live server vitals from Glances as tiles: CPU, memory, GPU when there is
/// one, network and the fullest drives, each with a graph of recent polls.
/// One block of tiles per Glances server.
class DashboardServerInfoWidget extends ConsumerWidget {
  const DashboardServerInfoWidget({required this.instances, super.key});

  final List<Instance> instances;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final List<({Instance instance, GlancesStats stats})> servers =
        <({Instance instance, GlancesStats stats})>[];
    bool anyLoading = false;
    bool anyError = false;

    final Set<String> seenIds = <String>{};
    final Set<String> seenEndpoints = <String>{};
    for (final Instance i in instances) {
      if (!seenIds.add(i.id)) continue;
      final String endpoint =
          i.localUrl.isNotEmpty ? i.localUrl : i.externalUrl;
      if (endpoint.isNotEmpty && !seenEndpoints.add(endpoint)) continue;

      final AsyncValue<GlancesStats> stats = ref.watch(glancesStatsProvider(i));
      anyLoading |= stats.isLoading && !stats.hasValue;
      anyError |= stats.hasError;
      final GlancesStats? value = stats.value;
      if (value != null) {
        servers.add((instance: i, stats: value));
      }
    }

    Widget body;
    if (servers.isEmpty && anyLoading) {
      body = const Center(
        child: Padding(
          padding: EdgeInsets.all(Insets.sm),
          child: SizedBox(
            width: 22,
            height: 22,
            child: ExpressiveProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    } else if (servers.isEmpty && anyError) {
      body = DashboardErrorRow(
        onRetry: () {
          for (final Instance i in instances) {
            ref.invalidate(glancesStatsProvider(i));
          }
        },
      );
    } else if (servers.isEmpty) {
      body = const DashboardIdleRow(text: 'No Glances stats available');
    } else {
      final bool showName = servers.length > 1;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int j = 0; j < servers.length; j++) ...<Widget>[
            if (j > 0) const SizedBox(height: Insets.md),
            _ServerTiles(
              instance: servers[j].instance,
              stats: servers[j].stats,
              showName: showName,
              onOpen: () => _open(context, servers[j].instance),
            ),
          ],
        ],
      );
    }

    final bool single = servers.length == 1;
    return DashboardWidgetCard(
      kind: DashboardWidgetKind.serverInfo,
      accent: theme.colorScheme.primary,
      trailing: single
          ? DashboardPill(
              icon: Icons.schedule_rounded,
              label: 'up ${_shortUptime(servers.single.stats.uptime)}',
              color: theme.colorScheme.primary,
            )
          : null,
      onTap: single ? () => _open(context, servers.single.instance) : null,
      child: body,
    );
  }

  void _open(BuildContext context, Instance instance) {
    context.go(AtriumRoutes.servicePath(instance.kind.name, instance.id));
  }
}

/// Builds a tile; [paired] says it shares a row, so its graph stretches to
/// match its neighbour's height.
typedef _TileBuilder = Widget Function(bool paired);

class _ServerTiles extends ConsumerWidget {
  const _ServerTiles({
    required this.instance,
    required this.stats,
    required this.showName,
    required this.onOpen,
  });

  final Instance instance;
  final GlancesStats stats;
  final bool showName;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final List<GlancesSample> history =
        ref.watch(glancesHistoryProvider(instance));
    final Set<String> pinned =
        ref.watch(glancesPinnedNetworkProvider(instance));
    final GlancesGpu? gpu = stats.gpus.isNotEmpty ? stats.gpus.first : null;
    final GlancesNetPick? net = pickNetwork(stats.network, pinned);
    final List<GlancesDisk> disks = realDisks(stats.disks);

    final List<_TileBuilder> tiles = <_TileBuilder>[
      (bool paired) => _GraphTile(
            label: 'CPU',
            detail: stats.cpu.packageTemp > 0
                ? '${stats.cpu.packageTemp.round()}°C'
                : '${stats.cpu.logicalCores} cores',
            value: '${stats.cpu.totalUsage.round()}',
            unit: '%',
            series: <double>[for (final GlancesSample s in history) s.cpu],
            color: _loadColor(stats.cpu.totalUsage, theme),
            paired: paired,
          ),
      (bool paired) => _GraphTile(
            label: 'Memory',
            detail: _fmtUsedOf(stats.memory.used, stats.memory.total),
            value: '${stats.memory.percentage.round()}',
            unit: '%',
            series: <double>[for (final GlancesSample s in history) s.memory],
            color: _loadColor(stats.memory.percentage, theme),
            paired: paired,
          ),
      if (gpu != null)
        (bool paired) => _GraphTile(
              label: 'GPU',
              detail: gpu.temp > 0
                  ? '${gpu.temp.round()}°C'
                  : 'mem ${gpu.mem.round()}%',
              value: '${gpu.proc.round()}',
              unit: '%',
              series: heldSeries(<double?>[
                for (final GlancesSample s in history) s.gpu,
              ]),
              color: _loadColor(gpu.proc, theme),
              paired: paired,
            ),
      if (net != null)
        (bool paired) => _NetworkTile(
              net: net,
              rx: <double>[
                for (final GlancesSample s in history) (s.rx ?? 0).toDouble(),
              ],
              tx: <double>[
                for (final GlancesSample s in history) (s.tx ?? 0).toDouble(),
              ],
              paired: paired,
            ),
      if (disks.isNotEmpty)
        (bool paired) => _StorageTile(disks: disks, paired: paired),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (showName)
          InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 0, Insets.sm),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      instance.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    'up ${_shortUptime(stats.uptime)}',
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
                ],
              ),
            ),
          ),
        for (int i = 0; i < tiles.length; i += 2) ...<Widget>[
          if (i > 0) const SizedBox(height: _gap),
          if (i + 1 < tiles.length)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(child: tiles[i](true)),
                  const SizedBox(width: _gap),
                  Expanded(child: tiles[i + 1](true)),
                ],
              ),
            )
          else
            tiles[i](false),
        ],
      ],
    );
  }
}

/// The tile surface: a label and a detail on top, [body] under them, and
/// [graph] running edge to edge along the bottom.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.detail,
    required this.body,
    required this.paired,
    this.detailIcon,
    this.graph,
  });

  final String label;
  final String detail;
  final IconData? detailIcon;
  final Widget body;
  final bool paired;
  final Widget? graph;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final TextStyle? labelStyle = theme.textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.w700,
      color: cs.onSurfaceVariant,
    );
    final TextStyle? detailStyle =
        theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant);

    final Widget? g = graph;
    Widget? bottom;
    if (g != null) {
      bottom = paired
          ? Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _graphHeight),
                child: g,
              ),
            )
          : SizedBox(height: _graphHeight, child: g);
    } else if (paired) {
      bottom = const Spacer();
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.fromLTRB(12, 12, 12, g == null ? 12 : 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(label, style: labelStyle),
                    const SizedBox(width: Insets.sm),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          if (detailIcon != null)
                            Icon(
                              detailIcon,
                              size: 12,
                              color: cs.onSurfaceVariant,
                            ),
                          Flexible(
                            child: Text(
                              detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: detailStyle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                body,
              ],
            ),
          ),
          if (bottom != null) bottom,
        ],
      ),
    );
  }
}

/// A big number with its unit set smaller beside it.
class _BigValue extends StatelessWidget {
  const _BigValue({required this.value, required this.unit, this.icon});

  final String value;
  final String unit;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    // Large text shrinks to fit rather than losing its unit.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null)
            Icon(icon, size: 20, color: theme.colorScheme.primary),
          _text(theme),
        ],
      ),
    );
  }

  Widget _text(ThemeData theme) {
    return Text.rich(
      TextSpan(
        text: value,
        style: theme.textTheme.headlineSmall
            ?.copyWith(fontWeight: FontWeight.w700),
        children: <InlineSpan>[
          TextSpan(
            text: ' $unit',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      maxLines: 1,
    );
  }
}

class _GraphTile extends StatelessWidget {
  const _GraphTile({
    required this.label,
    required this.detail,
    required this.value,
    required this.unit,
    required this.series,
    required this.color,
    required this.paired,
  });

  final String label;
  final String detail;
  final String value;
  final String unit;
  final List<double> series;
  final Color color;
  final bool paired;

  @override
  Widget build(BuildContext context) {
    return _Tile(
      label: label,
      detail: detail,
      paired: paired,
      body: _BigValue(value: value, unit: unit),
      graph: CustomPaint(
        painter: _GraphPainter(main: series, max: 100, mainColor: color),
      ),
    );
  }
}

class _NetworkTile extends StatelessWidget {
  const _NetworkTile({
    required this.net,
    required this.rx,
    required this.tx,
    required this.paired,
  });

  final GlancesNetPick net;
  final List<double> rx;
  final List<double> tx;
  final bool paired;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final ({String value, String unit}) down = formatRate(net.rx);
    final ({String value, String unit}) up = formatRate(net.tx);
    double max = 1;
    for (final double v in <double>[...rx, ...tx]) {
      if (v > max) max = v;
    }
    return _Tile(
      label: 'Network',
      detail: '${up.value} ${up.unit}',
      detailIcon: Icons.north_rounded,
      paired: paired,
      body: _BigValue(
        value: down.value,
        unit: down.unit,
        icon: Icons.south_rounded,
      ),
      graph: CustomPaint(
        painter: _GraphPainter(
          main: rx,
          second: tx,
          max: max * 1.15,
          mainColor: cs.primary,
          secondColor: cs.tertiary,
        ),
      ),
    );
  }
}

class _StorageTile extends StatelessWidget {
  const _StorageTile({required this.disks, required this.paired});

  /// Real drives, fullest first.
  final List<GlancesDisk> disks;
  final bool paired;

  static const int _shown = 3;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final TextStyle? nameStyle = theme.textTheme.bodySmall;
    final TextStyle? figureStyle =
        theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant);
    final int extra = disks.length - _shown;
    return _Tile(
      label: 'Storage',
      detail: '',
      paired: paired,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final GlancesDisk d in disks.take(_shown))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          paired ? diskLabel(d.path) : d.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: nameStyle,
                        ),
                      ),
                      const SizedBox(width: Insets.sm),
                      Text(
                        paired
                            ? '${d.percentage.round()}%'
                            : '${_fmtBytes(d.total - d.used)} free · '
                                '${d.percentage.round()}%',
                        style: figureStyle,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  LinearProgressIndicatorM3E(
                    size: LinearProgressM3ESize.s,
                    shape: ProgressM3EShape.flat,
                    value: (d.percentage / 100).clamp(0.0, 1.0),
                    activeColor: _loadColor(d.percentage, theme),
                    trackColor: cs.surfaceContainerHighest,
                  ),
                ],
              ),
            ),
          if (extra > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('+$extra more', style: figureStyle),
            ),
        ],
      ),
    );
  }
}

/// Recent polls as a filled line across the whole width, newest at the right
/// edge, with an optional second line on the same scale. Until there are
/// enough polls to fill it, the oldest one is held flat back to the left
/// edge, so the line is there from the first poll and moves as values do.
class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required this.main,
    required this.max,
    required this.mainColor,
    this.second,
    this.secondColor,
  });

  final List<double> main;
  final List<double>? second;
  final double max;
  final Color mainColor;
  final Color? secondColor;

  static const double _top = 4;
  static const double _bottom = 2;

  double _step(Size size) => size.width / (glancesHistoryLength - 1);

  /// [values] padded on the left with its first value to the full length.
  static List<double> _padded(List<double> values) {
    if (values.length >= glancesHistoryLength) {
      return values;
    }
    return <double>[
      ...List<double>.filled(
        glancesHistoryLength - values.length,
        values.first,
      ),
      ...values,
    ];
  }

  Path _line(List<double> raw, Size size) {
    final List<double> values = _padded(raw);
    final double step = _step(size);
    final double usable = size.height - _top - _bottom;
    final Path path = Path();
    for (int i = 0; i < values.length; i++) {
      final double x = size.width - (values.length - 1 - i) * step;
      final double y = size.height -
          _bottom -
          (values[i] / max).clamp(0.0, 1.0) * usable;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (main.isEmpty || size.isEmpty) {
      return;
    }
    final Path line = _line(main, size);
    final Path fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = mainColor.withValues(alpha: 0.22));
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = mainColor,
    );
    final List<double>? other = second;
    final Color? otherColor = secondColor;
    if (other != null && other.isNotEmpty && otherColor != null) {
      canvas.drawPath(
        _line(other, size),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = otherColor,
      );
    }
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.main != main ||
      old.second != second ||
      old.max != max ||
      old.mainColor != mainColor ||
      old.secondColor != secondColor;
}
