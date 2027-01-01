import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

import '../models/digarr_models.dart';

/// One recommendation: artwork, name, score and genres, with approve and
/// reject underneath.
class DigarrRecommendationCard extends StatelessWidget {
  const DigarrRecommendationCard({
    required this.item,
    required this.onApprove,
    required this.onReject,
    this.busy = false,
    this.failure,
    this.refusal,
    super.key,
  });

  final DigarrRecommendation item;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  /// Whether a decision is on its way; both buttons are off until then.
  final bool busy;

  /// Why the last approval failed.
  final String? failure;

  /// Why Digarr turned the last decision down. The item is still pending.
  final String? refusal;

  static const double _artSize = 88;
  static const int _maxGenres = 4;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final String? problem = refusal ?? failure;
    return Container(
      padding: const EdgeInsets.all(Insets.md),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.md),
                child: SizedBox.square(
                  dimension: _artSize,
                  child: _artwork(context),
                ),
              ),
              const SizedBox(width: Insets.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      item.isAlbum ? 'Album by ${item.artistName}' : 'Artist',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: Insets.sm),
                    Wrap(
                      spacing: 6,
                      runSpacing: Insets.xs,
                      children: <Widget>[
                        _Pill(
                          label: '${item.scorePercent}% match',
                          background: cs.primaryContainer,
                          foreground: cs.onPrimaryContainer,
                        ),
                        for (final String genre in item.genres.take(_maxGenres))
                          _Pill(
                            label: genre,
                            background: cs.surfaceContainerHighest,
                            foreground: cs.onSurfaceVariant,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (problem != null) ...<Widget>[
            const SizedBox(height: Insets.sm),
            Text(
              problem,
              style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
            ),
          ],
          const SizedBox(height: Insets.sm),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: busy ? null : onApprove,
                  icon: busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: ExpressiveProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          failure == null ? Icons.check : Icons.refresh,
                          size: 18,
                        ),
                  label: Text(failure == null ? 'Approve' : 'Try again'),
                ),
              ),
              const SizedBox(width: Insets.sm),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : onReject,
                  icon: const Icon(Icons.close, size: 18),
                  label: const Text('Reject'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _artwork(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Widget fallback = ColoredBox(
      color: cs.surfaceContainerHighest,
      child: Icon(
        item.isAlbum ? Icons.album_outlined : Icons.person_outline,
        size: 36,
        color: cs.onSurfaceVariant,
      ),
    );
    final String? url = item.imageUrl;
    if (url == null) return fallback;
    return AtriumNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      memCacheWidth:
          (_artSize * MediaQuery.devicePixelRatioOf(context)).round(),
      placeholder: (_, _) => fallback,
      errorWidget: (_, _, _) => fallback,
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(fontWeight: FontWeight.w600, color: foreground),
        ),
      );
}
