import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:service_bookorbit/service_bookorbit.dart';

import '../dashboard_widget_card.dart';
import '../dashboard_widget_kind.dart';

/// One request on the widget, paired with the instance it came from and the
/// cover resolved for it.
class _Entry {
  const _Entry(this.instance, this.request, this.coverUrl);

  final Instance instance;
  final BookOrbitRequest request;
  final String? coverUrl;
}

/// The cover to show for one request, resolved the way BookOrbit's own web
/// client resolves it: the URL the submission carried, else the matched
/// book's medium-preferred thumbnail, else the book the request joins. Null
/// means "no cover exists" and the poster shows its format icon instead —
/// the honest answer.
String? _coverFor(BookOrbitRequest request, BookOrbitApi? api) {
  if (request.coverUrl.isNotEmpty) return request.coverUrl;
  if (api == null) return null;
  final int? bookId = request.matchedBookId ?? request.targetBookId;
  if (bookId == null) return null;
  final String medium = request.isAudiobook ? 'audio' : 'ebook';
  return api.thumbnailUrl(bookId, medium: medium);
}

/// When the request was filed. The schema stamps every row, but a malformed
/// one must not take the whole board down.
DateTime _filedAt(_Entry entry) =>
    entry.request.createdAt ?? entry.request.updatedAt ?? DateTime(1970);

/// When a download landed: the completion stamp where the server sends
/// one, falling back to the grab, the last update, then the filing time.
DateTime _landedAt(_Entry entry) =>
    entry.request.completedAt ??
    entry.request.grabbedAt ??
    entry.request.updatedAt ??
    _filedAt(entry);

String _relativeTime(DateTime at) {
  final Duration delta = DateTime.now().difference(at);
  if (delta.isNegative || delta.inMinutes < 1) return 'just now';
  if (delta.inHours < 1) return '${delta.inMinutes}m ago';
  if (delta.inDays < 1) return '${delta.inHours}h ago';
  if (delta.inDays < 30) return '${delta.inDays}d ago';
  final String month = at.month.toString().padLeft(2, '0');
  final String day = at.day.toString().padLeft(2, '0');
  return '${at.year}-$month-$day';
}

/// Recent book requests and recently landed downloads across every
/// BookOrbit instance, each a horizontally scrollable poster row in the
/// same shape as the other dashboard widgets: cover art when the server
/// has one, title and one line of context underneath.
class DashboardBookOrbitWidget extends ConsumerStatefulWidget {
  const DashboardBookOrbitWidget({required this.instances, super.key});

  final List<Instance> instances;

  @override
  ConsumerState<DashboardBookOrbitWidget> createState() =>
      _DashboardBookOrbitWidgetState();
}

class _DashboardBookOrbitWidgetState
    extends ConsumerState<DashboardBookOrbitWidget> {
  final ScrollController _requestsScroll = ScrollController();
  final ScrollController _downloadsScroll = ScrollController();
  bool _needsReset = false;

  @override
  void dispose() {
    _requestsScroll.dispose();
    _downloadsScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<_Entry> entries = <_Entry>[];
    final List<_Entry> landed = <_Entry>[];
    // Each collection reports its own state: one failing must not mask the
    // other's content, nor disguise its error as emptiness.
    bool requestsLoading = false;
    bool requestsError = false;
    bool downloadsLoading = false;
    bool downloadsError = false;
    // The first refusal each collection saw, for the error row's message:
    // a 403 names the missing permission, and the card should say so.
    Object? requestsErrorReason;
    Object? downloadsErrorReason;

    for (final Instance i in widget.instances) {
      // Watching the api keeps the artwork session registered and gives the
      // cover builder its base url; a null api means covers stay placeholders.
      final BookOrbitApi? api = ref.watch(bookorbitApiProvider(i)).value;
      final AsyncValue<BookOrbitRequestPage> page =
          ref.watch(bookorbitRecentActivityProvider(i));
      final AsyncValue<BookOrbitRequestPage> downloads =
          ref.watch(bookorbitRecentDownloadsProvider(i));
      // riverpod carries the prior value and the prior error onto a reload
      // state, so loading must count a retry that still holds both (the
      // spinner replaces the stale error row), and a reload of a collection
      // that settled empty must count too - the idle row claims a settled
      // state the reload has not reached. The error flag excludes
      // instances that are reloading.
      requestsLoading |= page.isLoading &&
          (!page.hasValue ||
              page.hasError ||
              (page.value?.items.isEmpty ?? true));
      if (page.hasError && !page.isLoading) {
        requestsError = true;
        requestsErrorReason ??= page.error;
      }
      downloadsLoading |= downloads.isLoading &&
          (!downloads.hasValue ||
              downloads.hasError ||
              (downloads.value?.items.isEmpty ?? true));
      if (downloads.hasError && !downloads.isLoading) {
        downloadsError = true;
        downloadsErrorReason ??= downloads.error;
      }
      for (final BookOrbitRequest r
          in page.value?.items ?? const <BookOrbitRequest>[]) {
        entries.add(_Entry(i, r, _coverFor(r, api)));
      }
      for (final BookOrbitRequest r
          in downloads.value?.items ?? const <BookOrbitRequest>[]) {
        landed.add(_Entry(i, r, _coverFor(r, api)));
      }
    }

    final List<_Entry> recent = <_Entry>[...entries]
      ..sort((_Entry a, _Entry b) => _filedAt(b).compareTo(_filedAt(a)));
    landed.sort((_Entry a, _Entry b) => _landedAt(b).compareTo(_landedAt(a)));
    final bool nothing = entries.isEmpty && landed.isEmpty;
    // Collapse to the single idle row only when BOTH collections settled
    // empty. A spinner or an error belongs to one collection, so whenever
    // either one is still loading or failed — even with both lists empty —
    // the per-collection column renders instead: one collection never
    // masks the other's state, and every retry stays targeted at the
    // collection that actually failed.
    final bool bothSettledEmpty = nothing &&
        !requestsLoading &&
        !downloadsLoading &&
        !requestsError &&
        !downloadsError;

    if (requestsLoading || downloadsLoading) {
      _needsReset = true;
    }

    Widget body;
    if (bothSettledEmpty) {
      body = const DashboardIdleRow(text: 'No book requests yet');
    } else {
      if (_needsReset) {
        _needsReset = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          for (final ScrollController c in <ScrollController>[
            _requestsScroll,
            _downloadsScroll,
          ]) {
            if (c.hasClients && c.position.hasContentDimensions) {
              c.jumpTo(0.0);
            }
          }
        });
      }
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _SectionLabel(text: 'Recent requests'),
          const SizedBox(height: Insets.sm),
          _CollectionState(
            loading: requestsLoading,
            error: requestsError,
            errorMessage: requestsErrorReason == null
                ? null
                : bookorbitErrorReason(requestsErrorReason),
            hasEntries: recent.isNotEmpty,
            onRetry: () {
              for (final Instance i in widget.instances) {
                ref.invalidate(bookorbitRecentActivityProvider(i));
              }
            },
            child: _PosterRow(
              entries: recent.take(15).toList(),
              controller: _requestsScroll,
              emptyText: 'No book requests yet',
              subtitleOf: (_Entry e) => bookorbitStatusLabel(e.request.status),
            ),
          ),
          const Divider(height: Insets.lg),
          const _SectionLabel(text: 'Recent downloads'),
          const SizedBox(height: Insets.sm),
          _CollectionState(
            loading: downloadsLoading,
            error: downloadsError,
            errorMessage: downloadsErrorReason == null
                ? null
                : bookorbitErrorReason(downloadsErrorReason),
            hasEntries: landed.isNotEmpty,
            onRetry: () {
              for (final Instance i in widget.instances) {
                ref.invalidate(bookorbitRecentDownloadsProvider(i));
              }
            },
            child: _PosterRow(
              entries: landed.take(15).toList(),
              controller: _downloadsScroll,
              emptyText: 'Nothing downloaded yet',
              subtitleOf: (_Entry e) => _relativeTime(_landedAt(e)),
            ),
          ),
        ],
      );
    }

    return DashboardWidgetCard(
      kind: DashboardWidgetKind.bookorbit,
      accent: ServiceVisuals.accent(ServiceKind.bookorbit),
      onTap: widget.instances.length == 1
          ? () => context.go(
                AtriumRoutes.servicePath(
                  widget.instances.first.kind.name,
                  widget.instances.first.id,
                ),
              )
          : null,
      child: body,
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Text(
      text,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: cs.onSurfaceVariant,
          ),
    );
  }
}

