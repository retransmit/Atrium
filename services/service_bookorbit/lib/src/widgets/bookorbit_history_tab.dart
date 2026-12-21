import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bookorbit_api.dart';
import '../bookorbit_providers.dart';
import '../widgets/bookorbit_book_actions.dart';

/// The reading tab: what the signed-in user has read, newest first.
class BookOrbitHistoryTab extends ConsumerStatefulWidget {
  const BookOrbitHistoryTab({required this.instance, super.key});

  final Instance instance;

  @override
  ConsumerState<BookOrbitHistoryTab> createState() =>
      _BookOrbitHistoryTabState();
}

class _BookOrbitHistoryTabState extends ConsumerState<BookOrbitHistoryTab> {
  final List<BookOrbitHistoryItem> _items = <BookOrbitHistoryItem>[];
  int _offset = 0;
  int _total = 0;
  bool _loading = false;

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
      final int offset = reset ? 0 : _offset + _items.length;
      final BookOrbitHistory page = await api.readingHistory(offset: offset);
      if (!mounted) return;
      setState(() {
        if (reset) {
          _items
            ..clear()
            ..addAll(page.items);
        } else {
          _items.addAll(page.items);
        }
        _offset = offset;
        _total = page.total;
      });
    } on Object {
      // The list shows its own empty/error state.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_items.isEmpty) {
      return const EmptyView(
        icon: Icons.auto_stories_outlined,
        title: 'No reading history',
        message: 'Books you read on this account will show up here.',
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView.separated(
        padding: Insets.page,
        itemCount: _items.length + (_items.length < _total ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(height: Insets.sm),
        itemBuilder: (BuildContext context, int index) {
          if (index == _items.length) {
            return Center(
              child: TextButton(
                onPressed: () => _load(reset: false),
                child: const Text('Load more'),
              ),
            );
          }
          final BookOrbitHistoryItem item = _items[index];
          return _HistoryCard(
            item: item,
            theme: theme,
            onTap: item.bookId == null
                ? null
                : () => showBookOrbitHandoffs(
                      context,
                      ref: ref,
                      instance: widget.instance,
                      bookId: item.bookId!,
                      title: item.title,
                    ),
          );
        },
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({
    required this.item,
    required this.theme,
    required this.onTap,
  });

  final BookOrbitHistoryItem item;
  final ThemeData theme;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = theme.colorScheme;
    final bool completed = item.outcome == 'completed';
    final String subtitle = <String>[
      if (item.authors.isNotEmpty) item.authors.join(', '),
      if (item.seriesName != null)
        item.seriesIndex == null
            ? item.seriesName!
            : '${item.seriesName} #${item.seriesIndex}',
    ].join(' · ');
    final String meta = <String>[
      if (completed)
        'Finished'
      else if (item.progressPercent != null)
        '${item.progressPercent!.toStringAsFixed(0)}%',
      if (item.seconds != null && item.seconds! > 0)
        _duration(item.seconds!),
      if (item.endedOn != null) _date(item.endedOn!),
    ].join(' · ');

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: (completed ? Colors.green : cs.primary)
              .withValues(alpha: 0.15),
          child: Icon(
            completed ? Icons.check : Icons.auto_stories,
            size: 20,
            color: completed ? Colors.green : cs.primary,
          ),
        ),
        title: Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          subtitle.isEmpty ? meta : '$subtitle\n$meta',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall,
        ),
      ),
    );
  }

  static String _duration(int seconds) {
    final int hours = seconds ~/ 3600;
    final int minutes = (seconds % 3600) ~/ 60;
    if (hours > 0) return '${hours}h ${minutes}m';
    return '${minutes}m';
  }

  static String _date(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}