import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bookorbit_api.dart';
import '../bookorbit_providers.dart';
import '../bookorbit_status.dart';
import '../bookorbit_web.dart';

/// The requests tab: counters, a view filter, the request list, and a
/// sheet to file a new request.
class BookOrbitRequestsTab extends ConsumerStatefulWidget {
  const BookOrbitRequestsTab({required this.instance, super.key});

  final Instance instance;

  @override
  ConsumerState<BookOrbitRequestsTab> createState() =>
      _BookOrbitRequestsTabState();
}

class _BookOrbitRequestsTabState extends ConsumerState<BookOrbitRequestsTab> {
  static const List<({String value, String label})> _views =
      <({String value, String label})>[
    (value: 'needs_action', label: 'Needs action'),
    (value: 'in_progress', label: 'In progress'),
    (value: 'finished', label: 'Finished'),
    (value: 'closed', label: 'Closed'),
  ];

  String _view = 'needs_action';

  @override
  Widget build(BuildContext context) {
    final AsyncValue<BookOrbitRequestSummary> summary =
        ref.watch(bookorbitRequestSummaryProvider(widget.instance));
    final AsyncValue<BookOrbitRequestPage> requests = ref.watch(
      bookorbitRequestsProvider((instance: widget.instance, view: _view)),
    );

    return Column(
      children: <Widget>[
        _SummaryRow(summary: summary),
        _ViewFilter(
          views: _views,
          selected: _view,
          onSelect: (String value) => setState(() => _view = value),
        ),
        Expanded(
          child: requests.when(
            data: (BookOrbitRequestPage page) {
              if (page.items.isEmpty) {
                return EmptyView(
                  icon: Icons.playlist_add_check_outlined,
                  title: 'No requests',
                  message: 'Nothing in "$_view" right now.',
                  action: FloatingActionButton.extended(
                    heroTag: 'bookorbit_requests_empty_add_book_fab',
                    shape: const StadiumBorder(),
                    backgroundColor:
                        Theme.of(context).colorScheme.primaryContainer,
                    foregroundColor:
                        Theme.of(context).colorScheme.onPrimaryContainer,
                    onPressed: _newRequest,
                    icon: const Icon(Icons.add),
                    label: const Text('Add book'),
                  ),
                );
              }
              final bool truncated = page.total > page.items.length;
              return Stack(
                children: <Widget>[
                  RefreshIndicator(
                    onRefresh: () async {
                      ref.invalidate(
                        bookorbitRequestsProvider(
                          (instance: widget.instance, view: _view),
                        ),
                      );
                      ref.invalidate(
                        bookorbitRequestSummaryProvider(widget.instance),
                      );
                    },
                    child: ListView.separated(
                      padding: EdgeInsets.only(
                        left: Insets.page.left,
                        top: Insets.page.top,
                        right: Insets.page.right,
                        // Clear the floating action button: it sits
                        // Insets.md off the bottom and is 56 tall, so the
                        // last card's menu needs room beneath it at full
                        // scroll.
                        bottom: Insets.md + 56 + Insets.sm,
                      ),
                      itemCount: page.items.length + (truncated ? 1 : 0),
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: Insets.sm),
                      itemBuilder: (BuildContext context, int index) {
                        if (truncated && index == page.items.length) {
                          return _MoreInBrowser(
                            shown: page.items.length,
                            total: page.total,
                            onOpen: _openQueueWeb,
                          );
                        }
                        return _RequestCard(
                          request: page.items[index],
                          onAction: _action,
                          onOpenWeb: _openWeb,
                        );
                      },
                    ),
                  ),
                  // The creation action must not live only in the empty
                  // state: a populated view is where new requests get
                  // filed most often.
                  Positioned(
                    right: Insets.md,
                    bottom: Insets.md,
                    child: FloatingActionButton.extended(
                      heroTag: 'bookorbit_requests_add_book_fab',
                      shape: const StadiumBorder(),
                      backgroundColor:
                          Theme.of(context).colorScheme.primaryContainer,
                      foregroundColor:
                          Theme.of(context).colorScheme.onPrimaryContainer,
                      onPressed: _newRequest,
                      icon: const Icon(Icons.add),
                      label: const Text('Add book'),
                    ),
                  ),
                ],
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (Object error, StackTrace _) => ErrorView(
              message: bookorbitErrorReason(error),
              onRetry: () => ref.invalidate(
                bookorbitRequestsProvider(
                  (instance: widget.instance, view: _view),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _newRequest() async {
    final List<BookOrbitRequest>? created =
        await showBookOrbitNewRequestSheet(context, instance: widget.instance);
    if (created == null || created.isEmpty || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(bookOrbitRequestedWhat(created))),
    );
    ref.invalidate(
      bookorbitRequestsProvider((instance: widget.instance, view: _view)),
    );
    ref.invalidate(bookorbitRequestSummaryProvider(widget.instance));
  }

  Future<void> _action(BookOrbitRequest request) async {
    if (!request.canCancel) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Cancel request'),
        content: Text('Cancel "${request.title}"?'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Cancel request'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      await api.cancelRequest(request.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cancelled "${request.title}".')),
      );
      ref.invalidate(
        bookorbitRequestsProvider((instance: widget.instance, view: _view)),
      );
      ref.invalidate(bookorbitRequestSummaryProvider(widget.instance));
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cancel failed: ${bookorbitErrorReason(error)}'),
        ),
      );
    }
  }

  /// Opens the web UI's requests page: the part of the queue the capped
  /// list cannot show.
  Future<void> _openQueueWeb() async {
    try {
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      if (!mounted) return;
      await openBookOrbitWeb(context, api.webRequestsUrl());
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(bookorbitErrorReason(error))),
      );
    }
  }

  /// Opens a BookOrbit web page for this request in the external browser.
  /// Approvals and release selection live on the web side; the app hands
  /// them off rather than rebuilding them.
  Future<void> _openWeb(
    BookOrbitRequest request, {
    required bool releases,
  }) async {
    try {
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      if (!mounted) return;
      final String url = releases
          ? api.webReleasesUrl(request.id)
          : api.webRequestUrl(request.id);
      await openBookOrbitWeb(context, url);
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(bookorbitErrorReason(error))),
      );
    }
  }
}

