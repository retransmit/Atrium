import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_zone.dart';
import '../technitium_providers.dart';

/// Zone detail screen: records CRUD, enable/disable, resync, DNSSEC, delete.
class TechnitiumZoneDetailScreen extends ConsumerStatefulWidget {
  const TechnitiumZoneDetailScreen({
    required this.instance,
    required this.zone,
    super.key,
  });

  final Instance instance;
  final TechnitiumZone zone;

  @override
  ConsumerState<TechnitiumZoneDetailScreen> createState() =>
      _TechnitiumZoneDetailScreenState();
}

class _TechnitiumZoneDetailScreenState
    extends ConsumerState<TechnitiumZoneDetailScreen> {
  Instance get _instance => widget.instance;
  String get _zoneName => widget.zone.name;
  TechnitiumActions get _actions =>
      ref.read(technitiumActionsProvider(_instance));

  ({Instance instance, String zone}) get _key =>
      (instance: _instance, zone: _zoneName);

  Future<void> _addRecord() async {
    final TextEditingController domainCtrl = TextEditingController();
    final TextEditingController valueCtrl = TextEditingController();
    final TextEditingController ttlCtrl = TextEditingController(text: '3600');
    String recordType = 'A';

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setLocal) => AlertDialog(
          title: const Text('Add DNS Record'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                DropdownButtonFormField<String>(
                  initialValue: recordType,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Type',
                  ),
                  items: const <String>[
                    'A',
                    'AAAA',
                    'CNAME',
                    'TXT',
                    'MX',
                    'PTR',
                    'NS',
                    'FWD',
                  ]
                      .map(
                        (String t) =>
                            DropdownMenuItem<String>(value: t, child: Text(t)),
                      )
                      .toList(),
                  onChanged: (String? v) {
                    if (v != null) setLocal(() => recordType = v);
                  },
                ),
                const SizedBox(height: Insets.sm),
                TextField(
                  controller: domainCtrl,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: 'Name / Subdomain',
                    hintText: _zoneName.isEmpty ? '@' : _zoneName,
                  ),
                ),
                const SizedBox(height: Insets.sm),
                TextField(
                  controller: valueCtrl,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: switch (recordType) {
                      'A' || 'AAAA' => 'IP Address',
                      'CNAME' => 'Target Domain',
                      'TXT' => 'Text Value',
                      'MX' => 'Mail Exchange',
                      'PTR' => 'PTR Name',
                      'NS' => 'Name Server',
                      'FWD' => 'Forwarder Address',
                      _ => 'Value',
                    },
                  ),
                ),
                const SizedBox(height: Insets.sm),
                TextField(
                  controller: ttlCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'TTL (seconds)',
                  ),
                ),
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
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    final String sub = domainCtrl.text.trim();
    final String value = valueCtrl.text.trim();
    final int ttl = int.tryParse(ttlCtrl.text.trim()) ?? 3600;
    domainCtrl.dispose();
    valueCtrl.dispose();
    ttlCtrl.dispose();

    if (confirmed != true || value.isEmpty) return;

    final String fqdn = sub.isEmpty || sub == '@'
        ? _zoneName
        : (sub.endsWith(_zoneName) ? sub : '$sub.$_zoneName');

    final Map<String, dynamic> fields = switch (recordType) {
      'A' || 'AAAA' => <String, dynamic>{'ipAddress': value},
      'CNAME' => <String, dynamic>{'cname': value},
      'TXT' => <String, dynamic>{'text': value},
      'MX' => <String, dynamic>{'exchange': value, 'preference': 10},
      'PTR' => <String, dynamic>{'ptrName': value},
      'NS' => <String, dynamic>{'nameServer': value},
      'FWD' => <String, dynamic>{'forwarder': value, 'protocol': 'Udp'},
      _ => <String, dynamic>{'value': value},
    };

    try {
      await _actions.addRecord(
        domain: fqdn,
        zone: _zoneName,
        type: recordType,
        ttl: ttl,
        fields: fields,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added $recordType record for $fqdn')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to add record: $e')),
        );
      }
    }
  }

  Future<void> _deleteRecord(TechnitiumDnsRecord rec) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Delete DNS Record?'),
        content: Text('${rec.type} ${rec.name} -> ${rec.summaryValue}'),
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
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final Map<String, dynamic> fields = <String, dynamic>{
      for (final MapEntry<String, dynamic> e in rec.rData.entries)
        e.key: e.value,
    };
    try {
      await _actions.deleteRecord(
        domain: rec.name,
        zone: _zoneName,
        type: rec.type,
        fields: fields,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted ${rec.type} record')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete record: $e')),
        );
      }
    }
  }

  Future<void> _deleteZone() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Delete Zone?'),
        content: Text('Permanently delete zone ${widget.zone.displayName}?'),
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
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _actions.deleteZone(_zoneName);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete zone: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final AsyncValue<TechnitiumZoneRecordsResult> detailAsync =
        ref.watch(technitiumZoneRecordsProvider(_key));

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.zone.displayName),
        actions: <Widget>[
          if (!widget.zone.internal)
            PopupMenuButton<String>(
              onSelected: (String action) async {
                final ScaffoldMessengerState messenger =
                    ScaffoldMessenger.of(context);
                try {
                  if (action == 'resync') {
                    await _actions.resyncZone(_zoneName);
                  } else if (action == 'sign') {
                    await _actions.setZoneDnssec(_zoneName, sign: true);
                  } else if (action == 'unsign') {
                    await _actions.setZoneDnssec(_zoneName, sign: false);
                  } else if (action == 'delete') {
                    await _deleteZone();
                    return;
                  }
                  if (mounted) {
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text('Zone action "$action" completed'),
                      ),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    messenger.showSnackBar(
                      SnackBar(content: Text('Action failed: $e')),
                    );
                  }
                }
              },
              itemBuilder: (_) => <PopupMenuEntry<String>>[
                if (widget.zone.type == 'Secondary' ||
                    widget.zone.type == 'Stub')
                  const PopupMenuItem<String>(
                    value: 'resync',
                    child: Text('Resync zone'),
                  ),
                if (widget.zone.type == 'Primary') ...<PopupMenuEntry<String>>[
                  const PopupMenuItem<String>(
                    value: 'sign',
                    child: Text('Sign with DNSSEC'),
                  ),
                  const PopupMenuItem<String>(
                    value: 'unsign',
                    child: Text('Unsign DNSSEC'),
                  ),
                ],
                PopupMenuItem<String>(
                  value: 'delete',
                  child: Text('Delete zone', style: TextStyle(color: cs.error)),
                ),
              ],
            ),
        ],
      ),
      body: EasyRefresh(
        onRefresh: () async {
          ref.invalidate(technitiumZoneRecordsProvider(_key));
          try {
            await ref.read(technitiumZoneRecordsProvider(_key).future);
          } on Object {
            // Surfaced via AsyncValue.error.
          }
        },
        child: detailAsync.when(
          data: (TechnitiumZoneRecordsResult data) {
            if (data.records.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: <Widget>[
                  const SizedBox(height: Insets.xl * 2),
                  Center(
                    child: Text(
                      'No records in this zone',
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
              itemCount: data.records.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (BuildContext ctx, int index) {
                final TechnitiumDnsRecord rec = data.records[index];
                return ListTile(
                  leading: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Insets.sm,
                      vertical: Insets.xs,
                    ),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      rec.type,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.onPrimaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  title: Text(
                    rec.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${rec.summaryValue} • TTL ${rec.ttl}s',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: rec.type == 'SOA'
                      ? null
                      : IconButton(
                          icon: Icon(Icons.delete_outline, color: cs.error),
                          onPressed: () => _deleteRecord(rec),
                        ),
                );
              },
            );
          },
          loading: () => const Center(child: ExpressiveProgressIndicator()),
          error: (Object e, _) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(Insets.lg),
            children: <Widget>[
              Center(
                child: Column(
                  children: <Widget>[
                    Text('Failed to load records: $e'),
                    const SizedBox(height: Insets.md),
                    OutlinedButton.icon(
                      onPressed: () =>
                          ref.invalidate(technitiumZoneRecordsProvider(_key)),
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
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'technitium-add-record',
        onPressed: _addRecord,
        icon: const Icon(Icons.add),
        label: const Text('Add record'),
      ),
    );
  }
}
