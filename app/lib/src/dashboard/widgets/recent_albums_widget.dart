import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:service_navidrome/service_navidrome.dart';

import '../dashboard_widget_card.dart';
import '../dashboard_widget_kind.dart';

class _AlbumItem {
  const _AlbumItem({
    required this.instance,
    required this.album,
    this.coverUrl,
  });

  final Instance instance;
  final NavidromeAlbum album;
  final String? coverUrl;
}

/// The most recently added albums across every configured Navidrome
/// instance, merged and shown as a horizontally scrollable row of covers.
///
/// Ordering is pinned server-side: the Subsonic album summary carries no
/// added-at timestamp, so the widget displays the server's `newest` order
/// as-is instead of re-sorting client-side. `newest` is library recency —
/// on Aurral the `recent` type answers from play stats instead, which is a
/// different question than "what did I add lately".
class DashboardRecentAlbumsWidget extends ConsumerStatefulWidget {
  const DashboardRecentAlbumsWidget({required this.instances, super.key});

  final List<Instance> instances;

  @override
  ConsumerState<DashboardRecentAlbumsWidget> createState() =>
      _DashboardRecentAlbumsWidgetState();
}

class _DashboardRecentAlbumsWidgetState
    extends ConsumerState<DashboardRecentAlbumsWidget> {
  final ScrollController _scrollController = ScrollController();
  bool _needsReset = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<_AlbumItem> items = <_AlbumItem>[];
    bool anyLoading = false;
    bool anyError = false;

    for (final Instance i in widget.instances) {
      final AsyncValue<List<NavidromeAlbum>> albums =
          ref.watch(navidromeAlbumsProvider((i, 'newest')));
      final NavidromeClient? client =
          ref.watch(navidromeClientProvider(i)).value;
      anyLoading |= albums.isLoading && !albums.hasValue;
      anyError |= albums.hasError;
      for (final NavidromeAlbum a in albums.value ?? const <NavidromeAlbum>[]) {
        items.add(
          _AlbumItem(
            instance: i,
            album: a,
            coverUrl: client?.getCoverArtUrl(a.coverArt, size: 300),
          ),
        );
      }
    }

    // Arm the reset only while the row is still empty: a later instance
    // finishing must not yank a populated, scrolled row back to the start.
    if (anyLoading && items.isEmpty) {
      _needsReset = true;
    }

    // Allocate the visible slots across instances instead of taking the
    // first fifteen of the concatenated lists: a full first instance must
    // not starve the rest, and each server keeps its own newest-first
    // order.
    final Map<String, List<_AlbumItem>> perInstance =
        <String, List<_AlbumItem>>{};
    for (final _AlbumItem item in items) {
      perInstance.putIfAbsent(item.instance.id, () => <_AlbumItem>[]).add(item);
    }
    final List<List<_AlbumItem>> groups = perInstance.values.toList();
    final List<_AlbumItem> top = <_AlbumItem>[];
    for (int round = 0; top.length < 15; round++) {
      bool anyRemaining = false;
      for (final List<_AlbumItem> group in groups) {
        if (round < group.length) {
          top.add(group[round]);
          anyRemaining = true;
          if (top.length == 15) break;
        }
      }
      if (!anyRemaining) break;
    }

    Widget body;
    if (items.isEmpty && anyLoading) {
      body = const Center(
        child: Padding(
          padding: EdgeInsets.all(Insets.sm),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    } else if (items.isEmpty && anyError) {
      body = DashboardErrorRow(
        onRetry: () {
          for (final Instance i in widget.instances) {
            ref.invalidate(navidromeAlbumsProvider((i, 'newest')));
          }
        },
      );
    } else if (items.isEmpty) {
      body = const DashboardIdleRow(text: 'No recent albums found');
    } else {
      if (_needsReset) {
        _needsReset = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients &&
              _scrollController.position.hasContentDimensions) {
            _scrollController.jumpTo(0.0);
          }
        });
      }
      // A failed instance beside a healthy one must not pass as silence:
      // keep the list visible, state the failure, and let Retry reload.
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (anyError)
            DashboardErrorRow(
              message: 'Some albums could not load',
              onRetry: () {
                for (final Instance i in widget.instances) {
                  ref.invalidate(navidromeAlbumsProvider((i, 'newest')));
                }
              },
            ),
          SizedBox(
            height: 184,
            child: ListView.separated(
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.zero,
              itemCount: top.length,
              separatorBuilder: (_, __) => const SizedBox(width: Insets.sm),
              itemBuilder: (BuildContext context, int index) =>
                  _AlbumTile(item: top[index]),
            ),
          ),
        ],
      );
    }

    return DashboardWidgetCard(
      kind: DashboardWidgetKind.recentAlbums,
      accent: ServiceVisuals.accent(ServiceKind.navidrome),
      child: body,
    );
  }
}

class _AlbumTile extends StatelessWidget {
  const _AlbumTile({required this.item});

  final _AlbumItem item;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final NavidromeAlbum album = item.album;
    final String? cover = item.coverUrl;
    // The board's video rows label each tile with its kind first (Movie,
    // Series); the album row carries the same label, then the artist and
    // year the album summary has.
    final String subtitle = <String>[
      'Album',
      album.artist,
      if (album.year != null) '${album.year}',
    ].where((String part) => part.isNotEmpty).join(' · ');

    return SizedBox(
      width: 104,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _openAlbum(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // Square, unlike the movie-poster ratio the board's other rows
            // carry: album art is square.
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 104,
                height: 104,
                child: (cover == null || cover.isEmpty)
                    ? _fallback(cs)
                    : AtriumNetworkImage(
                        imageUrl: cover,
                        fit: BoxFit.cover,
                        memCacheWidth: 220,
                        errorWidget: (_, __, ___) => _fallback(cs),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallback(ColorScheme cs) => Container(
        color: cs.surfaceContainerHighest,
        alignment: Alignment.center,
        child: Icon(
          Icons.album_outlined,
          size: 22,
          color: cs.onSurfaceVariant,
        ),
      );

  /// Opens the tapped album's own screen, falling back to the service when
  /// the item arrived without an identity so a tap always lands somewhere.
  void _openAlbum(BuildContext context) {
    if (item.album.id.isNotEmpty) {
      pushScreen<void>(
        context,
        NavidromeAlbumScreen(
          instance: item.instance,
          albumId: item.album.id,
          initialAlbum: item.album,
        ),
      );
      return;
    }
    context.go(
      AtriumRoutes.servicePath(item.instance.kind.name, item.instance.id),
    );
  }
}
