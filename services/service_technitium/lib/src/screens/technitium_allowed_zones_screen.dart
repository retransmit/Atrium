import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_blocked_zone.dart';
import '../technitium_providers.dart';

/// Allowed zones (whitelist) management screen.
class TechnitiumAllowedZonesScreen extends ConsumerStatefulWidget {
  const TechnitiumAllowedZonesScreen({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  ConsumerState<TechnitiumAllowedZonesScreen> createState() =>
      _TechnitiumAllowedZonesScreenState();
}

class _TechnitiumAllowedZonesScreenState
    extends ConsumerState<TechnitiumAllowedZonesScreen> {
  final TextEditingController _searchController = TextEditingController();

  Instance get _instance => widget.instance;
  TechnitiumActions get _actions =>
      ref.read(technitiumActionsProvider(_instance));

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _addZone() async {
    final TextEditingController controller = TextEditingController();
    final String? domain = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Allow Domain'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Domain name',
            hintText: 'e.g. analytics.example.com',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final String val = controller.text.trim();
              if (val.isNotEmpty) Navigator.of(ctx).pop(val);
            },
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (domain == null || domain.isEmpty) return;
    try {
      await _actions.addAllowedZone(domain);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Allowed $domain')),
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

  Future<void> _importZones() async {
    final TextEditingController controller = TextEditingController();
    final String? text = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Import Allowed Domains'),
        content: TextField(
          controller: controller,
          maxLines: 6,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: 'One domain per line',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null) return;
    final List<String> domains = text
        .split(RegExp(r'\r?\n'))
        .map((String s) => s.trim())
        .where((String s) => s.isNotEmpty)
        .toList();
    if (domains.isEmpty) return;
    try {
      await _actions.importAllowedZones(domains);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Imported ${domains.length} allowed domains')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to import domains: $e')),
        );
      }
    }
  }

  Future<void> _flushAll() async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Flush all allowed zones?'),
        content: const Text(
          'This will remove every domain from Allowed Zones.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Flush'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _actions.flushAllowedZones();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Flushed allowed zones')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to flush allowed zones: $e')),
        );
      }
    }
  }

  Future<void> _deleteZone(String domain) async {
    try {
      await _actions.deleteAllowedZone(domain);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Removed $domain')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to remove $domain: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AsyncValue<List<TechnitiumBlockedZone>> zonesAsync =
        ref.watch(technitiumAllowedZonesProvider(_instance));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Allowed zones'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Import domains',
            icon: const Icon(Icons.upload_file_outlined),
            onPressed: _importZones,
          ),
          IconButton(
            tooltip: 'Flush allowed zones',
            icon: Icon(Icons.delete_sweep_outlined, color: cs.error),
            onPressed: _flushAll,
          ),
        ],
      ),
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
                hintText: 'Filter allowed zones...',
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
                ref.invalidate(technitiumAllowedZonesProvider(_instance));
                try {
                  await ref
                      .read(technitiumAllowedZonesProvider(_instance).future);
                } on Object {
                  // Surfaced via AsyncValue.error.
                }
              },
              child: zonesAsync.when(
                data: (List<TechnitiumBlockedZone> zones) {
                  final String query =
                      _searchController.text.trim().toLowerCase();
                  final List<TechnitiumBlockedZone> filtered = query.isEmpty
                      ? zones
                      : zones
                          .where(
                            (TechnitiumBlockedZone z) =>
                                z.domain.toLowerCase().contains(query),
                          )
                          .toList();
                  if (filtered.isEmpty) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: <Widget>[
                        const SizedBox(height: Insets.xl * 2),
                        Center(
                          child: Text(
                            query.isEmpty
                                ? 'No allowed zones'
                                : 'No matching zones',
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
                      final TechnitiumBlockedZone zone = filtered[index];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: cs.primaryContainer,
                          child: Icon(
                            Icons.check_circle_outline,
                            size: 20,
                            color: cs.primary,
                          ),
                        ),
                        title: Text(
                          zone.domain,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        trailing: IconButton(
                          icon: Icon(Icons.delete_outline, color: cs.error),
                          tooltip: 'Remove',
                          onPressed: () => _deleteZone(zone.domain),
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
                            'Failed to load allowed zones: $e',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: Insets.md),
                          OutlinedButton.icon(
                            onPressed: () => ref.invalidate(
                              technitiumAllowedZonesProvider(_instance),
                            ),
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
        heroTag: 'technitium-add-allowed-zone',
        onPressed: _addZone,
        icon: const Icon(Icons.add),
        label: const Text('Allow domain'),
      ),
    );
  }
}
