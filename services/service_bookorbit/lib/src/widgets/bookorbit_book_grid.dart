import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

import '../models/bookorbit_models.dart';

/// The paginated book grid shared by the library tab and the bookshelf
/// (collection) screen: covers in a responsive grid carrying the loading,
/// error, empty and refresh-failure states the two surfaces share, so a
/// book looks the same wherever it is listed.
class BookOrbitBookGrid extends StatelessWidget {
  const BookOrbitBookGrid({
    super.key,
    required this.books,
    required this.loading,
    required this.error,
    required this.failureBanner,
    required this.theme,
    required this.coverUrlFor,
    required this.onTap,
    required this.onLongPress,
    this.emptyTitle = 'Nothing here',
    this.emptyMessage = 'This library has no books yet.',
  });

  final List<BookOrbitBookSummary> books;
  final bool loading;
  final Widget? error;

  /// Shown above the grid when a refresh failed while books were already
  /// loaded: the books stay, the failure is reported beside them.
  final Widget? failureBanner;
  final ThemeData theme;

  /// Null until the API client has signed in; covers need the Bearer header,
  /// so without it they would only 401.
  final String? Function(BookOrbitBookSummary)? coverUrlFor;
  final ValueChanged<BookOrbitBookSummary> onTap;

  /// Long-press opens the app/web choice for this book's details.
  final ValueChanged<BookOrbitBookSummary> onLongPress;

  /// The empty-state copy; a bookshelf words it for its own shelf.
  final String emptyTitle;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null && books.isEmpty) {
      return BookOrbitScrollableCentered(child: error!);
    }
    if (books.isEmpty) {
      return BookOrbitScrollableCentered(
        child: EmptyView(
          icon: Icons.import_contacts_outlined,
          title: emptyTitle,
          message: emptyMessage,
        ),
      );
    }
    final Widget grid = GridView.builder(
      padding: EdgeInsets.only(
        left: Insets.page.left,
        top: Insets.page.top,
        right: Insets.page.right,
        // Clear the floating add button: it sits Insets.md off the
        // bottom and is 56 tall, so the last card can scroll out from
        // under it at full scroll.
        bottom: Insets.md + 56 + Insets.sm,
      ),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        childAspectRatio: 0.55,
        crossAxisSpacing: Insets.md,
        mainAxisSpacing: Insets.md,
      ),
      itemCount: books.length,
      itemBuilder: (BuildContext context, int index) {
        final BookOrbitBookSummary book = books[index];
        return BookOrbitBookCard(
          book: book,
          theme: theme,
          coverUrl: coverUrlFor?.call(book),
          onTap: () => onTap(book),
          onLongPress: () => onLongPress(book),
        );
      },
    );
    // Keep the grid at the same slot whether or not the banner is shown,
    // so its scroll state survives the banner toggling.
    return Column(
      children: <Widget>[
        failureBanner ?? const SizedBox.shrink(),
        Expanded(child: grid),
      ],
    );
  }
}

/// One book tile: a square cover over a two-line title and a one-line
/// author list.
class BookOrbitBookCard extends StatelessWidget {
  const BookOrbitBookCard({
    super.key,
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

  TextStyle _titleStyle(ThemeData theme) =>
      theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600) ??
      const TextStyle();

  /// One line of the title style, for reserving its two-line height.
  double _titleLineHeight(ThemeData theme) {
    final TextStyle style = _titleStyle(theme);
    return (style.fontSize ?? 14) * (style.height ?? 1.4);
  }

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
                        errorWidget: (_, __, ___) =>
                            BookOrbitCoverPlaceholder(cs: cs),
                      )
                    : BookOrbitCoverPlaceholder(cs: cs),
              ),
            ),
          ),
          const SizedBox(height: Insets.xs),
          // The title block always reserves two lines: a title that wraps
          // must not steal height from the cover, or the covers beside it
          // come out different heights.
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: _titleLineHeight(theme) * 2,
            ),
            child: Text(
              book.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _titleStyle(theme),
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

/// A non-scrollable state view wrapped in a scrollable so EasyRefresh still
/// finds one to attach to: pull-to-refresh works in the empty and error
/// states too, and the view stays centred when it fits.
class BookOrbitScrollableCentered extends StatelessWidget {
  const BookOrbitScrollableCentered({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) =>
          SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(child: child),
        ),
      ),
    );
  }
}

/// The stand-in tile for a book with no cover file (or a cover that 404s).
class BookOrbitCoverPlaceholder extends StatelessWidget {
  const BookOrbitCoverPlaceholder({super.key, required this.cs});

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

/// A compact strip above the grid: a refresh failed while books were
/// already loaded. The books stay on screen; the strip says the refresh
/// failed and offers the retry, instead of the failure passing silently.
class BookOrbitRefreshFailureBanner extends StatelessWidget {
  const BookOrbitRefreshFailureBanner({
    super.key,
    required this.onRetry,
    this.message = 'Refresh failed. Showing the books already loaded.',
  });

  final VoidCallback onRetry;
  final String message;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return Material(
      color: cs.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Insets.lg,
          Insets.sm,
          Insets.sm,
          Insets.sm,
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.error_outline, size: 20, color: cs.onErrorContainer),
            const SizedBox(width: Insets.sm),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: cs.onErrorContainer),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(foregroundColor: cs.onErrorContainer),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