/// One collection's own loading and error state. The flags arrive per
/// instance and exclude reloading instances from the error (the loading
/// flag covers the retry), so a spinner and an error row can belong to
/// different instances of the same collection at once and render together:
/// posters fetched by a healthy sibling stay visible beside them, and the
/// retry stays scoped to this collection's providers.
class _CollectionState extends StatelessWidget {
  const _CollectionState({
    required this.loading,
    required this.error,
    this.errorMessage,
    required this.hasEntries,
    required this.onRetry,
    required this.child,
  });

  final bool loading;
  final bool error;

  /// The refusal to show beside the retry, when the error says more than
  /// "could not load".
  final String? errorMessage;
  final bool hasEntries;
  final VoidCallback onRetry;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final List<Widget> indicators = <Widget>[
      if (loading)
        const Padding(
          padding: EdgeInsets.all(Insets.sm),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      if (error) DashboardErrorRow(onRetry: onRetry, message: errorMessage),
    ];
    if (indicators.isEmpty) return child;
    if (!hasEntries) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: indicators,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[child, ...indicators],
    );
  }
}

/// One horizontally scrollable row of posters: cover art (or the format
/// icon when there is none), the title, and one line of context — the
/// exact shape the recently-downloaded widget uses.
class _PosterRow extends StatelessWidget {
  const _PosterRow({
    required this.entries,
    required this.controller,
    required this.emptyText,
    required this.subtitleOf,
  });

  final List<_Entry> entries;
  final ScrollController controller;
  final String emptyText;
  final String Function(_Entry) subtitleOf;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return DashboardIdleRow(text: emptyText);
    }
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return SizedBox(
      height: 184,
      child: ListView.separated(
        controller: controller,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        itemCount: entries.length,
        separatorBuilder: (_, __) => const SizedBox(width: Insets.sm),
        itemBuilder: (BuildContext context, int index) {
          final _Entry entry = entries[index];
          final BookOrbitRequest request = entry.request;
          final (Color color, IconData icon) =
              bookorbitStatusStyle(request.status);
          final IconData formatIcon =
              request.isAudiobook ? Icons.headphones : Icons.menu_book;
          return SizedBox(
            width: 104,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 2 / 3,
                    child: Material(
                      color: cs.surfaceContainerHigh,
                      clipBehavior: Clip.antiAlias,
                      borderRadius: BorderRadius.circular(Insets.sm),
                      child: InkWell(
                        onTap: () => context.go(
                          AtriumRoutes.servicePath(
                            entry.instance.kind.name,
                            entry.instance.id,
                          ),
                        ),
                        child: entry.coverUrl != null
                            ? AtriumNetworkImage(
                                imageUrl: entry.coverUrl!,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Center(
                                  child: Icon(formatIcon, color: color),
                                ),
                              )
                            : Center(child: Icon(formatIcon, color: color)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Insets.xs),
                Text(
                  request.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  subtitleOf(entry),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
