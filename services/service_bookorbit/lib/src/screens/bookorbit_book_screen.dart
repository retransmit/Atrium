import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bookorbit_api.dart';
import '../bookorbit_providers.dart';
import '../bookorbit_web.dart';

/// One book: cover, metadata, its files, reading progress, and sessions.
class BookOrbitBookScreen extends ConsumerWidget {
  const BookOrbitBookScreen({
    required this.instance,
    required this.bookId,
    super.key,
  });

  final Instance instance;
  final int bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<BookOrbitBookDetail> detail =
        ref.watch(bookorbitBookProvider((instance, bookId)));
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(detail.value?.title ?? 'Book'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.open_in_new),
            tooltip: 'Open book in browser',
            onPressed: () async {
              final BookOrbitApi api =
                  await ref.read(bookorbitApiProvider(instance).future);
              if (!context.mounted) return;
              await openBookOrbitWeb(context, api.webBookUrl(bookId));
            },
          ),
        ],
      ),
      body: detail.when(
        data: (BookOrbitBookDetail book) => _BookBody(
          instance: instance,
          book: book,
          theme: theme,
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace _) => ErrorView(
          message: bookorbitErrorReason(error),
          onRetry: () =>
              ref.invalidate(bookorbitBookProvider((instance, bookId))),
        ),
      ),
    );
  }
}

class _BookBody extends ConsumerWidget {
  const _BookBody({
    required this.instance,
    required this.book,
    required this.theme,
  });

  final Instance instance;
  final BookOrbitBookDetail book;
  final ThemeData theme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BookOrbitApi? api =
        ref.watch(bookorbitApiProvider(instance)).value;
    final String? coverUrl =
        api?.coverUrl(book.id, coverVersion: book.coverVersion);

