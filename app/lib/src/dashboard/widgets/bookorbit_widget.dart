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

/// One recently-added book on the widget, paired with the instance it came
/// from and its cover URL. The URL is null until the api client has signed
/// in (covers need the Bearer header), and stays null for a book with no
/// cover file, which 404s into the placeholder.
class _BookEntry {
  const _BookEntry(this.instance, this.book, this.coverUrl);

  final Instance instance;
  final BookOrbitBookSummary book;
  final String? coverUrl;
}

/// One poster in a scrollable row, whichever record it came from: cover art
/// (or a standin icon when there is none), the title, and one line of
/// context beneath. The requests row and the recently-added row both render
/// these, so the two stay visually identical while sourcing different data.
class _Poster {
  const _Poster({
    required this.instance,
    required this.title,
    required this.coverUrl,
    required this.subtitle,
    required this.placeholderIcon,
    required this.placeholderColor,
  });

  final Instance instance;
  final String title;
  final String? coverUrl;
  final String subtitle;
  final IconData placeholderIcon;
  final Color placeholderColor;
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

/// When a book entered the library, for the recently-added row's ordering
/// and its "Xd ago" line. A row missing the stamp sorts as oldest.
DateTime _addedAt(_BookEntry entry) => entry.book.addedAt ?? DateTime(1970);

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

/// Recent book requests and recently added books across every BookOrbit
/// instance, each a horizontally scrollable poster row in the same shape as
/// the other dashboard widgets: cover art when the server has one, title
/// and one line of context underneath. The recently-added row is sourced
/// from the library's book query, so a book added outside the request flow
/// shows here too.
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
  final ScrollController _addedScroll = ScrollController();
  bool _needsReset = false;

