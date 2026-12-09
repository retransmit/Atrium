import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_settings.dart';
import '../screens/technitium_admin_screen.dart';
import '../screens/technitium_apps_screen.dart';
import '../screens/technitium_cache_screen.dart';
import '../screens/technitium_dhcp_screen.dart';
import '../screens/technitium_dns_client_screen.dart';
import '../screens/technitium_dns_settings_screen.dart';
import '../screens/technitium_logs_screen.dart';
import '../technitium_providers.dart';

/// Sectioned Settings hub matching AdGuard Home's Material 3 navigation pattern.
class TechnitiumSettingsTab extends ConsumerWidget {
  const TechnitiumSettingsTab({
    required this.instance,
    super.key,
  });

  final Instance instance;

  Future<void> _flushCache(BuildContext context, WidgetRef ref) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Flush DNS Cache?'),
        content: const Text(
          'This clears all cached DNS records from the server. '
          'Subsequent queries will resolve upstream.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Flush'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(technitiumActionsProvider(instance)).flushDnsCache();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('DNS cache flushed')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to flush cache: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AsyncValue<TechnitiumSettings> settingsAsync =
        ref.watch(technitiumSettingsProvider(instance));
    final TechnitiumActions actions =
        ref.read(technitiumActionsProvider(instance));
    final TechnitiumSettings? settings = settingsAsync.asData?.value;

    return EasyRefresh(
      onRefresh: actions.refreshSettings,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          Insets.md,
          Insets.sm,
          Insets.md,
          Insets.xl,
        ),
        children: <Widget>[
          const _Heading('DNS & Network'),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: Icon(Icons.dns_outlined, color: cs.primary),
                  title: const Text('DNS & Forwarders'),
                  subtitle: Text(
                    settings != null
                        ? '${settings.forwarders.length} forwarder(s) • ${settings.forwarderProtocol} • ${settings.recursion}'
                        : 'Recursion, forwarders, DNSSEC, QNAME minimization',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumDnsSettingsScreen(instance: instance),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.cached_rounded, color: cs.tertiary),
                  title: const Text('DNS Cache'),
                  subtitle: Text(
                    settings != null
                        ? 'Max ${settings.cacheMaximumEntries} entries • TTL ${settings.cacheMinimumRecordTtl}–${settings.cacheMaximumRecordTtl}s'
                        : 'Browse cached zones, TTL limits, and flush',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: 'Flush cache',
                        icon: Icon(
                          Icons.cleaning_services_outlined,
                          color: cs.error,
                        ),
                        onPressed: () => _flushCache(context, ref),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumCacheScreen(instance: instance),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.router_outlined, color: cs.secondary),
                  title: const Text('DHCP Server'),
                  subtitle: const Text('Scopes and active/reserved leases'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumDhcpScreen(instance: instance),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Insets.md),
          const _Heading('Tools & Extensions'),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading:
                      Icon(Icons.travel_explore_outlined, color: cs.primary),
                  title: const Text('DNS Client'),
                  subtitle:
                      const Text('Resolve queries via UDP, TCP, DoT, DoH, DoQ'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumDnsClientScreen(instance: instance),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.extension_outlined, color: cs.secondary),
                  title: const Text('DNS Apps'),
                  subtitle:
                      const Text('Installed apps, config editor & App Store'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumAppsScreen(instance: instance),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Insets.md),
          const _Heading('System & Logs'),
          Card(
            child: Column(
              children: <Widget>[
                ListTile(
                  leading: Icon(Icons.article_outlined, color: cs.tertiary),
                  title: const Text('Server Logs'),
                  subtitle: Text(
                    settings != null
                        ? 'Query logging: ${settings.logQueries ? 'On' : 'Off'} • ${settings.loggingType}'
                        : 'View & manage server log files',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumLogsScreen(instance: instance),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    Icons.admin_panel_settings_outlined,
                    color: cs.primary,
                  ),
                  title: const Text('Server & Admin'),
                  subtitle: Text(
                    settings != null && settings.version.isNotEmpty
                        ? 'v${settings.version} • Updates, cluster, sessions'
                        : 'Updates, cluster state, active sessions',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => pushScreen<void>(
                    context,
                    TechnitiumAdminScreen(instance: instance),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.xs,
        Insets.xs,
        Insets.xs,
        Insets.xs,
      ),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
