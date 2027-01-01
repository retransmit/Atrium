import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../digarr_providers.dart';
import '../models/digarr_models.dart';

/// Whether a discovery scan is running, and the button that starts one.
class DigarrScanCard extends ConsumerWidget {
  const DigarrScanCard({
    required this.instance,
    required this.starting,
    required this.onStart,
    super.key,
  });

  final Instance instance;

  /// Whether the request to start a scan is still on its way.
  final bool starting;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AsyncValue<DigarrScanStatus> value =
        ref.watch(digarrScanStatusProvider(instance));
    final DigarrScanStatus? scan = value.hasError ? null : value.value;
    final bool active = scan?.active ?? false;

    final (String title, String? detail) = switch (scan) {
      null when value.hasError => ('Scan status unavailable', null),
      null => ('Checking for a scan...', null),
      DigarrScanStatus(running: true) => (
          'Scan running',
          scan.message ?? scan.stage,
        ),
      DigarrScanStatus(queued: true) => (
          'Scan queued',
          'Number ${scan.queuePosition} in line',
        ),
      _ => ('No scan running', 'A scan looks for new music to recommend.'),
    };

    // Beside large text the button would leave the title no room.
    final bool largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    final Widget button = FilledButton.tonal(
      onPressed: starting ? null : onStart,
      child: const Text('Start scan'),
    );

    return Container(
      padding: const EdgeInsets.all(Insets.lg),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox.square(
                dimension: 28,
                child: active
                    ? const ExpressiveProgressIndicator(strokeWidth: 2)
                    : Icon(Icons.radar_rounded, color: cs.onSurfaceVariant),
              ),
              const SizedBox(width: Insets.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (detail != null)
                      Text(
                        detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              if (!active && !largeText) ...<Widget>[
                const SizedBox(width: Insets.sm),
                button,
              ],
            ],
          ),
          if (!active && largeText) ...<Widget>[
            const SizedBox(height: Insets.md),
            button,
          ],
        ],
      ),
    );
  }
}
