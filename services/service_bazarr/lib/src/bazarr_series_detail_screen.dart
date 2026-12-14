import 'dart:async';

import 'package:core_models/core_models.dart';
import 'package:core_subtitles/core_subtitles.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bazarr_api.dart';
import 'bazarr_detail_parts.dart';
import 'bazarr_providers.dart';
import 'models/bazarr_models.dart';
import 'subtitles/bazarr_subtitle_mapping.dart';
import 'subtitles/bazarr_subtitle_providers.dart';
import 'subtitles/subtitle_ui_text.dart';
import 'subtitles/ui/episode_subtitles_sheet.dart';

/// Bazarr's page for a series, in the layout of Sonarr's series page: the
/// fanart and poster, overview, what else Bazarr knows about the series, and
/// the episode list with each episode's subtitle chips. Tapping an episode
/// opens its subtitles sheet (search, manual search, upload, sync, timing,
/// translate, clean up, delete).
class BazarrSeriesDetailScreen extends ConsumerStatefulWidget {
  const BazarrSeriesDetailScreen({
    required this.instance,
    required this.series,
    super.key,
  });

  final Instance instance;

  /// The series as the list had it; the page then loads it fresh.
  final BazarrSeries series;

  @override
  ConsumerState<BazarrSeriesDetailScreen> createState() =>
      _BazarrSeriesDetailScreenState();
}

class _BazarrSeriesDetailScreenState
    extends ConsumerState<BazarrSeriesDetailScreen> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final BazarrItemKey key = (widget.instance, widget.series.sonarrSeriesId);
    final BazarrEpisodesArgs args =
        (instance: widget.instance, seriesId: widget.series.sonarrSeriesId);
    final BazarrSeries series =
        ref.watch(bazarrSeriesItemProvider(key)).value ?? widget.series;
    final AsyncValue<List<BazarrEpisode>> episodes =
        ref.watch(bazarrEpisodesProvider(args));
    final BazarrApi? api = ref.watch(bazarrApiProvider(widget.instance)).value;
    final int missing = series.episodeMissingCount;
    final String? overview = series.overview;
    final String? seriesType = series.seriesType;
    final bool? ended = series.ended;
    final List<Widget> details = bazarrDetailRows(
      audio: series.audioLanguage,
      tags: series.tags,
      path: series.path,
      imdbId: series.imdbId,
      tvdbId: series.tvdbId,
      lastAired: series.lastAired,
    );

    return MediaDetailScaffold(
      controller: _controller,
      title: series.title,
      backdropUrl: api?.imageUrl(series.fanart, width: 1080),
      onRefresh: () async {
        ref.invalidate(bazarrSeriesItemProvider(key));
        ref.invalidate(bazarrEpisodesProvider(args));
        await ref.read(bazarrEpisodesProvider(args).future);
      },
      children: <Widget>[
        MediaHeroCard(
          poster: MediaPoster(
            imageUrl: api?.imageUrl(series.poster, width: 500),
            fallbackIcon: Icons.live_tv,
          ),
          title: series.title,
          chips: <Widget>[
            if (series.year != null) MediaMetaChip(label: '${series.year}'),
            if (seriesType != null && seriesType.isNotEmpty)
              MediaMetaChip(
                label: seriesType[0].toUpperCase() + seriesType.substring(1),
              ),
            if (ended != null)
              MediaMetaChip(label: ended ? 'Ended' : 'Continuing'),
            MediaMetaChip(
              label: '${series.episodeFileCount} '
                  'file${series.episodeFileCount == 1 ? '' : 's'}',
            ),
            MediaMetaChip(
              label: series.monitored ? 'Monitored' : 'Unmonitored',
            ),
          ],
          status: BazarrSubtitleStatusPill(
            missing: missing,
            missingLabel: '$missing episode${missing == 1 ? '' : 's'} missing',
          ),
        ),
        if (overview != null && overview.isNotEmpty) ...<Widget>[
          const SizedBox(height: Insets.lg),
          OverviewBox(overview: overview),
        ],
        if (details.isNotEmpty) ...<Widget>[
          const SizedBox(height: Insets.lg),
          MediaInfoCard(title: 'Details', rows: details),
        ],
        const SizedBox(height: Insets.xl),
        Text(
          'Episodes',
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: Insets.md),
        ...switch (episodes) {
          AsyncValue<List<BazarrEpisode>>(
            value: final List<BazarrEpisode> eps?,
          ) =>
            eps.isEmpty
                ? <Widget>[
                    const EmptyView(
                      icon: Icons.subtitles_outlined,
                      title: 'No episodes',
                      message: 'This series has no episode files in Bazarr.',
                    ),
                  ]
                : <Widget>[
                    for (final BazarrEpisode e in eps)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Insets.sm),
                        child: _EpisodeCard(
                          instance: widget.instance,
                          series: series,
                          episode: e,
                        ),
                      ),
                  ],
          AsyncValue<List<BazarrEpisode>>(:final Object error?) => <Widget>[
              ErrorView(
                title: "Couldn't load episodes",
                message: '$error',
                onRetry: () => ref.invalidate(bazarrEpisodesProvider(args)),
              ),
            ],
          _ => const <Widget>[
              Padding(
                padding: EdgeInsets.symmetric(vertical: Insets.xl),
                child: Center(child: ExpressiveProgressIndicator()),
              ),
            ],
        },
      ],
    );
  }
}

class _EpisodeCard extends StatelessWidget {
  const _EpisodeCard({
    required this.instance,
    required this.series,
    required this.episode,
  });

  final Instance instance;
  final BazarrSeries series;
  final BazarrEpisode episode;

  String get _code => episodeCode(episode.season, episode.episode);

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final List<SubtitleChip> chips = buildSubtitleChips(episode.subtitleRows());
    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => unawaited(
          showEpisodeSubtitlesSheet(
            context,
            bazarr: instance,
            seriesId: episode.sonarrSeriesId,
            episodeId: episode.sonarrEpisodeId,
            seriesTitle: series.title,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Insets.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '$_code · ${episode.title}',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: Insets.sm),
              if (chips.isEmpty)
                Text(
                  'No subtitles tracked',
                  style:
                      theme.textTheme.labelSmall?.copyWith(color: cs.outline),
                )
              else
                Padding(
                  // Room for the corner badges.
                  padding: const EdgeInsets.only(top: Insets.xs),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: Insets.sm,
                    children: <Widget>[
                      for (final SubtitleChip c in chips)
                        SubtitleTrackChip.fromChip(
                          c,
                          size: TagSize.sm,
                          ringColor: cs.surfaceContainerHigh,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
