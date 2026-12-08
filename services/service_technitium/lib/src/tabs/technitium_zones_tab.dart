import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_zone.dart';
import '../screens/technitium_zone_detail_screen.dart';
import '../technitium_providers.dart';
import '../widgets/technitium_dialogs.dart';

/// Authoritative and forwarder DNS zones list tab.
class TechnitiumZonesTab extends ConsumerStatefulWidget {
  const TechnitiumZonesTab({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  ConsumerState<TechnitiumZonesTab> createState() => _TechnitiumZonesTabState();
}

class _TechnitiumZonesTabState extends ConsumerState<TechnitiumZonesTab> {
  final TextEditingController _searchController = TextEditingController();

  Instance get _instance => widget.instance;
  TechnitiumActions get _actions =>
      ref.read(technitiumActionsProvider(_instance));

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _createZone() async {
    final TechnitiumNewZone? zone =
        await TechnitiumCreateZoneDialog.show(context);
    if (zone == null) return;
    try {
      await _actions.createZone(
        zone: zone.name,
        type: zone.type,
        forwarder: zone.forwarder,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Created ${zone.type} zone ${zone.name}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to create zone: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AsyncValue<TechnitiumZonePage> zonesAsync =
        ref.watch(technitiumZonesProvider(_instance));

    return Scaffold(
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Insets.md,
              Insets.md,
              Insets.md,
              Insets.sm,
            ),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Filter zones...',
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
                ref.invalidate(technitiumZonesProvider(_instance));
                try {
                  await ref.read(technitiumZonesProvider(_instance).future);
                } on Object {
                  // Surfaced via AsyncValue.error.
                }
              },
              child: zonesAsync.when(
                data: (TechnitiumZonePage page) {
                  final String q = _searchController.text.trim().toLowerCase();
                  final List<TechnitiumZone> filtered = q.isEmpty
                      ? page.zones
                      : page.zones
                          .where(
                            (TechnitiumZone z) =>
                                z.displayName.toLowerCase().contains(q) ||
                                z.type.toLowerCase().contains(q),
                          )
                          .toList();
                  // The pager stays outside the empty-result branch: a filter
                  // can legitimately match nothing on the current page while
                  // matching zones on another, and hiding the controls would
                  // leave those unreachable.
                  return Column(
                    children: <Widget>[
                      // Above the list, not below it: the "New zone" FAB
                      // floats over the bottom-right corner and would cover
                      // the next-page button.
                      _ZonesPager(page: page, instance: _instance),
                      Expanded(
                        child: filtered.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: <Widget>[
                                  const SizedBox(height: Insets.xl * 2),
                                  Center(
                                    child: Text(
                                      q.isEmpty
                                          ? 'No DNS zones'
                                          : 'No matching zones on this page',
                                      style:
                                          theme.textTheme.bodyMedium?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : ListView.separated(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.only(bottom: 88),
                                itemCount: filtered.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 1),
                                itemBuilder: (BuildContext ctx, int index) {
                                  final TechnitiumZone zone = filtered[index];
                                  return ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor: zone.disabled
                                          ? cs.surfaceContainerHighest
                                          : cs.primaryContainer,
                                      child: Icon(
                                        Icons.public_rounded,
                                        size: 20,
                                        color: zone.disabled
                                            ? cs.onSurfaceVariant
                                            : cs.primary,
                                      ),
                                    ),
                                    title: Text(
                                      zone.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${zone.type} • ${zone.dnssecStatus}'
                                      '${zone.disabled ? ' • Disabled' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => pushScreen<void>(
                                      context,
                                      TechnitiumZoneDetailScreen(
                                        instance: _instance,
                                        zone: zone,
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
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
                            'Failed to load zones: $e',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: Insets.md),
                          OutlinedButton.icon(
                            onPressed: () => ref
                                .invalidate(technitiumZonesProvider(_instance)),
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
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'technitium-create-zone',
        onPressed: _createZone,
        icon: const Icon(Icons.add),
        label: const Text('New zone'),
      ),
    );
  }
}

/// Page controls for the zones list.
///
/// Without this the tab can only ever show the first page of
/// `/api/zones/list`, so any zone beyond the server's page size was
/// unreachable.
class _ZonesPager extends ConsumerWidget {
  const _ZonesPager({required this.page, required this.instance});

  final TechnitiumZonePage page;
  final Instance instance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final int currentPage = page.pageNumber;
    final int totalPages = page.totalPages.clamp(1, 9999);
    if (totalPages <= 1) return const SizedBox.shrink();

    void goTo(int next) {
      ref.read(technitiumZonesPageProvider(instance).notifier).state = next;
    }

    return Material(
      color: cs.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Insets.md,
          vertical: Insets.xs,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              'Page $currentPage of $totalPages'
              '${page.totalZones > 0 ? ' (${page.totalZones} zones)' : ''}',
              style: theme.textTheme.labelMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            Row(
              children: <Widget>[
                IconButton(
                  tooltip: 'Previous page',
                  icon: const Icon(Icons.chevron_left),
                  onPressed:
                      currentPage > 1 ? () => goTo(currentPage - 1) : null,
                ),
                IconButton(
                  tooltip: 'Next page',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: currentPage < totalPages
                      ? () => goTo(currentPage + 1)
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
