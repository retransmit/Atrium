import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bookorbit_api.dart';
import '../bookorbit_providers.dart';
import '../bookorbit_web.dart';
import '../screens/bookorbit_book_screen.dart';

/// The library tab: a library filter over a paginated book grid.
class BookOrbitLibraryTab extends ConsumerStatefulWidget {
  const BookOrbitLibraryTab({required this.instance, super.key});

  final Instance instance;

  @override
  ConsumerState<BookOrbitLibraryTab> createState() =>
      _BookOrbitLibraryTabState();
}

class _BookOrbitLibraryTabState extends ConsumerState<BookOrbitLibraryTab> {
  final List<BookOrbitBookSummary> _books = <BookOrbitBookSummary>[];
  String? _libraryName;
  int _page = 0;
  int _total = 0;
  bool _loading = false;
  // The grid opens on the newest shelf: recently added, newest first.
  String _sortField = 'addedAt';
  String _sortDir = 'desc';

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      final int page = reset ? 0 : _page + 1;
      final BookOrbitBookPage result = await api.queryBooks(
        libraryName: _libraryName,
        page: page,
        sortField: _sortField,
        sortDir: _sortDir,
      );
      if (!mounted) return;
      setState(() {
        if (reset) {
          _books
            ..clear()
            ..addAll(result.items);
        } else {
          _books.addAll(result.items);
        }
        _page = page;
        _total = result.total;
      });
    } on Object {
      // The grid shows its own error state; a failed page simply does not
      // extend the list.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() => _load(reset: true);

  Future<IndicatorResult> _loadMore() async {
    await _load(reset: false);
    return _books.length < _total
        ? IndicatorResult.success
        : IndicatorResult.noMore;
  }

  /// Long-press on a book: its details in Atrium, the BookOrbit app
  /// itself, or the web UI's book page in the external browser.
  Future<void> _showBookActions(BookOrbitBookSummary book) async {
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Insets.lg,
                Insets.md,
                Insets.lg,
                Insets.sm,
              ),
              child: Text(
                book.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(sheetContext).textTheme.titleSmall,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.phone_android_outlined),
              title: const Text('Book details in Atrium'),
              onTap: () => Navigator.of(sheetContext).pop('atrium'),
            ),
            ListTile(
              leading: const Icon(Icons.menu_book),
              title: const Text('Open in BookOrbit app'),
              onTap: () => Navigator.of(sheetContext).pop('app'),
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('Open in browser'),
              onTap: () => Navigator.of(sheetContext).pop('web'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'atrium') {
      await pushScreen<void>(
        context,
        BookOrbitBookScreen(instance: widget.instance, bookId: book.id),
      );
      return;
    }
    try {
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      if (!mounted) return;
      final String webUrl = api.webBookUrl(book.id);
      if (choice == 'app') {
        await openBookOrbitApp(context, fallbackWebUrl: webUrl);
      } else {
        await openBookOrbitWeb(context, webUrl);
      }
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(bookorbitErrorReason(error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<BookOrbitLibrary>> libraries =
        ref.watch(bookorbitLibrariesProvider(widget.instance));
    final BookOrbitApi? api =
        ref.watch(bookorbitApiProvider(widget.instance)).value;
    final ThemeData theme = Theme.of(context);

    return Column(
      children: <Widget>[
        _LibraryFilter(
          libraries: libraries,
          selected: _libraryName,
          sortField: _sortField,
          sortDir: _sortDir,
          onLibrary: (String? name) {
            setState(() {
              _libraryName = name;
              _books.clear();
              _page = 0;
              _total = 0;
            });
            _load(reset: true);
          },
          onSort: (String field, String dir) {
            setState(() {
              _sortField = field;
              _sortDir = dir;
              _books.clear();
              _page = 0;
              _total = 0;
            });
            _load(reset: true);
          },
        ),
        Expanded(
          child: EasyRefresh(
            header: const ClassicHeader(),
            footer: _books.length < _total
                ? const ClassicFooter()
                : null,
            onRefresh: _refresh,
            onLoad: _books.length < _total ? _loadMore : null,
            child: _BookGrid(
              books: _books,
              loading: _loading && _books.isEmpty,
              error: _books.isEmpty && !_loading
                  ? const EmptyView(
                      icon: Icons.local_library_outlined,
                      title: 'No books loaded',
                      message:
                          'Pull down to load the library, or check the '
                          'instance connection.',
                    )
                  : null,
              onRetry: _refresh,
              theme: theme,
              // The list response carries no trustworthy has-cover flag
              // (its items ship no such field), so every book gets its
              // cover URL; a book with no cover file 404s into the
              // placeholder, which is the honest answer for it.
              coverUrlFor: api == null
                  ? null
                  : (BookOrbitBookSummary book) => api.coverUrl(
                      book.id,
                      coverVersion: book.coverVersion,
                    ),
              onTap: (BookOrbitBookSummary book) => pushScreen<void>(
                context,
                BookOrbitBookScreen(instance: widget.instance, bookId: book.id),
              ),
              onLongPress: _showBookActions,
            ),
          ),
        ),
      ],
    );
  }
}

class _LibraryFilter extends StatelessWidget {
  const _LibraryFilter({
    required this.libraries,
    required this.selected,
    required this.sortField,
    required this.sortDir,
    required this.onLibrary,
    required this.onSort,
  });

  final AsyncValue<List<BookOrbitLibrary>> libraries;
  final String? selected;
  final String sortField;
  final String sortDir;
  final ValueChanged<String?> onLibrary;
  final void Function(String field, String dir) onSort;

  @override
  Widget build(BuildContext context) {
    final List<BookOrbitLibrary> items =
        libraries.value ?? const <BookOrbitLibrary>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.lg,
        Insets.sm,
        Insets.lg,
        0,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  ChoiceChip(
                    label: const Text('All libraries'),
                    selected: selected == null,
                    onSelected: (_) => onLibrary(null),
                  ),
                  for (final BookOrbitLibrary library in items)
                    Padding(
                      padding: const EdgeInsets.only(left: Insets.sm),
                      child: ChoiceChip(
                        label: Text(library.name),
                        selected: selected == library.name,
                        onSelected: (_) => onLibrary(library.name),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: Insets.sm),
          PopupMenuButton<String>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            onSelected: (String value) {
              final List<String> parts = value.split(':');
              onSort(parts[0], parts[1]);
            },
            itemBuilder: (BuildContext context) =>
                const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                value: 'title:asc',
                child: Text('Title A-Z'),
              ),
              PopupMenuItem<String>(
                value: 'title:desc',
                child: Text('Title Z-A'),
              ),
              PopupMenuItem<String>(
                value: 'author:asc',
                child: Text('Author A-Z'),
              ),
              PopupMenuItem<String>(
                value: 'addedAt:desc',
                child: Text('Recently added'),
              ),
              PopupMenuItem<String>(
                value: 'series:asc',
                child: Text('Series A-Z'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BookGrid extends StatelessWidget {
  const _BookGrid({
    required this.books,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.theme,
    required this.coverUrlFor,
    required this.onTap,
    required this.onLongPress,
  });

  final List<BookOrbitBookSummary> books;
  final bool loading;
  final Widget? error;
  final VoidCallback onRetry;
  final ThemeData theme;

  /// Null until the API client has signed in; covers need the Bearer header,
  /// so without it they would only 401.
  final String? Function(BookOrbitBookSummary)? coverUrlFor;
  final ValueChanged<BookOrbitBookSummary> onTap;

  /// Long-press opens the app/web choice for this book's details.
  final ValueChanged<BookOrbitBookSummary> onLongPress;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null && books.isEmpty) {
      return error!;
    }
    if (books.isEmpty) {
      return const EmptyView(
        icon: Icons.import_contacts_outlined,
        title: 'Nothing here',
        message: 'This library has no books yet.',
      );
    }
    return GridView.builder(
      padding: Insets.page,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        childAspectRatio: 0.55,
        crossAxisSpacing: Insets.md,
        mainAxisSpacing: Insets.md,
      ),
      itemCount: books.length,
      itemBuilder: (BuildContext context, int index) {
        final BookOrbitBookSummary book = books[index];
        return _BookCard(
          book: book,
          theme: theme,
          coverUrl: coverUrlFor?.call(book),
          onTap: () => onTap(book),
          onLongPress: () => onLongPress(book),
        );
      },
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({
    required this.book,
    required this.theme,
    required this.coverUrl,
    required this.onTap,
    required this.onLongPress,
  });

  final BookOrbitBookSummary book;
  final ThemeData theme;
  final String? coverUrl;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: coverUrl != null
                    ? AtriumNetworkImage(
                        imageUrl: coverUrl!,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _CoverPlaceholder(cs: cs),
                      )
                    : _CoverPlaceholder(cs: cs),
              ),
            ),
          ),
          const SizedBox(height: Insets.xs),
          Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (book.authors.isNotEmpty)
            Text(
              book.authors.join(', '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder({required this.cs});

  final ColorScheme cs;

  @override
  Widget build(BuildContext context) => Container(
        color: cs.surfaceContainerHighest,
        child: Icon(
          Icons.menu_book_outlined,
          size: 32,
          color: cs.onSurfaceVariant,
        ),
      );
}