/// The list is capped at the server's page size; the rest of the queue
/// lives in the web UI, one tap away.
class _MoreInBrowser extends StatelessWidget {
  const _MoreInBrowser({
    required this.shown,
    required this.total,
    required this.onOpen,
  });

  final int shown;
  final int total;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: Insets.xs),
      child: TextButton.icon(
        onPressed: onOpen,
        icon: const Icon(Icons.open_in_new, size: 16),
        label: Text(
          'Showing $shown of $total - open the rest in the browser',
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.summary});

  final AsyncValue<BookOrbitRequestSummary> summary;

  @override
  Widget build(BuildContext context) {
    final BookOrbitRequestSummary? data = summary.value;
    if (data == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.lg,
        Insets.sm,
        Insets.lg,
        0,
      ),
      child: Row(
        children: <Widget>[
          _count(context, 'Pending', data.pending),
          const SizedBox(width: Insets.lg),
          _count(context, 'Active', data.active),
          const SizedBox(width: Insets.lg),
          _count(context, 'Mine', data.mine),
          const SizedBox(width: Insets.lg),
          _count(context, 'All', data.allTotal),
        ],
      ),
    );
  }

  Widget _count(BuildContext context, String label, int value) {
    final ThemeData theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          '$value',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(width: Insets.xs),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ViewFilter extends StatelessWidget {
  const _ViewFilter({
    required this.views,
    required this.selected,
    required this.onSelect,
  });

  final List<({String value, String label})> views;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Insets.lg, Insets.sm, Insets.lg, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            for (final ({String value, String label}) view in views)
              Padding(
                padding: const EdgeInsets.only(right: Insets.sm),
                child: ChoiceChip(
                  label: Text(view.label),
                  selected: selected == view.value,
                  onSelected: (_) => onSelect(view.value),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.onAction,
    required this.onOpenWeb,
  });

  final BookOrbitRequest request;
  final ValueChanged<BookOrbitRequest> onAction;

  /// Hands the request (or its release picker) to the external browser.
  final void Function(BookOrbitRequest request, {required bool releases})
      onOpenWeb;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final (Color color, IconData icon) = bookorbitStatusStyle(request.status);
    final String line1 = <String>[
      if (request.authors.isNotEmpty) request.authors.join(', '),
      if (request.mediaKindLabel.isNotEmpty) request.mediaKindLabel,
      if (request.targetLibraryName.isNotEmpty) request.targetLibraryName,
    ].join(' · ');

    // The server's own words outrank ours: download progress first, then
    // the failure or status reason, then the release it grabbed.
    String detail = '';
    if (request.hasDownloadProgress) {
      detail = <String>[
        if (request.progressPercent != null) '${request.progressPercent}%',
        if (request.downloadedBytes != null)
          '${(request.downloadedBytes! / 1048576).toStringAsFixed(1)} MB',
      ].join(' · ');
    } else if (request.errorMessage.isNotEmpty) {
      detail = request.errorMessage;
    } else if (request.statusReason.isNotEmpty) {
      detail = request.statusReason;
    } else if (request.releaseTitle.isNotEmpty) {
      detail = 'Release: ${request.releaseTitle}';
    }

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.15),
          child: Icon(icon, color: color, size: 20),
        ),
        title: Text(
          request.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (line1.isNotEmpty)
              Text(
                line1,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(
                    text: bookorbitStatusLabel(request.status),
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (detail.isNotEmpty) TextSpan(text: ' · $detail'),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (request.canCancel)
              IconButton(
                icon: const Icon(Icons.cancel_outlined),
                tooltip: 'Cancel request',
                onPressed: () => onAction(request),
              ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              tooltip: 'Open in BookOrbit',
              onSelected: (String value) {
                if (value == 'open') {
                  onOpenWeb(request, releases: false);
                } else if (value == 'releases') {
                  onOpenWeb(request, releases: true);
                }
              },
              itemBuilder: (BuildContext context) =>
                  const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  value: 'open',
                  child: Text('Open request in browser'),
                ),
                PopupMenuItem<String>(
                  value: 'releases',
                  child: Text('Release selection in browser'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the new-request sheet. Both panes of the BookOrbit home carry
/// the add action, so the sheet opens from one place.
Future<List<BookOrbitRequest>?> showBookOrbitNewRequestSheet(
  BuildContext context, {
  required Instance instance,
}) {
  return showModalBottomSheet<List<BookOrbitRequest>>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    builder: (BuildContext context) =>
        BookOrbitNewRequestSheet(instance: instance),
  );
}

/// The confirmation a filed request earns: one title, or both media of
/// a pair.
String bookOrbitRequestedWhat(List<BookOrbitRequest> created) {
  return created.length > 1
      ? 'Requested "${created.first.title}" as '
          '${created.map((BookOrbitRequest r) => r.mediaKindLabel.toLowerCase()).join(' + ')}.'
      : 'Requested "${created.first.title}".';
}

/// The request sheet's two stages: the search stage finds a provider
/// record for the title; the form stage files the request with it.
enum _SheetStage { search, form }

/// Bottom sheet that files a new book request.
class BookOrbitNewRequestSheet extends ConsumerStatefulWidget {
  const BookOrbitNewRequestSheet({required this.instance, super.key});

  final Instance instance;

  @override
  ConsumerState<BookOrbitNewRequestSheet> createState() =>
      BookOrbitNewRequestSheetState();
}

class BookOrbitNewRequestSheetState
    extends ConsumerState<BookOrbitNewRequestSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _title = TextEditingController();
  final TextEditingController _authors = TextEditingController();
  final TextEditingController _series = TextEditingController();
  final TextEditingController _note = TextEditingController();
  String _mediaKind = 'ebook';
  bool _submitting = false;
  String? _error;

  /// The sheet opens on the search stage: the web's request path finds a
  /// provider record for the title first, so the filed request gives the
  /// engine something real to search releases against.
  _SheetStage _stage = _SheetStage.search;
  final List<BookOrbitMetadataCandidate> _candidates =
      <BookOrbitMetadataCandidate>[];
  BookOrbitMetadataCandidate? _match;
  bool _searching = false;
  bool _searched = false;
  String? _searchError;
  CancelToken? _searchCancel;
  Map<String, String> _providerLabels = const <String, String>{};

  /// Libraries the account can file into, and the server's default
  /// destination per media kind. Loaded when the account's requests are
  /// approved without review: such a request has no later decision point,
  /// so the destination must be named at filing time.
  List<BookOrbitLibrary> _libraries = <BookOrbitLibrary>[];
  int? _targetLibraryId;
  bool _destinationRequired = false;
  bool _destinationsLoading = false;

  /// Why destination discovery failed, if it did. A failure is not proof
  /// that the account needs no destination, so filing stays closed until
  /// a retry succeeds.
  String? _destinationError;

  /// The server's default destination per media kind, and whether the
  /// user picked a destination themselves - a pick survives media-kind
  /// changes, an automatic preselection does not.
  Map<String, int> _defaultDestinations = <String, int>{};
  bool _destinationPicked = false;

  @override
  void initState() {
    super.initState();
    // Discovery invalidates providers, which marks the scope dirty -
    // that must not happen during this sheet's build, so it starts
    // after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDestinations());
  }

  /// Loads the destination picker's data: the account's auto-approve
  /// standing decides whether a destination is mandatory, and the server's
  /// default destinations pre-select it.
  Future<void> _loadDestinations() async {
    if (!mounted) {
      return;
    }
    setState(() {
      _destinationsLoading = true;
      _destinationError = null;
    });
    // Discovery reads fresh every time: a cached answer - a failed one
    // from an earlier open of this sheet, or a library list older than
    // the server's current defaults - would feed the picker stale data,
    // and a retry has to be able to answer differently.
    ref.invalidate(bookorbitMeProvider(widget.instance));
    ref.invalidate(bookorbitLibrariesProvider(widget.instance));
    try {
      final BookOrbitUser me =
          await ref.read(bookorbitMeProvider(widget.instance).future);
      // The server auto-approves a superuser's or an auto-approve
      // permission holder's requests, and such a request needs a
      // destination library at filing time.
      final bool autoApproves = me.isSuperuser ||
          me.permissions.contains('book_request_auto_approve');
      if (!autoApproves) {
        if (!mounted) {
          return;
        }
        setState(() {
          _destinationRequired = false;
          _destinationsLoading = false;
        });
        return;
      }
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      final List<BookOrbitLibrary> libraries =
          await ref.read(bookorbitLibrariesProvider(widget.instance).future);
      Map<String, int> destinations = <String, int>{};
      try {
        destinations = await api.defaultDestinations();
      } on Object {
        // The defaults are a pre-selection only; the picker still works
        // without them (an instance may refuse the route to a plain key).
        destinations = <String, int>{};
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _libraries = libraries;
        _defaultDestinations = destinations;
        _destinationRequired = true;
        _destinationsLoading = false;
        // Only preselect a default the picker actually lists: an
        // instance default the account cannot see would leave the
        // dropdown without a selection and file a hidden target the
        // server refuses.
        final int? visibleDefault = destinations[_mediaKind];
        _targetLibraryId ??= visibleDefault != null &&
                libraries
                    .any((BookOrbitLibrary lib) => lib.id == visibleDefault)
            ? visibleDefault
            : (libraries.length == 1 ? libraries.first.id : null);
      });
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      // A failed discovery is not proof that the account needs no
      // destination: say what failed and offer the retry, and leave
      // filing closed until discovery succeeds.
      setState(() {
        _destinationsLoading = false;
        _destinationError = bookorbitErrorReason(error);
      });
    }
  }

  @override
  void dispose() {
    _searchCancel?.cancel();
    _title.dispose();
    _authors.dispose();
    _series.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    // Discovery has not settled: the server's answer to "does this
    // account need a destination?" is not known yet, and filing before
    // it is would only draw the server's refusal.
    if (_destinationsLoading || _destinationError != null) return;
    if (_destinationRequired &&
        _libraries.isNotEmpty &&
        _targetLibraryId == null) {
      // The server would refuse it the same way; say it here first.
      setState(() {
        _error = 'Pick a destination library: your own requests are '
            'approved without a second pair of eyes.';
      });
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      final List<String> authors = _authors.text
          .split(',')
          .map((String s) => s.trim())
          .where((String s) => s.isNotEmpty)
          .toList();
      final List<BookOrbitRequest> created;
      // The match the search stage chose, if any, rides into the create
      // call so the engine has a real provider record to search against.
      final BookOrbitMetadataCandidate? match = _match;
      if (_mediaKind == 'both') {
        created = await api.createRequestPair(
          title: _title.text.trim(),
          authors: authors,
          seriesName: _series.text.trim().isEmpty ? null : _series.text.trim(),
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          targetLibraryId: _targetLibraryId,
          isbn10: match?.isbn10,
          isbn13: match?.isbn13,
          publishedYear: match?.publishedYear,
          language: match?.language,
          coverUrl: match?.coverUrl,
          providerKey: match?.provider,
          providerId: match?.providerId,
          metadataSources: match == null ? null : _sourcesFor(match),
        );
      } else {
        created = <BookOrbitRequest>[
          await api.createRequest(
            mediaKind: _mediaKind,
            title: _title.text.trim(),
            authors: authors,
            seriesName:
                _series.text.trim().isEmpty ? null : _series.text.trim(),
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
            targetLibraryId: _targetLibraryId,
            isbn10: match?.isbn10,
            isbn13: match?.isbn13,
            publishedYear: match?.publishedYear,
            language: match?.language,
            coverUrl: match?.coverUrl,
            providerKey: match?.provider,
            providerId: match?.providerId,
            metadataSources: match == null ? null : _sourcesFor(match),
          ),
        ];
      }
      if (created.isEmpty) {
        if (mounted) {
          setState(() {
            _submitting = false;
            _error = 'The server confirmed no requests.';
          });
        }
        return;
      }
      if (mounted) Navigator.of(context).pop(created);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = bookorbitErrorReason(error);
        });
      }
    }
  }

  /// Searches the instance's metadata providers for the typed title, the
  /// way the web request search does: one SSE stream, candidates landing
  /// as each provider answers.
  Future<void> _search() async {
    final String title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _searchError = 'Give the book a title to search for.');
      return;
    }
    _searchCancel?.cancel();
    final CancelToken cancel = CancelToken();
    _searchCancel = cancel;
    setState(() {
      _searching = true;
      _searched = true;
      _searchError = null;
      _candidates.clear();
    });
    try {
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      if (_providerLabels.isEmpty) {
        _providerLabels = await api.metadataProviderLabels();
      }
      final String author = _authors.text.trim();
      await api.searchMetadataCandidates(
        title: title,
        author: author.isEmpty ? null : author,
        mediaKind: _mediaKind == 'both' ? null : _mediaKind,
        mediaKinds:
            _mediaKind == 'both' ? const <String>['ebook', 'audiobook'] : null,
        cancelToken: cancel,
        onCandidate: (BookOrbitMetadataCandidate candidate) {
          if (!mounted) {
            return;
          }
          setState(() => _candidates.add(candidate));
        },
      );
      if (mounted) {
        setState(() => _searching = false);
      }
    } on Object catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) {
        // The sheet closed mid-search; there is nothing to report.
        return;
      }
      if (mounted) {
        setState(() {
          _searching = false;
          _searchError = bookorbitErrorReason(error);
        });
      }
    }
  }

  /// Takes the chosen record into the form: the typed fields adopt its
  /// details, and the match rides into the create call.
  void _choose(BookOrbitMetadataCandidate candidate) {
    setState(() {
      _match = candidate;
      _stage = _SheetStage.form;
      final String? display = candidate.displayTitle ?? candidate.title;
      if (display != null && display.trim().isNotEmpty) {
        _title.text = display;
      }
      if (candidate.authors.isNotEmpty) {
        _authors.text = candidate.authors.join(', ');
      }
      if (candidate.seriesName != null && candidate.seriesName!.isNotEmpty) {
        _series.text = candidate.seriesName!;
      }
    });
  }

  String _providerLabel(String key) => _providerLabels[key] ?? key;

  /// The sources a filed request carries: the chosen record first, then
  /// the other providers' records of the same ISBN - the web's grouping,
  /// without its gallery - capped where the server caps it.
  List<BookOrbitMetadataSource> _sourcesFor(BookOrbitMetadataCandidate match) {
    final List<BookOrbitMetadataSource> sources = <BookOrbitMetadataSource>[];
    void add(BookOrbitMetadataCandidate candidate) {
      if (sources.length >= 20) {
        return;
      }
      sources.add(
        BookOrbitMetadataSource(
          providerKey: candidate.provider,
          providerId: candidate.providerId,
          providerLabel: _providerLabel(candidate.provider),
          isbn10: candidate.isbn10,
          isbn13: candidate.isbn13,
        ),
      );
    }

    add(match);
    final String? isbn = match.isbn13;
    if (isbn != null && isbn.isNotEmpty) {
      for (final BookOrbitMetadataCandidate candidate in _candidates) {
        if (candidate.providerId != match.providerId &&
            candidate.isbn13 == isbn) {
          add(candidate);
        }
      }
    }
    return sources;
  }

  /// The chosen provider record, shown so the requester can see what they
  /// are filing against and drop it if the match is wrong.
  Widget _matchBanner(BuildContext context) {
    final BookOrbitMetadataCandidate match = _match!;
    final String title =
        (match.displayTitle ?? match.title ?? 'Untitled').toString();
    final List<String> facts = <String>[
      if (match.isbn13 != null && match.isbn13!.isNotEmpty) match.isbn13!,
      if (match.publishedYear != null) '${match.publishedYear}',
      'via ${_providerLabel(match.provider)}',
    ];
    return Container(
      padding: const EdgeInsets.all(Insets.sm),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(Insets.sm),
      ),
      child: Row(
        children: <Widget>[
          if (match.coverUrl != null && match.coverUrl!.isNotEmpty) ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Image.network(
                match.coverUrl!,
                width: 40,
                height: 40,
                fit: BoxFit.cover,
                errorBuilder: (
                  BuildContext context,
                  Object error,
                  StackTrace? stackTrace,
                ) =>
                    const SizedBox(width: 40, height: 40),
              ),
            ),
            const SizedBox(width: Insets.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'Matched: $title',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                Text(
                  facts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Remove the match',
            onPressed: () => setState(() => _match = null),
          ),
        ],
      ),
    );
  }

  /// One provider's record in the search results.
  Widget _candidateRow(
    BuildContext context,
    BookOrbitMetadataCandidate candidate,
  ) {
    final String title =
        (candidate.displayTitle ?? candidate.title ?? 'Untitled').toString();
    final String authors = candidate.authors.join(', ');
    final List<String> facts = <String>[
      if (authors.isNotEmpty) authors,
      if (candidate.publishedYear != null) '${candidate.publishedYear}',
      if (candidate.isbn13 != null && candidate.isbn13!.isNotEmpty)
        candidate.isbn13!,
      'via ${_providerLabel(candidate.provider)}',
    ];
    return InkWell(
      onTap: () => _choose(candidate),
      borderRadius: BorderRadius.circular(Insets.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Insets.xs),
        child: Row(
          children: <Widget>[
            if (candidate.coverUrl != null &&
                candidate.coverUrl!.isNotEmpty) ...<Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.network(
                  candidate.coverUrl!,
                  width: 40,
                  height: 56,
                  fit: BoxFit.cover,
                  errorBuilder: (
                    BuildContext context,
                    Object error,
                    StackTrace? stackTrace,
                  ) =>
                      const SizedBox(width: 40, height: 56),
                ),
              ),
              const SizedBox(width: Insets.sm),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  Text(
                    facts.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // A tall keyboard can eat more than the cap's share of a short
    // viewport; the cap must never go negative or the constraints
    // reject the sheet outright.
    final double sheetCap = MediaQuery.sizeOf(context).height * 0.88 - keyboard;
    return Padding(
      padding: EdgeInsets.only(
        // The sheet grows under the keyboard; the top inset keeps its
        // title clear of the status bar.
        top: MediaQuery.viewPaddingOf(context).top,
        bottom: keyboard,
      ),
      // An uncapped sheet grows past the top of the screen once the
      // keyboard shrinks the working area, and its title lands under
      // the clock. Capping the scrollable keeps the sheet's top - and
      // the title with it - below the status bar however tall the form
      // grows; the form scrolls inside the cap.
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: sheetCap > 0 ? sheetCap : 0.0,
        ),
        child: SingleChildScrollView(
          padding: Insets.page,
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'New book request',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: Insets.md),
                if (_match != null) ...<Widget>[
                  _matchBanner(context),
                  const SizedBox(height: Insets.md),
                ],
                if (_stage == _SheetStage.search)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Insets.md),
                    child: Text(
                      'Find the book in the metadata providers first, so the '
                      'request carries a real record for the engine to search '
                      'releases against.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                SegmentedButton<String>(
                  segments: const <ButtonSegment<String>>[
                    ButtonSegment<String>(
                      value: 'ebook',
                      label: Text('Ebook'),
                      icon: Icon(Icons.menu_book_outlined),
                    ),
                    ButtonSegment<String>(
                      value: 'audiobook',
                      label: Text('Audiobook'),
                      icon: Icon(Icons.headphones_outlined),
                    ),
                    ButtonSegment<String>(
                      value: 'both',
                      label: Text('Both'),
                      icon: Icon(Icons.layers_outlined),
                    ),
                  ],
                  selected: <String>{_mediaKind},
                  onSelectionChanged: (Set<String> selection) => setState(() {
                    _mediaKind = selection.first;
                    // The server's default destination is per media
                    // kind; follow the selection until the user picks
                    // a destination themselves.
                    if (!_destinationPicked &&
                        _destinationRequired &&
                        // 'Both' files one pair into the current
                        // destination; it has no default of its own to
                        // recompute from.
                        _mediaKind != 'both') {
                      // Recompute from the new kind: keeping the
                      // previous kind's automatic pick would file the
                      // request into a library that kind never
                      // defaulted to.
                      // A default the picker does not list is not
                      // preselected; the user picks instead.
                      final int? visibleDefault =
                          _defaultDestinations[_mediaKind];
                      _targetLibraryId = visibleDefault != null &&
                              _libraries.any(
                                (BookOrbitLibrary lib) =>
                                    lib.id == visibleDefault,
                              )
                          ? visibleDefault
                          : (_libraries.length == 1
                              ? _libraries.first.id
                              : null);
                    }
                  }),
                ),
                if (_mediaKind == 'both')
                  Padding(
                    padding: const EdgeInsets.only(top: Insets.sm),
                    child: Text(
                      'Files one ebook and one audiobook request, so a book '
                      'that exists in only one format still gets filed.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                const SizedBox(height: Insets.md),
                TextFormField(
                  controller: _title,
                  decoration: const InputDecoration(
                    labelText: 'Title *',
                    border: OutlineInputBorder(),
                  ),
                  validator: (String? value) =>
                      (value == null || value.trim().isEmpty)
                          ? 'A title is required.'
                          : null,
                ),
                const SizedBox(height: Insets.sm),
                TextFormField(
                  controller: _authors,
                  decoration: const InputDecoration(
                    labelText: 'Authors (comma-separated)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_stage == _SheetStage.search) ...<Widget>[
                  const SizedBox(height: Insets.md),
                  FilledButton.tonalIcon(
                    onPressed: _searching ? null : _search,
                    icon: const Icon(Icons.search),
                    label: Text(
                      _searching
                          ? 'Searching the providers…'
                          : 'Search providers',
                    ),
                  ),
                  if (_searchError != null) ...<Widget>[
                    const SizedBox(height: Insets.sm),
                    Text(
                      _searchError!,
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                  if (_searched &&
                      !_searching &&
                      _searchError == null &&
                      _candidates.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: Insets.sm),
                      child: Text(
                        'No provider has a record for this title. Refine the '
                        'title and search again, or file without a match.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                    ),
                  for (final BookOrbitMetadataCandidate candidate
                      in _candidates)
                    _candidateRow(context, candidate),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () =>
                          setState(() => _stage = _SheetStage.form),
                      child: const Text('File without a match'),
                    ),
                  ),
                ] else ...<Widget>[
                  if (_destinationRequired ||
                      _destinationsLoading ||
                      _destinationError != null) ...<Widget>[
                    const SizedBox(height: Insets.md),
                    if (_destinationsLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: Insets.xs),
                        child: LinearProgressIndicator(),
                      )
                    else if (_destinationError != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: Insets.xs,
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                _destinationError!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _loadDestinations,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      )
                    else if (_libraries.isNotEmpty)
                      DropdownButtonFormField<int>(
                        initialValue: _targetLibraryId,
                        decoration: const InputDecoration(
                          labelText: 'Destination library *',
                          border: OutlineInputBorder(),
                        ),
                        hint: const Text('Pick a destination library'),
                        items: <DropdownMenuItem<int>>[
                          for (final BookOrbitLibrary library in _libraries)
                            DropdownMenuItem<int>(
                              value: library.id,
                              child: Text(library.name),
                            ),
                        ],
                        onChanged: (int? value) => setState(() {
                          _targetLibraryId = value;
                          _destinationPicked = true;
                        }),
                      ),
                  ],
                  const SizedBox(height: Insets.sm),
                  TextFormField(
                    controller: _series,
                    decoration: const InputDecoration(
                      labelText: 'Series (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: Insets.sm),
                  TextFormField(
                    controller: _note,
                    decoration: const InputDecoration(
                      labelText: 'Note (optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_match == null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () =>
                            setState(() => _stage = _SheetStage.search),
                        child: const Text('Search for a match instead'),
                      ),
                    ),
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: Insets.sm),
                    Text(
                      _error!,
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: Insets.md),
                  FilledButton(
                    onPressed: _submitting ||
                            _destinationsLoading ||
                            _destinationError != null
                        ? null
                        : _submit,
                    child: _submitting
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Request'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