  @override
  void dispose() {
    _requestsScroll.dispose();
    _addedScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final List<_Entry> entries = <_Entry>[];
    final List<_BookEntry> added = <_BookEntry>[];
    // Each collection reports its own state: one failing must not mask the
    // other's content, nor disguise its error as emptiness.
    bool requestsLoading = false;
    bool requestsError = false;
    bool addedLoading = false;
    bool addedError = false;
    // The first refusal each collection saw, for the error row's message:
    // a 403 names the missing permission, and the card should say so.
    Object? requestsErrorReason;
    Object? addedErrorReason;

    // Two accounts on one server share its library, so the same book would
    // arrive once per instance. Book ids are only unique per server, so a
    // book is the same one when both its server and its id match. A server
    // is its local and external address together: two sites can reuse one
    // private address while the app reaches each through its own external
    // URL, and those must not merge.
    final Set<(String, String, int)> seenBooks = <(String, String, int)>{};

    for (final Instance i in widget.instances) {
      // Watching the api keeps the artwork session registered and gives the
      // cover builder its base url; a null api means covers stay placeholders.
      final BookOrbitApi? api = ref.watch(bookorbitApiProvider(i)).value;
      final AsyncValue<BookOrbitRequestPage> page =
          ref.watch(bookorbitRecentActivityProvider(i));
      final AsyncValue<BookOrbitBookPage> recentlyAdded =
          ref.watch(bookorbitRecentlyAddedProvider(i));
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
      addedLoading |= recentlyAdded.isLoading &&
          (!recentlyAdded.hasValue ||
              recentlyAdded.hasError ||
              (recentlyAdded.value?.items.isEmpty ?? true));
      if (recentlyAdded.hasError && !recentlyAdded.isLoading) {
        addedError = true;
        addedErrorReason ??= recentlyAdded.error;
      }
      for (final BookOrbitRequest r
          in page.value?.items ?? const <BookOrbitRequest>[]) {
        entries.add(_Entry(i, r, _coverFor(r, api)));
      }
      for (final BookOrbitBookSummary b
          in recentlyAdded.value?.items ?? const <BookOrbitBookSummary>[]) {
        if (!seenBooks.add((i.localUrl, i.externalUrl, b.id))) continue;
        added.add(
          _BookEntry(
            i,
            b,
            // The same cover resolution the library grid uses: the cover
            // route keyed on the book id, version-stamped to bust the disk
            // cache. Null until the api has signed in.
            api?.coverUrl(b.id, coverVersion: b.coverVersion),
          ),
        );
      }
    }

    final List<_Entry> recent = <_Entry>[...entries]
      ..sort((_Entry a, _Entry b) => _filedAt(b).compareTo(_filedAt(a)));
    added.sort(
      (_BookEntry a, _BookEntry b) => _addedAt(b).compareTo(_addedAt(a)),
    );
    final bool nothing = entries.isEmpty && added.isEmpty;
    // Collapse to the single idle row only when BOTH collections settled
    // empty. A spinner or an error belongs to one collection, so whenever
    // either one is still loading or failed — even with both lists empty —
    // the per-collection column renders instead: one collection never
    // masks the other's state, and every retry stays targeted at the
    // collection that actually failed.
    final bool bothSettledEmpty = nothing &&
        !requestsLoading &&
        !addedLoading &&
        !requestsError &&
        !addedError;

    if (requestsLoading || addedLoading) {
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
            _addedScroll,
          ]) {
            if (c.hasClients && c.position.hasContentDimensions) {
              c.jumpTo(0.0);
            }
          }
        });
      }
      final List<_Poster> recentPosters = recent.take(15).map((_Entry e) {
        final (Color color, IconData icon) =
            bookorbitStatusStyle(e.request.status);
        return _Poster(
          instance: e.instance,
          title: e.request.title,
          coverUrl: e.coverUrl,
          subtitle: bookorbitStatusLabel(e.request.status),
          placeholderIcon:
              e.request.isAudiobook ? Icons.headphones : Icons.menu_book,
          placeholderColor: color,
        );
      }).toList();
      final List<_Poster> addedPosters = added
          .take(15)
          .map(
            // The board's video rows label each tile with its kind (Movie,
            // Series); the books row does the same - an entry carrying
            // issue data is a magazine, then the add time.
            (_BookEntry e) => _Poster(
              instance: e.instance,
              title: e.book.title,
              coverUrl: e.coverUrl,
              subtitle: <String>[
                e.book.hasIssue ? 'Magazine' : 'Book',
                if (e.book.addedAt != null) _relativeTime(e.book.addedAt!),
              ].join(' · '),
              placeholderIcon: Icons.menu_book,
              placeholderColor: cs.onSurfaceVariant,
            ),
          )
          .toList();
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const _SectionLabel(text: 'Recent book requests'),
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
              posters: recentPosters,
              controller: _requestsScroll,
              emptyText: 'No book requests yet',
            ),
          ),
          const Divider(height: Insets.lg),
          const _SectionLabel(text: 'Recent books'),
          const SizedBox(height: Insets.sm),
          _CollectionState(
            loading: addedLoading,
            error: addedError,
            errorMessage: addedErrorReason == null
                ? null
                : bookorbitErrorReason(addedErrorReason),
            hasEntries: added.isNotEmpty,
            onRetry: () {
              for (final Instance i in widget.instances) {
                ref.invalidate(bookorbitRecentlyAddedProvider(i));
              }
            },
            child: _PosterRow(
              posters: addedPosters,
              controller: _addedScroll,
              emptyText: 'Nothing added yet',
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

/// One horizontally scrollable row of posters: cover art (or the standin
/// icon when there is none), the title, and one line of context — the exact
/// shape both the requests row and the recently-added row use.
class _PosterRow extends StatelessWidget {
  const _PosterRow({
    required this.posters,
    required this.controller,
    required this.emptyText,
  });

  final List<_Poster> posters;
  final ScrollController controller;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (posters.isEmpty) {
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
        itemCount: posters.length,
        separatorBuilder: (_, __) => const SizedBox(width: Insets.sm),
        itemBuilder: (BuildContext context, int index) {
          final _Poster poster = posters[index];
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
                            poster.instance.kind.name,
                            poster.instance.id,
                          ),
                        ),
                        child: poster.coverUrl != null
                            ? AtriumNetworkImage(
                                imageUrl: poster.coverUrl!,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => Center(
                                  child: Icon(
                                    poster.placeholderIcon,
                                    color: poster.placeholderColor,
                                  ),
                                ),
                              )
                            : Center(
                                child: Icon(
                                  poster.placeholderIcon,
                                  color: poster.placeholderColor,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Insets.xs),
                Text(
                  poster.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  poster.subtitle,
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
