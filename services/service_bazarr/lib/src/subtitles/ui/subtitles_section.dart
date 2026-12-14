import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:progress_indicator_m3e/progress_indicator_m3e.dart';

// The pieces around a subtitles section on the Radarr and Sonarr pages:
// heading, loading, unreachable and not-listed states.

/// "Subtitles" with the serving Bazarr's name on the right, and a cloud-off
/// icon when Bazarr couldn't be reached but older data is shown. Styled like
/// the pages' other section titles: titleMedium bold, Insets.md below.
class SubtitlesSectionHeader extends StatelessWidget {
  const SubtitlesSectionHeader({
    required this.bazarrName,
    this.unreachable = false,
    super.key,
  });

  final String bazarrName;

  /// The latest refresh failed; the data shown is older.
  final bool unreachable;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Insets.md),
      child: Row(
        children: <Widget>[
          Text(
            'Subtitles',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(width: Insets.md),
          // Spacer plus a Flexible name would split the free space and leave
          // the name mid-row; this keeps it at the end.
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (unreachable)
                  Padding(
                    padding: const EdgeInsets.only(right: Insets.xs),
                    child: Tooltip(
                      message: "Couldn't reach $bazarrName.",
                      child: Icon(
                        Icons.cloud_off_outlined,
                        size: 16,
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  ),
                Flexible(
                  child: Semantics(
                    label: 'Subtitles come from $bazarrName',
                    excludeSemantics: true,
                    child: Text(
                      bazarrName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium
                          ?.copyWith(color: theme.colorScheme.outline),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The tonal box the section's states sit in. With [boxed] false only the
/// content, for a section whose card already draws the box.
class SubtitlesStateBox extends StatelessWidget {
  const SubtitlesStateBox({required this.child, this.boxed = true, super.key});

  final Widget child;
  final bool boxed;

  @override
  Widget build(BuildContext context) => !boxed
      ? child
      : Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: Insets.lg,
            vertical: Insets.md,
          ),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(Radii.lg),
          ),
          child: child,
        );
}

/// The app's loading indicator while Bazarr's data loads.
class SubtitlesLoading extends StatelessWidget {
  const SubtitlesLoading({this.boxed = true, super.key});

  final bool boxed;

  @override
  Widget build(BuildContext context) => SubtitlesStateBox(
        boxed: boxed,
        child: const Center(child: ExpressiveProgressIndicator()),
      );
}

/// "Couldn't reach {Bazarr}." with Retry, when its data never loaded.
class SubtitlesUnreachable extends StatelessWidget {
  const SubtitlesUnreachable({
    required this.bazarrName,
    required this.onRetry,
    this.boxed = true,
    super.key,
  });

  final String bazarrName;
  final VoidCallback onRetry;
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SubtitlesStateBox(
      boxed: boxed,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              "Couldn't reach $bazarrName.",
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

/// Bazarr hasn't synced this movie or series from Radarr/Sonarr yet.
class SubtitlesNotListed extends StatelessWidget {
  const SubtitlesNotListed({
    required this.bazarrName,
    this.series = false,
    this.boxed = true,
    super.key,
  });

  final String bazarrName;

  /// A series rather than a movie.
  final bool series;
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SubtitlesStateBox(
      boxed: boxed,
      child: Text(
        series
            ? "$bazarrName doesn't list this series yet. It picks up new "
                'Sonarr series on its next sync.'
            : "$bazarrName doesn't list this movie yet. It picks up new "
                'Radarr movies on its next sync.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// "Language profile" with the profile's name and a chevron; null
/// [profileName] reads "None".
class LanguageProfileRow extends StatelessWidget {
  const LanguageProfileRow({
    required this.profileName,
    this.onPressed,
    super.key,
  });

  final String? profileName;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Semantics(
      button: onPressed != null,
      label: 'Language profile: ${profileName ?? 'none'}',
      excludeSemantics: true,
      onTap: onPressed,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Insets.lg,
            vertical: Insets.md,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Language profile',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Text(profileName ?? 'None', style: theme.textTheme.bodySmall),
              if (onPressed != null)
                Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: theme.colorScheme.outline,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A subtitle coverage bar in the app's style: the flat M3E bar, primary
/// while incomplete and tertiary when complete, as Sonarr's season bars.
class SubtitleCoverageBar extends StatelessWidget {
  const SubtitleCoverageBar({required this.value, super.key});

  /// 0 to 1.
  final double value;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return LinearProgressIndicatorM3E(
      value: value,
      size: LinearProgressM3ESize.s,
      shape: ProgressM3EShape.flat,
      inset: 0,
      trackColor: scheme.surfaceContainerHighest,
      activeColor: value >= 1 ? scheme.tertiary : scheme.primary,
    );
  }
}
