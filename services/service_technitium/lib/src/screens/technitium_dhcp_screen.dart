import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_dhcp.dart';
import '../technitium_providers.dart';

/// DHCP Scopes and Leases management screen.
class TechnitiumDhcpScreen extends ConsumerWidget {
  const TechnitiumDhcpScreen({
    required this.instance,
    super.key,
  });

  final Instance instance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AsyncValue<List<TechnitiumDhcpScope>> scopesAsync =
        ref.watch(technitiumDhcpScopesProvider(instance));
    final AsyncValue<List<TechnitiumDhcpLease>> leasesAsync =
        ref.watch(technitiumDhcpLeasesProvider(instance));
    final TechnitiumActions actions =
        ref.read(technitiumActionsProvider(instance));

    return Scaffold(
      appBar: AppBar(title: const Text('DHCP Server')),
      body: EasyRefresh(
        onRefresh: () async {
          ref.invalidate(technitiumDhcpScopesProvider(instance));
          ref.invalidate(technitiumDhcpLeasesProvider(instance));
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(Insets.md),
          children: <Widget>[
            Text(
              'Scopes',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: Insets.xs),
            scopesAsync.when(
              data: (List<TechnitiumDhcpScope> scopes) {
                if (scopes.isEmpty) {
                  return const Card(
                    child: ListTile(title: Text('No DHCP scopes configured')),
                  );
                }
                return Card(
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < scopes.length; i++) ...<Widget>[
                        if (i > 0) const Divider(height: 1),
                        SwitchListTile(
                          title: Text(scopes[i].name),
                          subtitle: Text(
                            '${scopes[i].startingAddress} – ${scopes[i].endingAddress}',
                          ),
                          value: scopes[i].enabled,
                          onChanged: (bool val) async {
                            await actions.setDhcpScopeEnabled(
                              scopes[i].name,
                              enabled: val,
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                );
              },
              loading: () => const Center(child: ExpressiveProgressIndicator()),
              error: (Object e, _) => Text('Failed to load scopes: $e'),
            ),
            const SizedBox(height: Insets.lg),
            Text(
              'Active & Reserved Leases',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: Insets.xs),
            leasesAsync.when(
              data: (List<TechnitiumDhcpLease> leases) {
                if (leases.isEmpty) {
                  return const Card(
                    child: ListTile(title: Text('No active DHCP leases')),
                  );
                }
                return Card(
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < leases.length; i++) ...<Widget>[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          leading: Icon(
                            leases[i].isReserved
                                ? Icons.push_pin_rounded
                                : Icons.devices_outlined,
                            color: leases[i].isReserved
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
                          title: Text(
                            leases[i].hostName.isNotEmpty
                                ? '${leases[i].hostName} (${leases[i].address})'
                                : leases[i].address,
                          ),
                          subtitle: Text(
                            '${leases[i].hardwareAddress} • ${leases[i].scope} • ${leases[i].type}',
                          ),
                          trailing: PopupMenuButton<String>(
                            onSelected: (String action) async {
                              if (action == 'reserve') {
                                await actions.setDhcpLeaseReserved(
                                  scopeName: leases[i].scope,
                                  hardwareAddress: leases[i].hardwareAddress,
                                  reserved: !leases[i].isReserved,
                                );
                              } else if (action == 'remove') {
                                await actions.removeDhcpLease(
                                  scopeName: leases[i].scope,
                                  hardwareAddress: leases[i].hardwareAddress,
                                );
                              }
                            },
                            itemBuilder: (_) => <PopupMenuEntry<String>>[
                              PopupMenuItem<String>(
                                value: 'reserve',
                                child: Text(
                                  leases[i].isReserved
                                      ? 'Convert to Dynamic'
                                      : 'Convert to Reserved',
                                ),
                              ),
                              const PopupMenuItem<String>(
                                value: 'remove',
                                child: Text('Remove Lease'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
              loading: () => const Center(child: ExpressiveProgressIndicator()),
              error: (Object e, _) => Text('Failed to load leases: $e'),
            ),
          ],
        ),
      ),
    );
  }
}
