import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_zone.dart';
import '../screens/technitium_zone_detail_screen.dart';
import '../technitium_providers.dart';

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
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController forwarderCtrl = TextEditingController();
    String zoneType = 'Primary';

    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
          title: const Text('Create DNS Zone'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Zone name',
                    hintText: 'e.g. home.arpa',
                  ),
                ),
                const SizedBox(height: Insets.sm),
                DropdownButtonFormField<String>(
                  initialValue: zoneType,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Zone type',
                  ),
                  items: const <String>[
                    'Primary',
                    'Secondary',
                    'Stub',
                    'Forwarder',
                  ]
                      .map(
                        (String t) =>
                            DropdownMenuItem<String>(value: t, child: Text(t)),
                      )
                      .toList(),
                  onChanged: (String? v) {
                    if (v != null) setLocal(() => zoneType = v);
                  },
                ),
                if (zoneType == 'Forwarder') ...<Widget>[
                  const SizedBox(height: Insets.sm),
                  TextField(
                    controller: forwarderCtrl,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'Forwarder address',
                      hintText: '1.1.1.1',
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    final String name = nameCtrl.text.trim();
    final String fwd = forwarderCtrl.text.trim();
    nameCtrl.dispose();
    forwarderCtrl.dispose();

    if (ok != true || name.isEmpty) return;
    try {
      await _actions.createZone(
        zone: name,
        type: zoneType,
        forwarder: fwd.isNotEmpty ? fwd : null,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Created $zoneType zone $name')),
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
                  if (filtered.isEmpty) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: <Widget>[
                        const SizedBox(height: Insets.xl * 2),
                        Center(
                          child: Text(
                            q.isEmpty ? 'No DNS zones' : 'No matching zones',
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
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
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
