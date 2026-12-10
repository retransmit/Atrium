import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_zone.dart';
import '../screens/technitium_zone_detail_screen.dart';
import '../technitium_providers.dart';
import '../technitium_zones_notifier.dart';
import '../widgets/technitium_dialogs.dart';

/// Authoritative and forwarder DNS zones list tab, read a page at a time as
/// it is scrolled.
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
    final TechnitiumZonesState zones =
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
          // Zones are read as the end of the list comes into view.
          Expanded(
            child: EasyRefresh(
              onRefresh: () => ref
                  .read(technitiumZonesProvider(_instance).notifier)
                  .reload(),
              child: _list(theme, cs, zones),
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

  Widget _list(ThemeData theme, ColorScheme cs, TechnitiumZonesState zones) {
    if (zones.zones.isEmpty) {
      if (zones.loading) {
        return const Center(child: ExpressiveProgressIndicator());
      }
      final Object? error = zones.error;
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          const SizedBox(height: Insets.xl * 2),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(Insets.lg),
              child: Column(
                children: <Widget>[
                  Text(
                    'Failed to load zones: $error',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Insets.md),
                  OutlinedButton.icon(
                    onPressed: () => ref
                        .read(technitiumZonesProvider(_instance).notifier)
                        .reload(),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            )
          else
            Center(
              child: Text(
                _searchController.text.trim().isEmpty
                    ? 'No DNS zones'
                    : 'No matching zones',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
        ],
      );
    }

    final String q = _searchController.text.trim().toLowerCase();
    final List<TechnitiumZone> filtered = q.isEmpty
        ? zones.zones
        : zones.zones
            .where(
              (TechnitiumZone z) =>
                  z.displayName.toLowerCase().contains(q) ||
                  z.type.toLowerCase().contains(q),
            )
            .toList();

    // The footer stays below an empty filter result too: the zones read so
    // far may all miss while a page not yet read matches, and the footer is
    // what asks for that page.
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: filtered.length + 1,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (BuildContext ctx, int index) {
        if (index == filtered.length) {
          return _Footer(
            state: zones,
            shown: filtered.length,
            matched: filtered.isEmpty,
            onMore: () => ref
                .read(technitiumZonesProvider(_instance).notifier)
                .loadMore(),
          );
        }
        final TechnitiumZone zone = filtered[index];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: zone.disabled
                ? cs.surfaceContainerHighest
                : cs.primaryContainer,
            child: Icon(
              Icons.public_rounded,
              size: 20,
              color: zone.disabled ? cs.onSurfaceVariant : cs.primary,
            ),
          ),
          title: Text(
            zone.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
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
    );
  }
}

/// The end of the list: reads the next page when it comes into view, then
/// shows a spinner, a Retry after a failure, or the zone count.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.state,
    required this.shown,
    required this.matched,
    required this.onMore,
  });

  final TechnitiumZonesState state;

  /// How many zones the filter is showing, which is what the count at the end
  /// of the list has to describe.
  final int shown;

  /// Whether the filter matched none of the zones read so far.
  final bool matched;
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
        // Asking turns wantsMore off at once, so this asks once.
        //
        // Not while another tab is in front. IndexedStack still lays a hidden
        // tab out, so a footer below the fold in a list nobody is looking at
        // would otherwise read every remaining page.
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
            'Could not load more zones',
            style: muted,
            textAlign: TextAlign.center,
          ),
          TextButton(onPressed: onMore, child: const Text('Retry')),
        ],
      );
    } else if (matched) {
      child = Text('No matching zones', style: muted);
    } else if (shown == state.zones.length && shown >= state.totalZones) {
      child = Text('All $shown zones shown', style: muted);
    } else {
      // Either the filter is hiding some of what was read, or the server holds
      // more than was read, so the whole is not on screen and the count says
      // as much rather than claiming everything is shown.
      final int total = state.totalZones > state.zones.length
          ? state.totalZones
          : state.zones.length;
      child = Text('Showing $shown of $total zones', style: muted);
    }
    return Padding(
      padding: const EdgeInsets.all(Insets.lg),
      child: Center(child: child),
    );
  }
}
