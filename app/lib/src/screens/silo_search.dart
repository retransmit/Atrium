import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:service_jellyfin/service_jellyfin.dart';
import 'package:service_silo/service_silo.dart';

/// What an on-server hit is, in the words the requestable section uses:
/// the kind label Silo's search puts over each library result. Episodes
/// name their series - [seriesName] carrying the resolved name when the
/// hit's own projection omitted it - and kinds outside the three ride
/// unlabeled rather than guessed at.
String? siloSearchHitLabel(JellyfinItem item, {String? seriesName}) {
  switch (item.type) {
    case 'Movie':
      return 'Movie';
    case 'Series':
      return 'Series';
    case 'Episode':
      final String? series = (seriesName == null || seriesName.isEmpty)
          ? item.seriesName
          : seriesName;
      return (series == null || series.isEmpty)
          ? 'Episode'
          : 'Episode of $series';
    default:
      return null;
  }
}

/// One library half: the jellycompat search hits, plus the series name of
/// every episode whose hit omits it. The search projection carries no
/// SeriesName - measured on Silo's compat surface, episodes come back
/// with neither SeriesName nor SeriesId - so each such episode costs one
/// item-detail fetch, the same backfill shape the recently-added row
/// uses. Fetches run in parallel, and a failure rides the bare "Episode"
/// label rather than blocking or blanking the page.
Future<(List<JellyfinItem>, Map<String, String>)> siloLibraryHalf(
  JellyfinClient client,
  String query,
) async {
  final List<JellyfinItem> hits = await client.searchItems(query);
  return (hits, await siloEpisodeSeriesNames(client, hits));
}

/// Episode id → series name, resolved from the item-detail endpoint for
/// every episode hit that arrived without one.
Future<Map<String, String>> siloEpisodeSeriesNames(
  JellyfinClient client,
  List<JellyfinItem> hits,
) async {
  final List<JellyfinItem> episodes = hits
      .where((JellyfinItem item) =>
          item.type == 'Episode' &&
          (item.seriesName == null || item.seriesName!.isEmpty))
      .toList();
  if (episodes.isEmpty) {
    return const <String, String>{};
  }
  final List<String?> names = await Future.wait(
    episodes.map((JellyfinItem episode) async {
      try {
        final JellyfinItem details = await client.getItemDetails(episode.id);
        final String? name = details.seriesName;
        return (name == null || name.isEmpty) ? null : name;
      } catch (_) {
        return null;
      }
    }),
  );
  return <String, String>{
    for (int i = 0; i < episodes.length; i++)
      if (names[i] != null) episodes[i].id: names[i]!,
  };
}

/// The library half, cached per instance and query. Watching the client
/// provider inside means the half re-runs the moment the client resolves;
/// the cache means a view-mode toggle or the requestable section settling
/// never re-searches or re-fetches episode names.
final siloLibraryHalfProvider = FutureProvider.family<
    (List<JellyfinItem>, Map<String, String>),
    (Instance, String)>((Ref ref, (Instance, String) args) async {
  final (Instance instance, String query) = args;
  final JellyfinClient? client =
      ref.watch(jellyfinClientProvider(instance)).value;
  if (client == null) {
    // The client has not resolved yet; the page gates on it and shows
    // its spinner, and watching it here re-runs this half when it lands.
    return (<JellyfinItem>[], const <String, String>{});
  }
  return siloLibraryHalf(client, query);
});

/// Silo's search: the library surface's results first, and below them
/// the titles the request flow can act on - Silo's own convention of an
/// "available to request" section at the bottom of a search. The app bar
/// carries a New request button that zaps to that section.
class SiloSearchDelegate extends JellyfinSearchDelegate {
  SiloSearchDelegate({required super.instance});

  final GlobalKey _requestableKey = GlobalKey();

  @override
  List<Widget>? buildActions(BuildContext context) {
    return <Widget>[
      if (query.trim().isNotEmpty)
        IconButton(
          icon: const Icon(Icons.add_circle_outline),
          tooltip: 'New request',
          onPressed: () {
            // The section may not exist yet - empty query, or results
            // still building. Zapping to nothing is a no-op; the section
            // appears as soon as there is a results page to scroll.
            final BuildContext? section = _requestableKey.currentContext;
            if (section != null) {
              Scrollable.ensureVisible(section, alignment: 0.0);
            }
          },
        ),
      ...?super.buildActions(context),
    ];
  }

  @override
  Widget buildResults(BuildContext context) => _results();

  @override
  Widget buildSuggestions(BuildContext context) {
    if (query.trim().isEmpty) {
      return const Center(child: Text('Search for movies or shows.'));
    }
    return _results();
  }

  Widget _results() => _SiloSearchResults(
        instance: instance,
        query: query,
        requestableKey: _requestableKey,
      );
}

