import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_query_log.dart';
import '../technitium_errors.dart';
import '../technitium_providers.dart';
import '../technitium_query_log_notifier.dart';
import '../widgets/technitium_query_detail_modal.dart';
import '../widgets/technitium_query_log_row.dart';

/// The query log, read a page at a time as it is scrolled, with filters
/// and one-tap blocking.
class TechnitiumQueryLogTab extends ConsumerStatefulWidget {
  const TechnitiumQueryLogTab({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  ConsumerState<TechnitiumQueryLogTab> createState() =>
      _TechnitiumQueryLogTabState();
}

class _TechnitiumQueryLogTabState extends ConsumerState<TechnitiumQueryLogTab> {
  late final TextEditingController _searchController;

  Instance get _instance => widget.instance;
  TechnitiumActions get _actions =>
      ref.read(technitiumActionsProvider(_instance));

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(technitiumQueryLogSearchProvider(_instance)),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _blockDomain(String domain) async {
    try {
      await _actions.addBlockedZone(domain);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added $domain to Blocked Zones')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to block domain: $e')),
        );
      }
    }
  }

  Future<void> _allowDomain(String domain) async {
    try {
      await _actions.addAllowedZone(domain);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added $domain to Allowed Zones')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to allow domain: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;

    final String selectedFilter =
        ref.watch(technitiumQueryLogFilterProvider(_instance));
    final TechnitiumQueryLogState log =
        ref.watch(technitiumQueryLogProvider(_instance));

    final List<String> filterOptions = <String>[
      'All',
      'Blocked',
      'Cached',
      'Recursive',
      'Authoritative',
    ];

    return Column(
      children: <Widget>[
        // Search & Filter header
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Insets.md,
            Insets.md,
            Insets.md,
            Insets.xs,
          ),
          child: TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: 'Exact domain, *.domain or client IP',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        ref
                            .read(
                              technitiumQueryLogSearchProvider(_instance)
                                  .notifier,
                            )
                            .state = '';
                      },
                    )
                  : null,
              filled: true,
              fillColor: cs.surfaceContainerHigh,
              contentPadding: const EdgeInsets.symmetric(horizontal: Insets.md),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
            onSubmitted: (String val) {
              ref
                  .read(technitiumQueryLogSearchProvider(_instance).notifier)
                  .state = val.trim();
            },
          ),
        ),

        // Filter chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: Insets.md,
            vertical: Insets.xs,
          ),
          child: Row(
            children: <Widget>[
              for (final String option in filterOptions) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(right: Insets.xs),
                  child: FilterChip(
                    label: Text(option),
                    selected:
                        selectedFilter.toLowerCase() == option.toLowerCase(),
                    onSelected: (bool selected) {
                      ref
                          .read(
                            technitiumQueryLogFilterProvider(_instance)
                                .notifier,
                          )
                          .state = selected ? option : 'All';
                    },
                  ),
                ),
              ],
            ],
          ),
        ),

        const Divider(height: 1),

        // Query log list: older entries are read as the end comes into view.
        Expanded(
          child: EasyRefresh(
            onRefresh: () =>
                ref.read(technitiumQueryLogProvider(_instance).notifier).reload(),
            child: _list(theme, cs, log),
          ),
        ),
      ],
    );
  }

  Widget _list(ThemeData theme, ColorScheme cs, TechnitiumQueryLogState log) {
    if (log.entries.isEmpty) {
      if (log.loading) {
        return const Center(child: ExpressiveProgressIndicator());
      }
      final Object? error = log.error;
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          const SizedBox(height: Insets.xl * 2),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(Insets.lg),
              child: Column(
                children: <Widget>[
                  Icon(Icons.error_outline, size: 36, color: cs.error),
                  const SizedBox(height: Insets.sm),
                  Text(
                    'Error loading logs: ${describeTechnitiumError(error)}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Insets.md),
                  FilledButton(
                    onPressed: () => ref
                        .read(technitiumQueryLogProvider(_instance).notifier)
                        .reload(),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          else
            Center(
              child: Text(
                'No queries found',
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
      itemCount: log.entries.length + 1,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (BuildContext ctx, int index) {
        if (index == log.entries.length) {
          return _Footer(
            state: log,
            onMore: () =>
                ref.read(technitiumQueryLogProvider(_instance).notifier).loadMore(),
          );
        }
        final TechnitiumQueryEntry entry = log.entries[index];
        return TechnitiumQueryLogRow(
          entry: entry,
          onTap: () => TechnitiumQueryDetailModal.show(
            context,
            entry: entry,
            onBlockDomain: _blockDomain,
            onAllowDomain: _allowDomain,
          ),
        );
      },
    );
  }
}

/// The end of the list: reads the next page when it comes into view, then
/// shows a spinner, a Retry after a failure, or that the log is all shown.
class _Footer extends StatelessWidget {
  const _Footer({required this.state, required this.onMore});

  final TechnitiumQueryLogState state;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final Object? error = state.error;
    final Widget child;
    if (state.wantsMore || state.loadingMore || state.loading) {
      if (state.wantsMore && TickerMode.valuesOf(context).enabled) {
        // Being built means the end of the list is in view or close to it.
        // Asking turns wantsMore off at once, so this asks once. Not while
        // another tab is in front: the shell stops a hidden tab's ticker,
        // as the zones list does.
        WidgetsBinding.instance.addPostFrameCallback((Duration _) => onMore());
      }
      child = const SizedBox(
        width: 24,
        height: 24,
        child: ExpressiveProgressIndicator(strokeWidth: 2.5),
      );
    } else if (error != null) {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            describeTechnitiumError(error),
            style: muted,
            textAlign: TextAlign.center,
          ),
          TextButton(onPressed: onMore, child: const Text('Retry')),
        ],
      );
    } else {
      // Not a count: queries that arrived while scrolling are in the
      // server's total but not in this list until it is refreshed.
      child = Text('End of the query log', style: muted);
    }
    return Padding(
      padding: const EdgeInsets.all(Insets.lg),
      child: Center(child: child),
    );
  }
}