    return ListView(
      padding: Insets.page,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 120,
                height: 120,
                child: coverUrl != null
                    ? AtriumNetworkImage(
                        imageUrl: coverUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _placeholder(theme),
                      )
                    : _placeholder(theme),
              ),
            ),
            const SizedBox(width: Insets.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    book.title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (book.subtitle.isNotEmpty)
                    Text(
                      book.subtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  const SizedBox(height: Insets.xs),
                  if (book.authors.isNotEmpty)
                    Text(
                      book.authors.join(', '),
                      style: theme.textTheme.bodyMedium,
                    ),
                  if (book.seriesName != null) ...<Widget>[
                    const SizedBox(height: Insets.xs),
                    Text(
                      book.seriesIndex == null
                          ? book.seriesName!
                          : '${book.seriesName} #${book.seriesIndex}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                  if (book.status.isNotEmpty && !book.isPresent) ...<Widget>[
                    const SizedBox(height: Insets.xs),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(book.status),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: Insets.lg),
        _MetaGrid(book: book, theme: theme),
        if (book.description.isNotEmpty) ...<Widget>[
          const SizedBox(height: Insets.lg),
          Text(
            book.description,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
          ),
        ],
        const SizedBox(height: Insets.lg),
        _ProgressSection(instance: instance, book: book, theme: theme),
        const SizedBox(height: Insets.lg),
        Text(
          'Files',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: Insets.sm),
        _FileList(files: book.files, theme: theme),
        const SizedBox(height: Insets.lg),
        _SessionsSection(instance: instance, bookId: book.id, theme: theme),
        const SizedBox(height: Insets.xl),
      ],
    );
  }

  static Widget _placeholder(ThemeData theme) => Container(
        color: theme.colorScheme.surfaceContainerHighest,
        child: Icon(
          Icons.menu_book_outlined,
          size: 40,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
}

class _MetaGrid extends StatelessWidget {
  const _MetaGrid({required this.book, required this.theme});

  final BookOrbitBookDetail book;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final List<(String, String)> rows = <(String, String)>[
      if (book.publisher.isNotEmpty) ('Publisher', book.publisher),
      if (book.publishedDate.isNotEmpty)
        ('Published', book.publishedDate),
      if (book.language.isNotEmpty) ('Language', book.language),
      if (book.pageCount != null) ('Pages', '${book.pageCount}'),
      if (book.isbn13.isNotEmpty) ('ISBN-13', book.isbn13),
      if (book.rating != null) ('Rating', book.rating!.toStringAsFixed(1)),
      if (book.libraryName.isNotEmpty) ('Library', book.libraryName),
      if (book.genres.isNotEmpty) ('Genres', book.genres.join(', ')),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final (String label, String value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 110,
                  child: Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(value, style: theme.textTheme.bodySmall),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Per-file progress with a slider to update the percentage.
class _ProgressSection extends ConsumerStatefulWidget {
  const _ProgressSection({
    required this.instance,
    required this.book,
    required this.theme,
  });

  final Instance instance;
  final BookOrbitBookDetail book;
  final ThemeData theme;

  @override
  ConsumerState<_ProgressSection> createState() => _ProgressSectionState();
}

class _ProgressSectionState extends ConsumerState<_ProgressSection> {
  final Map<int, double> _drafts = <int, double>{};
  final Set<int> _saving = <int>{};
  String? _error;

  List<BookOrbitFile> get _readableFiles => widget.book.files
      .where(
        (BookOrbitFile file) => !file.isImage && file.format != 'opf',
      )
      .toList();

  Future<void> _save(BookOrbitFile file, double percentage) async {
    setState(() {
      _saving.add(file.id);
      _error = null;
    });
    try {
      final BookOrbitApi api =
          await ref.read(bookorbitApiProvider(widget.instance).future);
      await api.setFileProgress(file.id, percentage: percentage);
      if (mounted) {
        ref.invalidate(
          bookorbitBookProgressProvider((widget.instance, widget.book.id)),
        );
        ref.invalidate(bookorbitBookProvider((widget.instance, widget.book.id)));
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = bookorbitErrorReason(error));
    } finally {
      if (mounted) setState(() => _saving.remove(file.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<BookOrbitFileProgress>> progress = ref.watch(
      bookorbitBookProgressProvider((widget.instance, widget.book.id)),
    );
    final List<BookOrbitFile> files = _readableFiles;
    if (files.isEmpty) return const SizedBox.shrink();

    final Map<int?, BookOrbitFileProgress> byFile = <int?, BookOrbitFileProgress>{
      for (final BookOrbitFileProgress entry in progress.value ??
          const <BookOrbitFileProgress>[])
        entry.fileId: entry,
    };

    final ThemeData theme = widget.theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Reading progress',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: Insets.sm),
        for (final BookOrbitFile file in files) ...<Widget>[
          Builder(
            builder: (BuildContext context) {
              final BookOrbitFileProgress? current = byFile[file.id];
              final double draft =
                  _drafts[file.id] ?? current?.percentage ?? 0;
              return Padding(
                padding: const EdgeInsets.only(bottom: Insets.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            file.filename.isNotEmpty
                                ? file.filename
                                : file.path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        Text(
                          '${draft.toStringAsFixed(0)}%',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    Slider(
                      value: draft.clamp(0, 100),
                      onChanged: (double value) => setState(
                        () => _drafts[file.id] = value,
                      ),
                      onChangeEnd: (double value) => _save(file, value),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
        if (_error != null)
          Text(
            _error!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
      ],
    );
  }
}

class _FileList extends StatelessWidget {
  const _FileList({required this.files, required this.theme});

  final List<BookOrbitFile> files;
  final ThemeData theme;

  static const Map<String, IconData> _icons = <String, IconData>{
    'epub': Icons.menu_book,
    'pdf': Icons.picture_as_pdf,
    'm4b': Icons.audiotrack,
    'mp3': Icons.audiotrack,
    'm4a': Icons.audiotrack,
    'flac': Icons.audiotrack,
    'cbz': Icons.collections_bookmark_outlined,
    'jpg': Icons.image_outlined,
    'png': Icons.image_outlined,
    'opf': Icons.description_outlined,
  };

  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) {
      return Text(
        'No files recorded.',
        style: theme.textTheme.bodySmall,
      );
    }
    return Column(
      children: <Widget>[
        for (final BookOrbitFile file in files)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              _icons[file.format.toLowerCase()] ?? Icons.insert_drive_file,
              size: 20,
            ),
            title: Text(
              file.filename.isNotEmpty ? file.filename : file.path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
            subtitle: Text(
              <String>[
                file.format.toUpperCase(),
                if (file.isPrimary) 'primary',
                if (file.sizeBytes != null)
                  '${(file.sizeBytes! / 1048576).toStringAsFixed(1)} MB',
                if (file.durationSeconds != null)
                  _duration(file.durationSeconds!),
              ].join(' · '),
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  static String _duration(int seconds) {
    final int minutes = seconds ~/ 60;
    final int rest = seconds % 60;
    return '${minutes}m ${rest}s';
  }
}

class _SessionsSection extends ConsumerWidget {
  const _SessionsSection({
    required this.instance,
    required this.bookId,
    required this.theme,
  });

  final Instance instance;
  final int bookId;
  final ThemeData theme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<BookOrbitSessions> sessions =
        ref.watch(bookorbitSessionsProvider((instance, bookId)));
    final BookOrbitSessions? data = sessions.value;
    if (data == null || data.total == 0) {
      return const SizedBox.shrink();
    }
    final BookOrbitSessionStats stats = data.stats;
    final String lastRead = stats.lastReadAt == null
        ? ''
        : ' · last read ${stats.lastReadAt!.toIso8601String().substring(0, 10)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Reading sessions',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: Insets.sm),
        Text(
          '${stats.totalSessions} sessions · '
          '${(stats.totalSeconds / 3600).toStringAsFixed(1)} h total$lastRead',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}