/// The search page itself: two halves that search independently. The
/// library half queries the jellycompat surface the way the generic
/// delegate does - its cards and open-item routing shared, not
/// duplicated - and resolves the series of every episode hit that
/// arrived without one; the request half asks Silo's native catalog
/// what it can act on. One half failing is not the other's problem, and
/// "no results" shows only when both halves come up empty.
class _SiloSearchResults extends ConsumerWidget {
  const _SiloSearchResults({
    required this.instance,
    required this.query,
    required this.requestableKey,
  });

  final Instance instance;
  final String query;
  final GlobalKey requestableKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String q = query.trim();
    if (q.isEmpty) {
      return const Center(child: Text('Search for movies or shows.'));
    }
    final JellyfinClient? client =
        ref.watch(jellyfinClientProvider(instance)).value;
    if (client == null) {
      return const Center(child: ExpressiveProgressIndicator());
    }
    final AsyncValue<(List<JellyfinItem>, Map<String, String>)> libraryHalf =
        ref.watch(siloLibraryHalfProvider((instance, q)));
    final AsyncValue<SiloRequestSearchPage> requestSearch =
        ref.watch(siloRequestSearchProvider((instance, q)));
    final List<JellyfinItem> library =
        libraryHalf.value?.$1 ?? <JellyfinItem>[];
    final Map<String, String> episodeSeries =
        libraryHalf.value?.$2 ?? const <String, String>{};
    final bool libraryPending = libraryHalf.isLoading;
    final bool libraryFailed = libraryHalf.hasError;
    final List<SiloRequestMediaResult> requestable = requestSearch
            .value?.results
            .where((SiloRequestMediaResult r) => r.requestable)
            .toList() ??
        const <SiloRequestMediaResult>[];
    final bool sectionPending = requestSearch.isLoading;
    final bool sectionFailed = requestSearch.hasError;

    if (!libraryPending &&
        !libraryFailed &&
        library.isEmpty &&
        !sectionPending &&
        !sectionFailed &&
        requestable.isEmpty) {
      return const EmptyView(
        icon: Icons.search_off,
        title: 'No results',
        message: 'No items found matching your search.',
      );
    }

    final JellyfinViewMode viewMode =
        ref.watch(jellyfinViewModeProvider(instance));
    return SingleChildScrollView(
      padding: Insets.page,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (libraryPending)
            const Padding(
              padding: EdgeInsets.all(Insets.lg),
              child: Center(child: ExpressiveProgressIndicator()),
            ),
          if (libraryFailed)
            Padding(
              padding: const EdgeInsets.all(Insets.md),
              child: Text(
                'Library search failed: ${libraryHalf.error}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (!libraryPending && !libraryFailed && library.isNotEmpty)
            if (viewMode == JellyfinViewMode.list)
              Column(
                children: <Widget>[
                  for (final JellyfinItem item in library)
                    JellyfinBannerCard(
                      instance: instance,
                      item: item,
                      imageUrl: client.imageUrl(item),
                      backdropUrl: client.bannerOrPosterUrl(item),
                      label: siloSearchHitLabel(
                        item,
                        seriesName: episodeSeries[item.id],
                      ),
                      onTap: () => openJellyfinSearchItem(
                        context,
                        instance,
                        client,
                        item,
                      ),
                    ),
                ],
              )
            else
              MasonryGridView.extent(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                maxCrossAxisExtent: 140.0,
                crossAxisSpacing: Insets.md,
                mainAxisSpacing: Insets.md,
                itemCount: library.length,
                itemBuilder: (BuildContext context, int index) {
                  final JellyfinItem item = library[index];
                  return JellyfinPosterCard(
                    instance: instance,
                    item: item,
                    imageUrl: client.imageUrl(item),
                    label: siloSearchHitLabel(
                      item,
                      seriesName: episodeSeries[item.id],
                    ),
                    onTap: () => openJellyfinSearchItem(
                      context,
                      instance,
                      client,
                      item,
                    ),
                  );
                },
              ),
          _sectionHeader(context),
          ..._sectionContent(
              context, ref, requestable, sectionPending, sectionFailed),
        ],
      ),
    );
  }

  Widget _sectionHeader(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      key: requestableKey,
      padding: const EdgeInsets.fromLTRB(0, Insets.lg, 0, Insets.sm),
      child: Text(
        'Available to request',
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  List<Widget> _sectionContent(
    BuildContext context,
    WidgetRef ref,
    List<SiloRequestMediaResult> requestable,
    bool pending,
    bool failed,
  ) {
    if (pending) {
      return <Widget>[
        const Padding(
          padding: EdgeInsets.all(Insets.md),
          child: Center(child: ExpressiveProgressIndicator()),
        ),
      ];
    }
    if (failed) {
      return <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Insets.sm),
          child: Text(
            'Could not load requestable titles.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        TextButton(
          onPressed: () => ref.invalidate(
            siloRequestSearchProvider((instance, query.trim())),
          ),
          child: const Text('Retry'),
        ),
      ];
    }
    if (requestable.isEmpty) {
      return <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Insets.sm),
          child: Text(
            'Nothing available to request for this search.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
      ];
    }
    return <Widget>[
      for (final SiloRequestMediaResult result in requestable)
        Padding(
          padding: const EdgeInsets.only(bottom: Insets.sm),
          child: _RequestableRow(
            result: result,
            onTap: () => _request(context, ref, result),
          ),
        ),
    ];
  }

  Future<void> _request(
    BuildContext context,
    WidgetRef ref,
    SiloRequestMediaResult result,
  ) async {
    final bool? requested = await showModalBottomSheet<bool>(
      context: context,
      builder: (BuildContext sheetContext) =>
          _RequestSheet(instance: instance, result: result),
    );
    if (requested == true && context.mounted) {
      // The server's verdict on the title just changed; the section
      // re-asks, and the title drops out of it when the request sticks.
      ref.invalidate(siloRequestSearchProvider((instance, query.trim())));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Requested ${result.title}')),
      );
    }
  }
}

