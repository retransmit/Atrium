import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bookorbit_api.dart';
import '../bookorbit_providers.dart';
import '../widgets/bookorbit_book_actions.dart';

/// SearchDelegate for BookOrbit, matching the other service search
/// experiences: results and suggestions are the same list, fed by the
/// server's `books/search` endpoint.
class BookOrbitSearchDelegate extends SearchDelegate<void> {
  BookOrbitSearchDelegate({required this.instance});

  final Instance instance;

  @override
  String? get searchFieldLabel => 'Search books...';

  @override
  ThemeData appBarTheme(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.copyWith(
      inputDecorationTheme: const InputDecorationTheme(
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
      ),
    );
  }

  @override
  List<Widget>? buildActions(BuildContext context) {
    return <Widget>[
      if (query.isNotEmpty)
        IconButton(
          icon: const Icon(Icons.clear_rounded),
          onPressed: () {
            query = '';
            showSuggestions(context);
          },
        ),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) =>
      _BookOrbitSearchResults(instance: instance, query: query.trim());

  @override
  Widget buildSuggestions(BuildContext context) =>
      _BookOrbitSearchResults(instance: instance, query: query.trim());
}

class _BookOrbitSearchResults extends ConsumerWidget {
  const _BookOrbitSearchResults({required this.instance, required this.query});

  final Instance instance;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;

    if (query.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.search_rounded,
              size: 64,
              color: cs.onSurfaceVariant.withValues(alpha: 0.4),
            ),
            const SizedBox(height: Insets.md),
            Text(
              'Search the BookOrbit library',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    final AsyncValue<List<BookOrbitBookSummary>> results = ref.watch(
      bookorbitSearchProvider((instance: instance, query: query)),
    );

    return results.when(
      data: (List<BookOrbitBookSummary> books) {
        if (books.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.search_off_rounded,
                  size: 64,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                ),
                const SizedBox(height: Insets.md),
                Text(
                  'No matches found for "$query"',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: Insets.md),
          itemCount: books.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (BuildContext context, int index) {
            final BookOrbitBookSummary book = books[index];
            return ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(
                book.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                <String>[
                  if (book.authors.isNotEmpty) book.authors.join(', '),
                  if (book.formats.isNotEmpty)
                    book.formats.join('/').toUpperCase(),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
              onTap: () => showBookOrbitHandoffs(
                context,
                ref: ref,
                instance: instance,
                bookId: book.id,
                title: book.title,
              ),
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object error, StackTrace _) => Center(
        child: Text('Search failed: ${bookorbitErrorReason(error)}'),
      ),
    );
  }
}