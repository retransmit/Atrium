import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:service_digarr/service_digarr.dart';

import '../dashboard_widget_card.dart';
import '../dashboard_widget_kind.dart';

/// Compact dashboard widget for Digarr: how many recommendations wait for a
/// decision, per instance.
class DashboardDigarrWidget extends StatelessWidget {
  const DashboardDigarrWidget({required this.instances, super.key});

  final List<Instance> instances;

  @override
  Widget build(BuildContext context) => DashboardWidgetCard(
        kind: DashboardWidgetKind.digarr,
        accent: ServiceVisuals.accent(ServiceKind.digarr),
        onTap: instances.length == 1
            ? () => _open(context, instances.first)
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (int index = 0; index < instances.length; index++) ...<Widget>[
              if (index > 0) const Divider(height: Insets.lg),
              _DigarrInstanceBlock(
                instance: instances[index],
                showName: instances.length > 1,
                onTap: instances.length > 1
                    ? () => _open(context, instances[index])
                    : null,
              ),
            ],
          ],
        ),
      );

  void _open(BuildContext context, Instance instance) {
    context.go(AtriumRoutes.servicePath(instance.kind.name, instance.id));
  }
}

class _DigarrInstanceBlock extends ConsumerWidget {
  const _DigarrInstanceBlock({
    required this.instance,
    required this.showName,
    required this.onTap,
  });

  final Instance instance;
  final bool showName;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;

    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showName) ...<Widget>[
          Text(
            instance.name,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: Insets.xs),
        ],
        ref.watch(digarrPendingCountProvider(instance)).when(
              skipLoadingOnReload: true,
              skipLoadingOnRefresh: true,
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: Insets.sm),
                child: SizedBox(
                  height: 20,
                  width: 20,
                  child: ExpressiveProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (Object error, _) => DashboardErrorRow(
                message: error is DigarrException ? error.message : null,
                onRetry: () =>
                    ref.invalidate(digarrPendingCountProvider(instance)),
              ),
              data: (int count) => count == 0
                  ? const DashboardIdleRow(text: 'Nothing to review')
                  : Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          TextSpan(
                            text: '$count',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: cs.onSurface,
                            ),
                          ),
                          TextSpan(
                            text: count == 1
                                ? ' recommendation to review'
                                : ' recommendations to review',
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
            ),
      ],
    );

    if (onTap == null) return content;
    return InkWell(onTap: onTap, borderRadius: Radii.card, child: content);
  }
}
