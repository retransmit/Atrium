import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_stats.dart';
import '../technitium_format.dart';
import '../technitium_providers.dart';

/// Full top-1000 leaderboard screen for clients, domains, or blocked domains.
class TechnitiumTopListScreen extends ConsumerStatefulWidget {
  const TechnitiumTopListScreen({
    required this.instance,
    required this.title,
    required this.statsType,
    super.key,
  });

  final Instance instance;
  final String title;
  final String statsType;

  @override
  ConsumerState<TechnitiumTopListScreen> createState() =>
      _TechnitiumTopListScreenState();
}

class _TechnitiumTopListScreenState
    extends ConsumerState<TechnitiumTopListScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final ({Instance instance, String statsType}) key = (
      instance: widget.instance,
      statsType: widget.statsType,
    );
    final AsyncValue<List<TechnitiumTopItem>> itemsAsync =
        ref.watch(technitiumTopStatsProvider(key));

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Insets.md,
              Insets.sm,
              Insets.md,
              Insets.sm,
            ),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Filter entries...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () => setState(_searchController.clear),
                      )
                    : null,
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: Insets.md),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: EasyRefresh(
              onRefresh: () async {
                ref.invalidate(technitiumTopStatsProvider(key));
                try {
                  await ref.read(technitiumTopStatsProvider(key).future);
                } on Object {
                  // Surfaced via AsyncValue.error.
                }
              },
              child: itemsAsync.when(
                data: (List<TechnitiumTopItem> items) {
                  final String q = _searchController.text.trim().toLowerCase();
                  final List<TechnitiumTopItem> filtered = q.isEmpty
                      ? items
                      : items
                          .where(
                            (TechnitiumTopItem it) =>
                                it.name.toLowerCase().contains(q) ||
                                (it.domain?.toLowerCase().contains(q) ?? false),
                          )
                          .toList();
                  if (filtered.isEmpty) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: <Widget>[
                        const SizedBox(height: Insets.xl * 2),
                        Center(
                          child: Text(
                            'No matching entries',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    );
                  }
                  return ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (BuildContext ctx, int index) {
                      final TechnitiumTopItem item = filtered[index];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: cs.surfaceContainerHighest,
                          child: Text(
                            '${index + 1}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        title: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: item.domain != null &&
                                item.domain!.isNotEmpty &&
                                item.domain != item.name
                            ? Text(
                                item.domain!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        trailing: Text(
                          formatTechnitiumCompact(item.hits),
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      );
                    },
                  );
                },
                loading: () =>
                    const Center(child: ExpressiveProgressIndicator()),
                error: (Object e, _) => ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(Insets.lg),
                  children: <Widget>[
                    const SizedBox(height: Insets.xl),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            'Failed to load list: $e',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: Insets.md),
                          OutlinedButton.icon(
                            onPressed: () =>
                                ref.invalidate(technitiumTopStatsProvider(key)),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
