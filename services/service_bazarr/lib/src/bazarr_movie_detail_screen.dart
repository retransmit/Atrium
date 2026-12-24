import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bazarr_api.dart';
import 'bazarr_detail_parts.dart';
import 'bazarr_providers.dart';
import 'models/bazarr_models.dart';
import 'subtitles/bazarr_subtitle_mapping.dart';
import 'subtitles/bazarr_subtitle_params.dart';
import 'subtitles/bazarr_subtitle_providers.dart';
import 'subtitles/subtitle_actions.dart';
import 'subtitles/ui/subtitle_flows.dart';
import 'subtitles/ui/subtitles_block.dart';

/// Bazarr's page for a movie, in the layout of Radarr's movie page: the
/// fanart and poster, overview, the subtitles with their actions (search,
/// manual search, upload, sync, timing, translate, clean up, delete) and
/// language profile, and what else Bazarr knows about the movie. Watches
/// just this movie, so it refreshes in place after an action.
class BazarrMovieDetailScreen extends ConsumerWidget {
  const BazarrMovieDetailScreen({
    required this.instance,
    required this.radarrId,
    required this.title,
    super.key,
  });

  final Instance instance;
  final int radarrId;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BazarrItemKey key = (instance, radarrId);
    final AsyncValue<BazarrMovie?> movie =
        ref.watch(bazarrMovieItemProvider(key));
    final BazarrMovie? m = movie.value;
    if (m != null) {
      return _MovieBody(instance: instance, movie: m, title: title);
    }
    return Scaffold(
      appBar: AppBar(title: Text(title, overflow: TextOverflow.ellipsis)),
      body: AsyncValueView<BazarrMovie?>(
        value: movie,
        onRetry: () => ref.invalidate(bazarrMovieItemProvider(key)),
        data: (_) => const EmptyView(
          icon: Icons.movie_outlined,
          title: 'Movie not found',
          message: 'It may have been removed from Bazarr.',
        ),
      ),
    );
  }
}

class _MovieBody extends ConsumerStatefulWidget {
  const _MovieBody({
    required this.instance,
    required this.movie,
    required this.title,
  });

  final Instance instance;
  final BazarrMovie movie;

  /// The title it was opened with, for searches.
  final String title;

  @override
  ConsumerState<_MovieBody> createState() => _MovieBodyState();
}

class _MovieBodyState extends ConsumerState<_MovieBody> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final BazarrMovie m = widget.movie;
    final BazarrApi? api = ref.watch(bazarrApiProvider(widget.instance)).value;
    final String title = m.title.isEmpty ? widget.title : m.title;
    final int missing = m.missingSubtitles.length;
    final String? overview = m.overview;
    final List<Widget> details = bazarrDetailRows(
      audio: m.audioLanguage,
      tags: m.tags,
      path: m.path,
      sceneName: m.sceneName,
      imdbId: m.imdbId,
    );

    return MediaDetailScaffold(
      controller: _controller,
      title: title,
      backdropUrl: api?.imageUrl(m.fanart, width: 1080),
      onRefresh: () => ref.refresh(
        bazarrMovieItemProvider((widget.instance, m.radarrId)).future,
      ),
      children: <Widget>[
        MediaHeroCard(
          poster: MediaPoster(
            imageUrl: api?.imageUrl(m.poster, width: 500),
            fallbackIcon: Icons.movie_outlined,
          ),
          title: title,
          chips: <Widget>[
            if (m.year != null) MediaMetaChip(label: '${m.year}'),
            MediaMetaChip(label: m.monitored ? 'Monitored' : 'Unmonitored'),
          ],
          status: BazarrSubtitleStatusPill(
            missing: missing,
            missingLabel: '$missing missing',
          ),
        ),
        if (overview != null && overview.isNotEmpty) ...<Widget>[
          const SizedBox(height: Insets.lg),
          OverviewBox(overview: overview),
        ],
        const SizedBox(height: Insets.lg),
        Card(
          margin: EdgeInsets.zero,
          elevation: 0,
          color: theme.colorScheme.surfaceContainerHigh,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.lg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Insets.lg,
                  Insets.lg,
                  Insets.lg,
                  Insets.sm,
                ),
                child: Text(
                  'Subtitles',
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              BazarrSubtitlesBlock(
                bazarr: widget.instance,
                subject: SubtitleSubject(
                  target: MovieTarget(m.radarrId),
                  rows: m.subtitleRows(),
                  title: title,
                  searchTitle: widget.title,
                  profileId: m.profileId,
                  profileOwner: MovieProfileOwner(m.radarrId),
                ),
              ),
            ],
          ),
        ),
        if (details.isNotEmpty) ...<Widget>[
          const SizedBox(height: Insets.lg),
          MediaInfoCard(title: 'Details', rows: details),
        ],
      ],
    );
  }
}
