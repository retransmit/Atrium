import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'silo_models.dart';
import 'silo_providers.dart';

/// Silo's own wording for the one state to show a user, approval first -
/// mirrored from the board's stripe so a request on this page reads the
/// same as the same request on the dashboard.
String _siloStatusLabel(SiloRequestItem r) {
  return switch (r.state) {
    'pending' => 'Needs approval',
    'approved' => 'Approved',
    'processing' => 'Processing',
    'partially_available' => 'Partial',
    'available' => 'Available',
    'declined' => 'Declined',
    'cancelled' => 'Cancelled',
    'failed' => 'Failed',
    _ => r.state,
  };
}

/// The board stripe's colour vocabulary, applied to Silo's states.
Color _siloStatusColor(ColorScheme cs, String state) {
  return switch (state) {
    'pending' => cs.primary,
    'approved' || 'processing' => cs.secondary,
    'partially_available' || 'available' => cs.tertiary,
    'failed' => cs.error,
    _ => cs.onSurfaceVariant,
  };
}

/// The Requests tab on a Silo instance's service page: the household's
/// whole request list, newest activity first. The in-service list keeps
/// the full queue - the board's stripe is the filtered view, this is not.
class SiloRequestsTab extends ConsumerWidget {
  const SiloRequestsTab({required this.instance, super.key});

  final Instance instance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The same gate the board's stripe uses: an instance missing its key
    // or native address has no request surface, and the tab says so
    // instead of erroring or spinning forever.
    if (!ref.watch(siloRequestsConfiguredProvider(instance))) {
      return const EmptyView(
        icon: Icons.playlist_add_check,
        title: 'No Request Surface',
        message:
            'This Silo instance needs an API key and an API address before requests can load.',
      );
    }
    final AsyncValue<SiloRequestPage> requests =
        ref.watch(siloRequestsProvider((instance, '')));
    return AsyncValueView<SiloRequestPage>(
      value: requests,
      onRetry: () => ref.invalidate(siloRequestsProvider((instance, ''))),
      data: (SiloRequestPage page) {
        if (page.items.isEmpty) {
          return const EmptyView(
            icon: Icons.playlist_add_check,
            title: 'No Requests',
            message: 'Nothing has been requested from this Silo yet.',
          );
        }
        final List<SiloRequestItem> items = <SiloRequestItem>[
          ...page.items,
        ]..sort(
            (SiloRequestItem a, SiloRequestItem b) =>
                (b.updatedAt ?? b.createdAt)
                    .compareTo(a.updatedAt ?? a.createdAt),
          );
        return ListView.separated(
          padding: const EdgeInsets.all(12),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (BuildContext context, int index) =>
              _RequestCard(request: items[index]),
        );
      },
    );
  }
}

/// One request as a row: its poster (or the format's icon when the
/// server carries no art), the title with its year, and the one state
/// to show a user beside any download progress the server reports.
class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.request});

  final SiloRequestItem request;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final bool isMovie = request.mediaType == 'movie';
    final String title = request.year == null
        ? request.title
        : '${request.title} (${request.year})';
    final String? poster = siloPosterUrl(request.posterPath, size: 'w92');
    final List<String> details = <String>[
      if (!isMovie && request.seasons.isNotEmpty)
        '${request.seasons.length} season${request.seasons.length == 1 ? '' : 's'}',
      if (request.downloadPercent != null) '${request.downloadPercent}%',
    ];
    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 46,
                height: 69,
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
                  Row(
                    children: <Widget>[
                      Text(
                        _siloStatusLabel(request),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _siloStatusColor(cs, request.state),
                        ),
                      ),
                      if (details.isNotEmpty)
                        Text(
                          ' · ${details.join(' · ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _posterFallback(ColorScheme cs, bool isMovie) => ColoredBox(
        color: cs.surfaceContainerHighest,
        child: Center(
          child: Icon(
            isMovie ? Icons.movie_outlined : Icons.live_tv_outlined,
            size: 22,
            color: cs.onSurfaceVariant,
          ),
        ),
      );
}
