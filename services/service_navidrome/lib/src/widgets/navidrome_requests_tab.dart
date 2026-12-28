import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../aurral_api.dart';
import '../aurral_providers.dart';
import '../models/aurral_models.dart';

/// The Requests tab: Aurral's download/request queue and the artists the user
/// follows (monitors).
///
/// Only instances that carry an Aurral API key show this tab — [NavidromeHome]
/// gates it on `aurralRequestsConfiguredProvider` — so a plain Navidrome server
/// never reaches the private API from here. The queue and artist list ride the
/// instance's shared dio with the key attached per request (see [AurralClient]);
/// a queue row hands off to the Aurral web UI in the external browser. Held
/// ("Needs review") jobs link out to Aurral's review pane — an admin has to
/// hear the track before deciding, and it is not on the server yet — and
/// search covers artists, albums and tracks: a track or album that is not
/// in the library can be requested from its row, and an artist hands off
/// to Aurral's own artist page.
class NavidromeRequestsTab extends ConsumerStatefulWidget {
  const NavidromeRequestsTab({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  ConsumerState<NavidromeRequestsTab> createState() =>
      _NavidromeRequestsTabState();
}

class _NavidromeRequestsTabState extends ConsumerState<NavidromeRequestsTab> {
  /// The active queue filter chip. Empty string is the unfiltered queue.
  String _selectedFilter = '';

  /// The submitted search query. Empty means the tab shows the queue; a
  /// non-empty value switches it to search results.
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  /// Jump anchors for the search results' sections: the quick-nav chips
  /// scroll the results list to these headers.
  final GlobalKey _artistsSectionKey = GlobalKey();
  final GlobalKey _albumsSectionKey = GlobalKey();
  final GlobalKey _tracksSectionKey = GlobalKey();

  /// The track ids with a request in flight, plus the ids already requested
  /// this session so the Add button can show it landed. The pending state is
  /// a set, not one shared slot: a second Add while the first is up keeps
  /// both rows' spinners instead of stealing the first row's.
  final Set<String> _pendingTrackIds = <String>{};
  final Set<String> _requestedTrackIds = <String>{};

  /// The album ids with a request in flight, plus the ids already requested
  /// this session so the Add button can show it landed.
  final Set<String> _pendingAlbumIds = <String>{};
  final Set<String> _requestedAlbumIds = <String>{};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Hands a queue row off to the Aurral web UI in the external browser.
  ///
  /// The row's server-relative [AurralRequestItem.href] resolves against the
  /// instance's external URL (the one an off-LAN browser can reach) when set.
  Future<void> _openInWeb(AurralRequestItem item) async {
    final AurralClient client =
        await ref.read(aurralClientProvider(widget.instance).future);
    if (!mounted) return;
    final String? url = client.webUrl(item.href);
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This item has no web link.')),
      );
      return;
    }
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Opens Aurral's review pane — the Activity page filtered to held tracks —
  /// in the external browser.
  ///
  /// A held track is not on the server yet, so the row links to the review
  /// pane rather than to the (nonexistent) track. Aurral's review pane does
  /// not yet accept a specific track in the URL — the per-track filter rides
  /// on in-app navigation state — so this opens the pane and the admin finds
  /// the track there. Forwarding one specific job needs a deep-link change
  /// on the Aurral side.
  Future<void> _openReviewPane() async {
    final AurralClient client =
        await ref.read(aurralClientProvider(widget.instance).future);
    if (!mounted) return;
    final String? url = client.webUrl('/activity/review');
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This instance has no web link.')),
      );
      return;
    }
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Hands an artist search result off to Aurral's own artist page in the
  /// external browser - the destination Aurral's search opens for an
  /// artist, and where following one happens.
  Future<void> _openArtistInWeb(AurralSearchArtist artist) async {
    final AurralClient client =
        await ref.read(aurralClientProvider(widget.instance).future);
    if (!mounted) return;
    final String? url = client.webUrl('/artist/${artist.id}');
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This instance has no web link.')),
      );
      return;
    }
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;

    // A submitted search query replaces the queue with results.
    if (_searchQuery.isNotEmpty) {
      return _buildSearchMode(theme, cs);
    }

    final AsyncValue<AurralQueuePage> queueAsync = ref.watch(
      aurralQueueProvider((widget.instance, _selectedFilter)),
    );
    final AsyncValue<List<AurralArtist>> artistsAsync = ref.watch(
      aurralFollowedArtistsProvider(widget.instance),
    );

    return EasyRefresh(
      onRefresh: () async {
        ref.invalidate(aurralQueueProvider);
        ref.invalidate(aurralFollowedArtistsProvider);
      },
      child: queueAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object err, _) =>
            _buildError(theme, cs, _queueErrorReason(err)),
        data: (AurralQueuePage page) =>
            _buildContent(theme, cs, page, artistsAsync),
      ),
    );
  }

  Widget _buildContent(
    ThemeData theme,
    ColorScheme cs,
    AurralQueuePage page,
    AsyncValue<List<AurralArtist>> artistsAsync,
  ) {
    return ListView(
      padding: EdgeInsets.zero,
      children: <Widget>[
        _buildSearchBar(theme, cs),
        _buildChipRow(theme, cs, page),
        _buildSectionHeader(theme, 'Request queue'),
        if (page.items.isEmpty)
          _buildEmpty(
            theme,
            cs,
            'The queue is empty. Nothing is downloading or waiting.',
          )
        else
          ...page.items.map(
            (AurralRequestItem item) => _buildQueueRow(theme, cs, item),
          ),
        const SizedBox(height: Insets.lg),
        _buildArtistsSection(theme, cs, artistsAsync),
        // Bottom clearance for the navigation bar.
        const SizedBox(height: 80),
      ],
    );
  }

  /// The "All" chip plus the server-provided filter chips (searching,
  /// downloading, queued), each carrying its live count.
  Widget _buildChipRow(ThemeData theme, ColorScheme cs, AurralQueuePage page) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.md,
        Insets.sm,
        Insets.md,
        Insets.xs,
      ),
      child: Wrap(
        spacing: Insets.sm,
        runSpacing: Insets.xs,
        children: <Widget>[
          FilterChip(
            label: const Text('All'),
            selected: _selectedFilter.isEmpty,
            onSelected: (_) => setState(() => _selectedFilter = ''),
          ),
          for (final AurralQueueFilter filter in page.filters)
            FilterChip(
              label: Text('${filter.label} (${filter.count})'),
              selected: _selectedFilter == filter.id,
              onSelected: (_) => setState(() => _selectedFilter = filter.id),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(ThemeData theme, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.lg,
        Insets.md,
        Insets.lg,
        Insets.xs,
      ),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _buildQueueRow(
    ThemeData theme,
    ColorScheme cs,
    AurralRequestItem item,
  ) {
    final bool canOpen = item.href != null && item.href!.isNotEmpty;
    final String primary = item.title.isNotEmpty
        ? item.title
        : (item.albumName.isNotEmpty ? item.albumName : item.artistName);
    final Color statusColor = _statusColor(cs, item.status);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: item.isHeld
              ? _openReviewPane
              : (canOpen ? () => _openInWeb(item) : null),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Insets.sm,
              vertical: 10,
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: statusColor.withValues(alpha: 0.15),
                  ),
                  child: Icon(
                    _statusIcon(item.status),
                    size: 20,
                    color: statusColor,
                  ),
                ),
                const SizedBox(width: Insets.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        primary.isEmpty ? 'Untitled' : primary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (item.subtitle.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (item.statusLabel.isNotEmpty) ...<Widget>[
                  const SizedBox(width: Insets.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      item.statusLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                if (item.isHeld || canOpen) ...<Widget>[
                  const SizedBox(width: Insets.sm),
                  Icon(
                    Icons.open_in_new_rounded,
                    size: 16,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildArtistsSection(
    ThemeData theme,
    ColorScheme cs,
    AsyncValue<List<AurralArtist>> artistsAsync,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _buildSectionHeader(theme, 'Followed artists'),
        artistsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(Insets.lg),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (Object err, _) => _buildInlineError(
            theme,
            cs,
            'Could not load followed artists.',
          ),
          data: (List<AurralArtist> artists) {
            if (artists.isEmpty) {
              return _buildEmpty(
                theme,
                cs,
                'Not following any artists. Aurral will not fetch new '
                'releases for you.',
              );
            }
            return Column(
              children: artists
                  .map((AurralArtist a) => _buildArtistRow(theme, cs, a))
                  .toList(),
            );
          },
        ),
      ],
    );
  }

  /// A followed-artist row. Display-only: the Aurral artist id does not
  /// reliably map to a Navidrome artist id, so there is no in-app destination
  /// to push yet.
  Widget _buildArtistRow(ThemeData theme, ColorScheme cs, AurralArtist artist) {
    final String monitorMode = artist.monitorMode ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 2),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Insets.sm,
          vertical: 8,
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: cs.primaryContainer,
              ),
              child: Icon(
                Icons.person_rounded,
                size: 24,
                color: cs.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: Insets.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    artist.artistName.isEmpty
                        ? 'Unknown artist'
                        : artist.artistName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${artist.albumCount} ${artist.albumCount == 1 ? 'album' : 'albums'}'
                    ' · ${artist.trackCount} ${artist.trackCount == 1 ? 'track' : 'tracks'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (monitorMode.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: cs.secondaryContainer.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  monitorMode,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty(ThemeData theme, ColorScheme cs, String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.lg,
        vertical: Insets.lg,
      ),
      child: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style:
              theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
      ),
    );
  }

  Widget _buildError(ThemeData theme, ColorScheme cs, String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Insets.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.error_outline, size: 40, color: cs.error),
            const SizedBox(height: Insets.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: Insets.md),
            FilledButton.tonalIcon(
              onPressed: () => ref.invalidate(aurralQueueProvider),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInlineError(ThemeData theme, ColorScheme cs, String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.lg,
        vertical: Insets.md,
      ),
      child: Text(
        message,
        style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
      ),
    );
  }

  Color _statusColor(ColorScheme cs, String status) {
    switch (status) {
      case 'blocked':
        return Colors.orange;
      case 'downloading':
        return cs.primary;
      case 'searching':
        return cs.tertiary;
      case 'queued':
        return cs.secondary;
      default:
        return cs.onSurfaceVariant;
    }
  }

  IconData _statusIcon(String status) {
    switch (status) {
      case 'blocked':
        return Icons.fact_check_rounded;
      case 'downloading':
        return Icons.download_rounded;
      case 'searching':
        return Icons.search_rounded;
      case 'queued':
        return Icons.schedule_rounded;
      default:
        return Icons.queue_music_rounded;
    }
  }

  /// A short, human reason for a failed queue load. Never surfaces the raw
  /// exception text.
  static String _queueErrorReason(Object error) {
    final String text = error.toString().toLowerCase();
    if (text.contains('is not an aurral api response')) {
      return 'Aurral answered with something that is not its API. Check the instance URL.';
    }
    if (text.contains('401') || text.contains('unauthorized')) {
      return 'Aurral rejected the API key. Check it in the instance settings.';
    }
    if (text.contains('403') || text.contains('forbidden')) {
      return 'This API key is not allowed to read the request queue.';
    }
    return 'Could not load the Aurral request queue.';
  }

  /// The search field at the top of the Requests tab. Submitting a query
  /// switches the tab to search results; clearing it returns to the queue.
  Widget _buildSearchBar(ThemeData theme, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.md,
        Insets.sm,
        Insets.md,
        Insets.xs,
      ),
      child: TextField(
        controller: _searchController,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search Aurral for artists, albums, and tracks',
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: _searchQuery.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  tooltip: 'Clear search',
                  onPressed: _clearSearch,
                ),
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: Insets.md,
            vertical: 10,
          ),
        ),
        onSubmitted: _submitSearch,
      ),
    );
  }

  void _submitSearch(String value) {
    final String query = value.trim();
    // A resubmitted query refetches instead of showing the cached answer —
    // the error view's "Try again" would otherwise be a lie: the family
    // entry (instance, query) is already cached, error and all.
    ref.invalidate(aurralSearchProvider((widget.instance, query)));
    setState(() {
      _searchQuery = query;
      _searchController.text = query;
      _searchController.selection = TextSelection.fromPosition(
        TextPosition(offset: query.length),
      );
    });
  }

  void _clearSearch() {
    setState(() {
      _searchQuery = '';
      _searchController.clear();
    });
  }

  /// Search results: matching artists, albums and tracks, under quick-nav
  /// chips that zap the list to each section's header. Albums and tracks
  /// that are not already in the library can be requested; artists hand
  /// off to Aurral's own artist page.
  Widget _buildSearchMode(ThemeData theme, ColorScheme cs) {
    final AsyncValue<AurralSearchResponse> searchAsync = ref.watch(
      aurralSearchProvider((widget.instance, _searchQuery)),
    );
    final AurralSearchResponse? response = searchAsync.value;
    return Column(
      children: <Widget>[
        _buildSearchBar(theme, cs),
        if (response != null) _buildSectionChips(theme, cs, response),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: <Widget>[
              searchAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(Insets.lg),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (Object err, _) =>
                    _buildInlineError(theme, cs, _searchErrorReason(err)),
                data: (AurralSearchResponse response) {
                  if (response.artists.isEmpty &&
                      response.albums.isEmpty &&
                      response.tracks.isEmpty) {
                    return _buildEmpty(
                      theme,
                      cs,
                      'No results for "$_searchQuery".',
                    );
                  }
                  return Column(
                    children: <Widget>[
                      if (response.artists.isNotEmpty) ...<Widget>[
                        KeyedSubtree(
                          key: _artistsSectionKey,
                          child: _buildSectionHeader(theme, 'Artists'),
                        ),
                        ...response.artists.map(
                          (AurralSearchArtist a) =>
                              _buildArtistResultRow(theme, cs, a),
                        ),
                      ],
                      if (response.albums.isNotEmpty) ...<Widget>[
                        KeyedSubtree(
                          key: _albumsSectionKey,
                          child: _buildSectionHeader(theme, 'Albums'),
                        ),
                        ...response.albums.map(
                          (AurralSearchAlbum a) =>
                              _buildAlbumResultRow(theme, cs, a),
                        ),
                      ],
                      if (response.tracks.isNotEmpty) ...<Widget>[
                        KeyedSubtree(
                          key: _tracksSectionKey,
                          child: _buildSectionHeader(theme, 'Tracks'),
                        ),
                        ...response.tracks.map(
                          (AurralSearchTrack t) =>
                              _buildSearchResultRow(theme, cs, t),
                        ),
                      ],
                    ],
                  );
                },
              ),
              // Bottom clearance for the navigation bar.
              const SizedBox(height: 80),
            ],
          ),
        ),
      ],
    );
  }

  /// Quick navigation: one chip per section the results actually answer,
  /// each zapping the results list to that section's header. The chips sit
  /// pinned above the list, so a jump never strands them out of reach.
  Widget _buildSectionChips(
    ThemeData theme,
    ColorScheme cs,
    AurralSearchResponse response,
  ) {
    final List<Widget> chips = <Widget>[
      if (response.artists.isNotEmpty)
        _sectionJumpChip(
          theme,
          'Artists (${response.artists.length})',
          Icons.person_rounded,
          cs,
          _artistsSectionKey,
        ),
      if (response.albums.isNotEmpty)
        _sectionJumpChip(
          theme,
          'Albums (${response.albums.length})',
          Icons.album_rounded,
          cs,
          _albumsSectionKey,
        ),
      if (response.tracks.isNotEmpty)
        _sectionJumpChip(
          theme,
          'Tracks (${response.tracks.length})',
          Icons.music_note_rounded,
          cs,
          _tracksSectionKey,
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.md,
        Insets.xs,
        Insets.md,
        Insets.sm,
      ),
      child: Wrap(
        spacing: Insets.sm,
        runSpacing: Insets.xs,
        children: chips,
      ),
    );
  }

  Widget _sectionJumpChip(
    ThemeData theme,
    String label,
    IconData icon,
    ColorScheme cs,
    GlobalKey target,
  ) {
    return ActionChip(
      avatar: Icon(icon, size: 16, color: cs.onSurfaceVariant),
      label: Text(label, style: theme.textTheme.labelMedium),
      onPressed: () => _jumpToSection(target),
    );
  }

  /// Scrolls the results list until the section's header sits at the top
  /// of the viewport. The header's key is only mounted while its section
  /// has results, and the chip that jumps to it only exists then too.
  void _jumpToSection(GlobalKey target) {
    final BuildContext? context = target.currentContext;
    if (context == null) return;
    Scrollable.ensureVisible(
      context,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  /// One search result row: the track, whether it is already in the library,
  /// and an Add button to request it as a new download when it is not.
  Widget _buildSearchResultRow(
    ThemeData theme,
    ColorScheme cs,
    AurralSearchTrack track,
  ) {
    final bool requested = _requestedTrackIds.contains(track.id);
    final bool busy = _pendingTrackIds.contains(track.id);
    final String subtitle = <String>[
      if (track.artistName.isNotEmpty) track.artistName,
      if (track.albumTitle != null && track.albumTitle!.isNotEmpty)
        track.albumTitle!,
    ].join(' \u00b7 ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 2),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Insets.sm,
          vertical: 8,
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
              ),
              child: Icon(
                Icons.music_note_rounded,
                size: 20,
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: Insets.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    track.title.isEmpty ? 'Untitled' : track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: Insets.sm),
            if (track.inLibrary)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'In library',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else if (track.isRequestable)
              busy
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: requested ? null : () => _requestTrack(track),
                      icon: Icon(
                        requested ? Icons.check_rounded : Icons.add_rounded,
                        size: 18,
                      ),
                      label: Text(requested ? 'Added' : 'Add'),
                    ),
          ],
        ),
      ),
    );
  }

  /// One artist search result: the discovery end of the search. The row
  /// names the artist and says whether the library already holds them;
  /// tapping hands off to Aurral's own artist page when the artist carries
  /// a MusicBrainz id - following an artist happens on Aurral's side, the
  /// same place Aurral's search sends you.
  Widget _buildArtistResultRow(
    ThemeData theme,
    ColorScheme cs,
    AurralSearchArtist artist,
  ) {
    final String subtitle = artist.disambiguation?.trim() ?? '';
    final Widget content = Row(
      children: <Widget>[
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
          ),
          child: Icon(
            Icons.person_rounded,
            size: 20,
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: Insets.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                artist.name.isEmpty ? 'Unknown artist' : artist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle.isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: Insets.sm),
        if (artist.inLibrary)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'In library',
              style: theme.textTheme.labelSmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (artist.canOpenWeb) ...<Widget>[
          const SizedBox(width: Insets.sm),
          Icon(
            Icons.open_in_new_rounded,
            size: 16,
            color: cs.onSurfaceVariant.withValues(alpha: 0.4),
          ),
        ],
      ],
    );
    if (!artist.canOpenWeb) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 2),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Insets.sm,
            vertical: 8,
          ),
          child: content,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openArtistInWeb(artist),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Insets.sm,
              vertical: 8,
            ),
            child: content,
          ),
        ),
      ),
    );
  }

  /// One album search result row: the album, whether it is already in the
  /// library, and an Add button to request it as a whole when it is not.
  Widget _buildAlbumResultRow(
    ThemeData theme,
    ColorScheme cs,
    AurralSearchAlbum album,
  ) {
    final bool requested = _requestedAlbumIds.contains(album.id);
    final bool busy = _pendingAlbumIds.contains(album.id);
    final String subtitle = <String>[
      if (album.artistName.isNotEmpty) album.artistName,
      if (album.releaseDate != null && album.releaseDate!.isNotEmpty)
        album.releaseDate!,
    ].join(' \u00b7 ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 2),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Insets.sm,
          vertical: 8,
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
              ),
              child: Icon(
                Icons.album_rounded,
                size: 20,
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: Insets.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    album.title.isEmpty ? 'Untitled' : album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: Insets.sm),
            if (album.inLibrary)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'In library',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else if (album.isRequestable)
              busy
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: requested ? null : () => _requestAlbum(album),
                      icon: Icon(
                        requested ? Icons.check_rounded : Icons.add_rounded,
                        size: 18,
                      ),
                      label: Text(requested ? 'Added' : 'Add'),
                    ),
          ],
        ),
      ),
    );
  }

  /// Requests a track that is not in the library as a new Aurral download.
  Future<void> _requestTrack(AurralSearchTrack track) async {
    // A request for this row is already up: ignore the tap instead of
    // double-submitting it.
    if (_pendingTrackIds.contains(track.id)) return;
    setState(() => _pendingTrackIds.add(track.id));
    try {
      final AurralClient client =
          await ref.read(aurralClientProvider(widget.instance).future);
      final AurralTrackRequestResult result = await client.requestTrack(track);
      if (!mounted) return;
      setState(() => _requestedTrackIds.add(track.id));
      // The request may have landed a job — drop the cached queue so the
      // queue view refetches instead of showing the pre-request state.
      ref.invalidate(aurralQueueProvider);
      final String message;
      if (result.alreadyOwned) {
        message = 'That track is already in your library.';
      } else if (result.reused) {
        message = 'That track is already on its way.';
      } else {
        message = 'Requested — Aurral will download it.';
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_requestErrorReason(error))),
      );
    } finally {
      if (mounted) setState(() => _pendingTrackIds.remove(track.id));
    }
  }

  /// A short, human reason for a failed search. Never surfaces raw text.
  static String _searchErrorReason(Object error) {
    final String text = error.toString().toLowerCase();
    if (text.contains('is not an aurral api response')) {
      return 'Aurral answered with something that is not its API. Check the instance URL.';
    }
    if (text.contains('401') || text.contains('unauthorized')) {
      return 'Aurral rejected the API key. Check it in the instance settings.';
    }
    if (text.contains('403') || text.contains('forbidden')) {
      return 'This API key is not allowed to search Aurral.';
    }
    return 'Could not run that search. Try again.';
  }

  /// A short, human reason for a failed track request.
  static String _requestErrorReason(Object error) {
    final String text = error.toString().toLowerCase();
    if (text.contains('is not an aurral api response')) {
      return 'Aurral answered with something that is not its API. Check the instance URL.';
    }
    if (text.contains('401') || text.contains('unauthorized')) {
      return 'Aurral rejected the API key. Check it in the instance settings.';
    }
    if (text.contains('403') || text.contains('forbidden')) {
      return 'This API key is not allowed to request downloads.';
    }
    return 'Could not request that track. Try again.';
  }

  /// Requests a whole album that is not in the library as a new Aurral
  /// download (one job per track Aurral sets out to fetch).
  Future<void> _requestAlbum(AurralSearchAlbum album) async {
    // A request for this row is already up: ignore the tap instead of
    // double-submitting it.
    if (_pendingAlbumIds.contains(album.id)) return;
    setState(() => _pendingAlbumIds.add(album.id));
    try {
      final AurralClient client =
          await ref.read(aurralClientProvider(widget.instance).future);
      final AurralAlbumRequestResult result = await client.requestAlbum(album);
      if (!mounted) return;
      setState(() => _requestedAlbumIds.add(album.id));
      // The request may have landed jobs — drop the cached queue so the
      // queue view refetches instead of showing the pre-request state.
      ref.invalidate(aurralQueueProvider);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(albumRequestMessage(result))));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_albumRequestErrorReason(error))),
      );
    } finally {
      if (mounted) setState(() => _pendingAlbumIds.remove(album.id));
    }
  }

  /// A short, human reason for a failed album request.
  static String _albumRequestErrorReason(Object error) {
    final String text = error.toString().toLowerCase();
    if (text.contains('is not an aurral api response')) {
      return 'Aurral answered with something that is not its API. Check the instance URL.';
    }
    if (text.contains('401') || text.contains('unauthorized')) {
      return 'Aurral rejected the API key. Check it in the instance settings.';
    }
    if (text.contains('403') || text.contains('forbidden')) {
      return 'This API key is not allowed to request downloads.';
    }
    return 'Could not request that album. Try again.';
  }
}

/// The snackbar message for an album request result: how many track jobs
/// Aurral set out to fetch, or why nothing was queued. The count is
/// interpolated as an expression — a bare `$result.jobCount` prints the
/// result object followed by a literal ".jobCount".
String albumRequestMessage(AurralAlbumRequestResult result) {
  if (!result.queued) return 'That album is already available.';
  final String unit = result.jobCount == 1 ? 'track' : 'tracks';
  if (result.jobCount > 0) {
    return 'Requested \u2014 Aurral will download ${result.jobCount} $unit.';
  }
  return 'Requested \u2014 Aurral is on it.';
}