/// One requestable title as a row: its poster (or the format's icon when
/// the catalog carries no art), the title with its year, the format, and
/// the affordance that tapping asks.
class _RequestableRow extends StatelessWidget {
  const _RequestableRow({required this.result, required this.onTap});

  final SiloRequestMediaResult result;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final bool isMovie = result.mediaType == 'movie';
    final String title =
        result.year == null ? result.title : '${result.title} (${result.year})';
    final String? poster = siloPosterUrl(result.posterPath, size: 'w92');
    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  width: 40,
                  height: 60,
                  child: poster == null
                      ? _posterFallback(cs, isMovie)
                      : AtriumNetworkImage(
                          imageUrl: poster,
                          fit: BoxFit.cover,
                          memCacheWidth: 120,
                          errorWidget: (_, __, ___) =>
                              _posterFallback(cs, isMovie),
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title.isEmpty ? 'Untitled' : title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isMovie ? 'Movie' : 'Series',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.add_circle_outline, size: 20, color: cs.primary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _posterFallback(ColorScheme cs, bool isMovie) => ColoredBox(
        color: cs.surfaceContainerHighest,
        child: Center(
          child: Icon(
            isMovie ? Icons.movie_outlined : Icons.live_tv_outlined,
            size: 20,
            color: cs.onSurfaceVariant,
          ),
        ),
      );
}

/// Confirmation before the one action with real-world consequences: the
/// request joins Silo's queue and from there the download stack. A series
/// sends no season list - the server requests every aired season not yet
/// complete in the library, and the sheet says so plainly.
class _RequestSheet extends ConsumerStatefulWidget {
  const _RequestSheet({required this.instance, required this.result});

  final Instance instance;
  final SiloRequestMediaResult result;

  @override
  ConsumerState<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends ConsumerState<_RequestSheet> {
  bool _submitting = false;
  String? _error;

  Future<void> _submit() async {
    final NavigatorState navigator = Navigator.of(context);
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final SiloClient client = ref.read(siloClientProvider(widget.instance));
      await client.createRequest(
        mediaType: widget.result.mediaType,
        tmdbId: widget.result.tmdbId,
        title: widget.result.title,
        year: widget.result.year,
        posterPath: widget.result.posterPath,
      );
      if (mounted) {
        navigator.pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _describe(e);
          _submitting = false;
        });
      }
    }
  }

  /// The server's own words when it refuses - already requested, not
  /// allowed; anything else rides as it is.
  static String _describe(Object error) {
    if (error is DioException) {
      final Object? data = error.response?.data;
      if (data is Map) {
        final Object? detail = data['detail'] ?? data['title'];
        if (detail is String && detail.isNotEmpty) {
          return detail;
        }
      }
    }
    return '$error';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SiloRequestMediaResult result = widget.result;
    final bool isSeries = result.mediaType == 'series';
    final String title =
        result.year == null ? result.title : '${result.title} (${result.year})';
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: Insets.lg,
          right: Insets.lg,
          top: Insets.lg,
          bottom: MediaQuery.of(context).viewInsets.bottom + Insets.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Request',
              style: theme.textTheme.labelMedium,
            ),
            const SizedBox(height: Insets.sm),
            Text(
              title.isEmpty ? 'Untitled' : title,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              isSeries
                  ? 'Series - every aired season not yet in the library'
                  : 'Movie',
              style: theme.textTheme.bodySmall,
            ),
            if (result.overview != null &&
                result.overview!.isNotEmpty) ...<Widget>[
              const SizedBox(height: Insets.sm),
              Text(
                result.overview!,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (_error != null) ...<Widget>[
              const SizedBox(height: Insets.sm),
              Text(
                _error!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: Insets.lg),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child: Text(_submitting ? 'Requesting...' : 'Request'),
            ),
            TextButton(
              onPressed: _submitting ? null : () => Navigator.of(context).pop(),
              child: const Text('Not now'),
            ),
          ],
        ),
      ),
    );
  }
}
